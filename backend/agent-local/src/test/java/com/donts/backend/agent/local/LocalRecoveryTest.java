package com.donts.backend.agent.local;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.AdditionalAnswers.delegatesTo;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.Mockito.*;

import com.donts.backend.agent.application.execution.dto.ExecutionItem;
import com.donts.backend.agent.application.execution.dto.ExecutionItemDetail;
import com.donts.backend.agent.domain.task.delegation.DelegatedAssignment;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost;
import com.donts.backend.agent.local.workspace.WorkspaceTools.CommandMode;
import com.donts.backend.common.json.JsonUtils;
import io.agentscope.core.message.Msg;
import io.agentscope.core.model.ToolSchema;
import io.agentscope.durable.DurableException;
import io.agentscope.durable.DurableRuntime;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.ThreadKey;
import io.agentscope.durable.DurableTypes.TurnStatus;
import io.agentscope.durable.SessionBackend;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.CancellationException;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.Consumer;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.EnumSource;
import reactor.core.publisher.Sinks;

/** 在真实受理点、中断窗口与落盘故障处核验客户端、会话库和框架回执一致。 */
class LocalRecoveryTest extends LocalScenario {
  private Conversation initial() {
    var input =
        Conversation.Input.builder()
            .operationId(UUID.randomUUID().toString())
            .text("原始问题")
            .model(GPT)
            .access("read")
            .build();
    var root = new Conversation.Grant(project.toString(), identity);
    return Conversation.empty(id, root).admit(input);
  }

  @Test
  void lateCallbacksCannotRewriteAnAnswerAfterItsWorkersWakeTheSameTask() throws Exception {
    var events = new ArrayList<Map<String, Object>>();
    try (var files = new SqliteConversations(profile)) {
      var first = initial();
      files.admit(first);
      var journal = new LocalJournal(files, events::add, first);
      var run = new LocalRun(journal, first.last(), CommandMode.NONE);
      var output = run.output();
      output.thinking("私有内容一");
      output.thinking("私有内容二");
      output.accept("撤回这一段");
      var stale = run.lease().toBuilder().runId(UUID.randomUUID().toString()).build();
      assertThatThrownBy(() -> output.discardAnswer(stale))
          .isInstanceOf(CancellationException.class);
      output.retryAnswer(run.lease());
      assertThat(files.require(id).last().answer()).isEqualTo("撤回这一段");
      output.discardAnswer(run.lease());
      assertThat(files.require(id).last().answer()).isEmpty();

      var read =
          ExecutionItem.builder()
              .kind("tool")
              .callId("lookup")
              .name("read_file")
              .workspacePath("note.md")
              .status("completed")
              .build();
      var detail = new ExecutionItemDetail(read, "私有参数", "私有结果", false, false);
      run.execution().toolExecution(run.lease(), detail);
      String childId = UUID.randomUUID().toString();
      var child =
          LocalChildReport.builder()
              .taskId(run.lease().taskId())
              .childId(childId)
              .ordinal(1)
              .title("核实日期")
              .status("running")
              .callId("delegate")
              .fingerprint("date")
              .steps(List.of())
              .build();
      run.children().admit(List.of(child), null);
      run.finish("已交给后台核实", null, () -> {});
      // 主答已交付，后台仍可登记只读步骤和结果。
      int index =
          run.children()
              .startRead(childId, new Conversation.Step("date", "read_file", "date.md", "running"));
      run.children().finishRead(childId, index, true);
      run.children()
          .update(childId, c -> c.toBuilder().status("succeeded").wakeId("ready").build());
      var settled = files.require(id).last();
      assertThat(settled.answer()).isEqualTo("已交给后台核实");
      assertThat(settled.steps())
          .singleElement()
          .extracting(Conversation.Step::path)
          .isEqualTo("note.md");
      assertThat(settled.children().getFirst().steps().getFirst().status()).isEqualTo("completed");
      run.detach();
      var next = new LocalRun(journal, journal.wake(settled), CommandMode.NONE);
      assertThat(next.lease().taskId()).isEqualTo(run.lease().taskId());
      assertThat(next.getOperationId()).isNotEqualTo(run.getOperationId());
      int seen = events.size();
      assertThatThrownBy(() -> output.accept("旧答复")).isInstanceOf(CancellationException.class);
      output.thinking("迟到的思考");
      run.execution().toolExecution(run.lease(), detail);
      run.children().update(childId, c -> c.toBuilder().iteration(99).build());
      assertThat(events).hasSize(seen);
      next.output().accept("周三");
      next.finish("周三", null, () -> {});
      assertThat(events.getLast())
          .containsEntry("operationId", next.getOperationId())
          .containsEntry("event", "done")
          .containsEntry("text", "周三");
      assertThat(events.stream().filter(event -> "thinking".equals(event.get("action"))))
          .hasSize(1);
      assertThat(events.stream().filter(event -> "thinking".equals(event.get("event"))))
          .extracting(event -> event.get("text"))
          .containsExactly("私有内容一", "私有内容二");
      assertThat(JsonUtils.toJson(events)).doesNotContain("私有参数", "私有结果");
      assertThat(JsonUtils.toJson(files.require(id))).doesNotContain("私有");
    }
  }

  @Test
  void acceptedUserInputPrecedesTheEarlierBatchReadyAtRestart() throws Exception {
    String pending = UUID.randomUUID().toString();
    when(model.stream(anyList(), any(), any()))
        .thenAnswer(
            invocation -> {
              List<Msg> input = invocation.getArgument(0);
              String messages = JsonUtils.toJson(input);
              if (continuation(input)) {
                assertThat(messages).contains("原始问题", "第一项回执").doesNotContain("中间追问");
                return answer("继续完成第一项");
              }
              return answer(messages.contains("中间追问") ? "先答中间问题" : "第一项回执");
            });
    // 通过生产入口结算首轮。接续必须从这次执行的真实检查点恢复原问题与回执。
    String task;
    try (Client client = new Client(profile)) {
      task = client.ok("send", send("原始问题", "read")).path("taskId").asString();
      assertThat(client.event("done").path("text").asString()).isEqualTo("第一项回执");
    }
    var parent = new SuperAgentHost.Task(Conversation.OWNER_ID, id, task);
    var item =
        new SuperAgentHost.Assignment(
            UUID.randomUUID().toString(), new DelegatedAssignment("请核对来源", null, null));
    var projected =
        LocalChildReport.builder()
            .taskId(task)
            .ordinal(1)
            .childId(item.childId())
            .title("请核对来源")
            .callId("read")
            .fingerprint("synthetic")
            .status("running")
            .steps(List.of())
            .build();
    // 模拟受理下一条消息的进程窗口。真实 Job 可写结果，但还不能在用户消息之前向主线程提交。
    try (var files = new SqliteConversations(profile);
        var backend = LocalState.open(profile, id)) {
      var journal = new LocalJournal(files, ignored -> {}, files.require(id));
      var turn = journal.current().last();
      var completed = turn.toBuilder().children(List.of(projected)).build();
      journal.save(completed);
      var local = new LocalRun(journal, completed, CommandMode.NONE);
      var binding =
          new LocalEngine(access -> factory)
              .bind(local, journal.current(), null, new LocalMemory(files));
      var completedJob = new CountDownLatch(1);
      var host =
          new LocalDelegation(
              backend,
              journal,
              Map.of(turn.taskId(), binding),
              ignored -> completedJob.countDown());
      try (var runtime =
          DurableRuntime.builder()
              .backend(backend)
              .harness(host.getJobs())
              .allowCompletionWakeups(true)
              .build()) {
        host.getJobs()
            .start(parent, turn.operation() + ":read", List.of(item))
            .forEach(host::accepted);
        runtime.start();
        assertThat(completedJob.await(12, TimeUnit.SECONDS)).isTrue();
        assertThat(local.turn().ready()).isTrue();
        journal.admit(
            Conversation.Input.builder()
                .operationId(pending)
                .text("中间追问")
                .model(GPT)
                .access("read")
                .build());
      }
    }
    try (Client client = new Client(profile)) {
      assertThat(client.get().path("operationId").asString()).isEqualTo(pending);
      client.ok("resume", send("重新授权", "read"));
      var user = client.event("done");
      assertThat(user.path("operationId").asString()).isEqualTo(pending);
      assertThat(user.path("text").asString()).isEqualTo("先答中间问题");
      var wake = client.event("wake");
      assertThat(wake.path("taskId").asString()).isEqualTo(task);
      var resumed = client.event("done");
      assertThat(resumed.path("status").asString()).as(resumed.toString()).isEqualTo("completed");
      assertThat(resumed.path("text").asString()).isEqualTo("继续完成第一项");
      assertThat(client.get().path("messages").size()).isEqualTo(5);
    }
  }

  private enum WakeFault {
    SUBMIT,
    JOURNAL,
    MODEL
  }

  @ParameterizedTest
  @EnumSource(WakeFault.class)
  void wakeRetriesOnlyAnUncommittedHandoffAndNeverReusesThePreviousRun(WakeFault fault)
      throws Exception {
    var request = send("先核对材料，结果齐后续答", "read");
    String operation = request.get("operationId").toString();
    var main = new ThreadKey(new SessionKey(Conversation.OWNER_ID, id), "main");
    var ready = new CountDownLatch(1);
    Sinks.Empty<Void> release = Sinks.empty();
    var replies = new LinkedBlockingQueue<Map<String, Object>>();
    var wakes = new AtomicInteger();
    Consumer<Map<String, Object>> output =
        event -> {
          if (event.get("child") instanceof Map<?, ?> child
              && Boolean.TRUE.equals(child.get("reporting"))) {
            ready.countDown();
          }
          if ("done".equals(event.get("event"))) {
            replies.add(event);
          }
          if ("wake".equals(event.get("event"))) {
            wakes.incrementAndGet();
          }
        };
    var parents = new AtomicInteger();
    when(model.stream(anyList(), any(), any()))
        .thenAnswer(
            invocation -> {
              List<ToolSchema> tools = invocation.getArgument(1);
              if (tools.stream().noneMatch(tool -> "delegate_tasks".equals(tool.getName()))) {
                return answer("已核实 RD-991");
              }
              return switch (parents.incrementAndGet()) {
                case 1 ->
                    call("delegate_tasks", Map.of("assignments", List.of(Map.of("goal", "核对来源"))));
                case 2 -> release.asMono().thenMany(answer("已安排"));
                default -> answer("核实完成");
              };
            });
    try (var files = new SqliteConversations(profile);
        var durable = LocalState.open(files.directory(), id);
        var state = mockStatic(LocalState.class)) {
      // 分别在提交、落盘、组装模型时故障，SQLite、主回合和后台 Job 都真实运行。
      var backend = mock(SessionBackend.class, delegatesTo(durable));
      doNothing().when(backend).close();
      state.when(() -> LocalState.open(files.directory(), id)).thenReturn(backend);
      var atHandoff = new AtomicReference<TurnStatus>();
      var store = mock(LocalStore.class, delegatesTo(files));
      if (fault == WakeFault.SUBMIT) {
        doAnswer(
                invocation -> {
                  String first = durable.admission(main, operation).orElseThrow().turnId();
                  atHandoff.set(durable.turn(main, first).status());
                  throw new DurableException(DurableException.Code.UNAVAILABLE, "wake unavailable");
                })
            .doAnswer(delegatesTo(durable))
            .when(backend)
            .submit(eq(main), argThat(value -> !operation.equals(value)), any());
      } else if (fault == WakeFault.JOURNAL) {
        doThrow(new LocalFailure(LocalFailure.STORAGE))
            .doAnswer(delegatesTo(files))
            .when(store)
            .save(
                any(),
                argThat(next -> next.last().waking()),
                argThat(turn -> turn != null && !turn.waking()),
                any());
      }
      var setups = new AtomicInteger();
      var engine =
          new LocalEngine(
              access -> {
                if (setups.incrementAndGet() == 2 && fault == WakeFault.MODEL) {
                  throw new IllegalStateException("setup");
                }
                return factory;
              });
      try (var host = new LocalHost(store, engine, output, new LocalMemory(store), false)) {
        host.handle("submit", "send", request);
        assertThat(ready.await(10, TimeUnit.SECONDS)).isTrue();
        release.tryEmitEmpty();
        assertThat(replies.poll(10, TimeUnit.SECONDS)).containsEntry("text", "已安排");
        var continuation = replies.poll(10, TimeUnit.SECONDS);
        assertThat(continuation).isNotNull();
        assertThat(wakes).hasValue(1);
        var saved = files.require(id);
        assertThat(saved.turns()).hasSize(2);
        assertThat(saved.last().wakeFrom()).isEqualTo(operation);
        assertThat(saved.last().taskId()).isEqualTo(saved.turns().getFirst().taskId());
        assertThat(continuation).containsEntry("operationId", saved.last().operation());
        assertThat(setups).hasValue(2);
        if (fault == WakeFault.SUBMIT) {
          assertThat(atHandoff.get()).isEqualTo(TurnStatus.RUNNING);
        } else if (fault == WakeFault.JOURNAL) {
          verify(store, times(2))
              .save(
                  any(),
                  argThat(next -> next.last().waking()),
                  argThat(turn -> turn != null && !turn.waking()),
                  any());
        }
        if (fault == WakeFault.MODEL) {
          assertThat(continuation)
              .containsEntry("status", "failed")
              .containsEntry("code", LocalFailure.MODEL);
          assertThat(saved.last().live()).isFalse();
          verify(model, times(3)).stream(anyList(), any(), any());
          host.handle("next", "send", send("再核实一次", "read"));
          assertThat(replies.poll(10, TimeUnit.SECONDS)).containsEntry("text", "核实完成");
        } else {
          assertThat(continuation).containsEntry("text", "核实完成");
        }
        verify(model, times(4)).stream(anyList(), any(), any());
      }
    }
  }

  @Test
  void commitAndTerminalSignalsFollowDurableReceiptsEvenIfModelSetupOrTheLastSaveFails()
      throws Exception {
    var events = new ArrayList<Map<String, Object>>();
    try (var files = new SqliteConversations(profile)) {
      LocalEngine unavailable =
          new LocalEngine(
              access -> {
                throw new IllegalStateException("setup");
              });
      try (var host =
          new LocalHost(files, unavailable, events::add, new LocalMemory(files), false)) {
        var input = send("只受理一次", "read");
        host.handle("send-1", "send", input);
        host.handle("send-2", "send", input);
        assertThat(events).hasSize(3);
        assertThat(events.get(0).get("result")).isEqualTo(events.get(2).get("result"));
        assertThat(events.get(1)).containsEntry("event", "done").containsEntry("status", "failed");
        assertThat(files.require(id).turns()).hasSize(1);
      }
    }
    var files = mock(LocalStore.class);
    var admitted = initial();
    var journal = new LocalJournal(files, events::add, admitted);
    var run = new LocalRun(journal, admitted.last(), CommandMode.NONE);
    doThrow(new LocalFailure(LocalFailure.STORAGE))
        .doThrow(new LocalFailure(LocalFailure.STORAGE))
        .doNothing()
        .when(files)
        .save(any(), any(), any(), any());
    assertThatThrownBy(() -> run.finish("尚未落盘", null, () -> {})).isInstanceOf(LocalFailure.class);
    assertThat(journal.current().last().active()).isTrue();
    assertThat(events)
        .noneMatch(
            e ->
                run.getOperationId().equals(e.get("operationId")) && "done".equals(e.get("event")));
    run.finish(null, Conversation.INTERRUPTED, () -> {});
    assertThat(events.getLast())
        .containsEntry("event", "done")
        .containsEntry("code", "storage_error");
    assertThat(journal.current().last().code()).isEqualTo("storage_error");
    verifyNoInteractions(model);
  }

  @Test
  void unrelatedDirectoryCannotBecomeTheSessionStoreOrBeDeleted() throws Exception {
    var folder = profile.resolve(id + ".durable");
    try (var files = new SqliteConversations(profile)) {
      var stored = initial();
      files.admit(stored.update(stored.last().recover(Long.MAX_VALUE)));
      Files.createDirectory(
          folder,
          java.nio.file.attribute.PosixFilePermissions.asFileAttribute(
              java.nio.file.attribute.PosixFilePermissions.fromString("rwx------")));
      var outside = Files.writeString(folder.resolve("unrelated"), "preserve");
      assertThatThrownBy(() -> LocalState.open(profile, id)).isInstanceOf(LocalFailure.class);
      assertThatThrownBy(() -> files.delete(id)).isInstanceOf(LocalFailure.class);
      assertThat(outside).hasContent("preserve");
      assertThat(files.require(id).turns()).hasSize(1);
    }
  }
}
