package com.donts.backend.agent.local;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.AdditionalAnswers.delegatesTo;
import static org.mockito.Mockito.any;
import static org.mockito.Mockito.anyString;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.eq;
import static org.mockito.Mockito.isNull;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;

import com.donts.backend.agent.local.workspace.WorkspaceTools.CommandMode;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import io.agentscope.core.message.TextBlock;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.ToolCallParam;
import io.agentscope.durable.DurableException;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.SessionSpec;
import io.agentscope.durable.SessionBackend;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import tools.jackson.databind.JsonNode;

/** 手动停在宿主提交 Job 之后。两次打开同一组真实数据库，核对分工和调用号的多对多归属。 */
class LocalDelegationAdmissionTest extends LocalScenario {
  @Test
  void mixedCallsShareInFlightWorkAndKeepTheirOwnOrderedReceiptAfterReopen() throws Exception {
    String first;
    String second;
    try (var files = new SqliteConversations(profile);
        var backend = LocalState.open(profile, id)) {
      var input =
          Conversation.Input.builder()
              .operationId(UUID.randomUUID().toString())
              .text("核对记录")
              .provider("openai")
              .model(MODEL_NAME)
              .access("read")
              .build();
      files.admit(
          Conversation.empty(id, new Conversation.Grant(project.toString(), identity))
              .admit(input));
      var fixture = open(files, backend);
      assertThatThrownBy(() -> fixture.assign("duplicate", "编号", "  编号  "))
          .isInstanceOfSatisfying(
              BusinessException.class,
              failure -> assertThat(failure.getCode()).isEqualTo(ErrorCode.INVALID_INPUT));
      assertThat(files.require(id).last().children()).isEmpty();

      first = fixture.assign("one", "编号").at("/tasks/0/id").asString();
      var mixed = fixture.assign("mixed", "月份", " 编号 ");
      second = mixed.at("/tasks/0/id").asString();
      assertThat(mixed.at("/tasks/1/id").asString()).isEqualTo(first);
      assertThat(second).isNotEqualTo(first);
      assertThat(fixture.assign("alias", "编号").at("/tasks/0/id").asString()).isEqualTo(first);
      var children = files.require(id).last().children();
      assertThat(children).extracting(LocalChildReport::childId).containsExactly(first, second);
      assertThat(children)
          .extracting(LocalChildReport::jobId)
          .doesNotContainNull()
          .doesNotHaveDuplicates();
      fixture.host().cancel(fixture.run(), first, false);
    }

    try (var files = new SqliteConversations(profile);
        var backend = LocalState.open(profile, id)) {
      var available = mock(SessionBackend.class, delegatesTo(backend));
      var resumed = open(files, available);
      String live = resumed.run().children().get(second).jobId();
      doThrow(new DurableException(DurableException.Code.UNAVAILABLE, "offline"))
          .doAnswer(delegatesTo(backend))
          .when(available)
          .job(any(), eq(live), isNull());
      assertThatThrownBy(resumed.host()::recoverReads)
          .isInstanceOfSatisfying(
              BusinessException.class,
              failure -> assertThat(failure.getCode()).isEqualTo(ErrorCode.DEPENDENCY_UNAVAILABLE));
      resumed.host().recoverReads();
      resumed.host().recoverReads();
      verify(available, times(2)).job(any(), anyString(), isNull());
      var replay = resumed.assign("mixed", "月份", "编号");
      assertThat(replay.at("/tasks/0/id").asString()).isEqualTo(second);
      assertThat(replay.at("/tasks/1/id").asString()).isEqualTo(first);
      assertThat(replay.at("/tasks/1/status").asString()).isEqualTo("cancelled");
      assertThat(resumed.assign("alias", "编号").at("/status").asString()).isEqualTo("finished");
      assertThatThrownBy(() -> resumed.assign("mixed", "编号", "月份"))
          .isInstanceOfSatisfying(
              BusinessException.class,
              failure -> assertThat(failure.getCode()).isEqualTo(ErrorCode.OPERATION_CONFLICT));
      String retry = resumed.assign("retry", "编号").at("/tasks/0/id").asString();
      assertThat(retry).isNotIn(first, second);
      assertThat(files.require(id).last().children())
          .extracting(LocalChildReport::childId)
          .containsExactly(first, second, retry);
    }
  }

  private Fixture open(LocalStore files, SessionBackend backend) {
    var conversation = files.require(id);
    var journal = new LocalJournal(files, ignored -> {}, conversation);
    var run = new LocalRun(journal, conversation.last(), CommandMode.NONE);
    var binding =
        new LocalEngine(access -> factory)
            .bind(
                run,
                conversation,
                new LocalEngine.Credentials(SECRET, null),
                new LocalMemory(files));
    backend.create(
        new SessionSpec(new SessionKey(Conversation.OWNER_ID, id), LocalMainTurn.DEFINITION, null));
    var host =
        new LocalDelegation(backend, journal, Map.of(run.lease().taskId(), binding), ignored -> {});
    return new Fixture(run, host, host.tool(run));
  }

  private record Fixture(LocalRun run, LocalDelegation host, AgentTool tool) {
    JsonNode assign(String id, String... goals) {
      var assignments = List.of(goals).stream().map(goal -> Map.of("goal", goal)).toList();
      var args = Map.<String, Object>of("assignments", assignments);
      var call = new ToolUseBlock(id, "delegate_tasks", args);
      var params = ToolCallParam.builder().toolUseBlock(call).input(args).build();
      var result = tool.callAsync(params).block(Duration.ofSeconds(4));
      return JsonUtils.sharedMapper()
          .readTree(((TextBlock) result.getOutput().getFirst()).getText());
    }
  }
}
