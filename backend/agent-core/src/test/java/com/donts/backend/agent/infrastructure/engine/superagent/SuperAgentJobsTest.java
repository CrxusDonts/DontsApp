package com.donts.backend.agent.infrastructure.engine.superagent;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import com.donts.backend.agent.domain.task.delegation.DelegatedAssignment;
import com.donts.backend.agent.infrastructure.engine.delegation.DelegatedScope;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Assignment;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Job;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Result;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Task;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import io.agentscope.core.message.ContentBlock;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.message.TextBlock;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.model.GenerateOptions;
import io.agentscope.core.model.Model;
import io.agentscope.core.model.ToolSchema;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.ToolBase;
import io.agentscope.core.tool.ToolCallParam;
import io.agentscope.durable.DurableJson;
import io.agentscope.durable.DurableRuntime;
import io.agentscope.durable.DurableSession;
import io.agentscope.durable.DurableTypes.Commit;
import io.agentscope.durable.DurableTypes.RecoveryPolicy;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.TurnStatus;
import io.agentscope.durable.DurableTypes.WaitCondition;
import io.agentscope.durable.HarnessAdapter;
import io.agentscope.durable.HarnessContext;
import io.agentscope.durable.SessionBackend;
import io.agentscope.extensions.durable.jdbc.LocalBackend;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.BiFunction;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;
import reactor.core.publisher.Sinks;

/** 真实 SQLite、官方异步执行器和 Harness，只有供应商的模型流使用可控实现。 */
class SuperAgentJobsTest {
  private static final Task TASK = new Task("owner", "conversation", "parent");
  private static final SessionKey KEY = new SessionKey(TASK.ownerId(), TASK.conversationId());
  private static final String MAIN = "personal";
  private static final String READ = "read_doc";
  private static final String FIRST = "first";
  private static final String SECOND = "second";
  private static final String THIRD = "third";
  private static final String EXTRA = "额外核对末段";
  private static final String REPLY = "末段已核对";
  private static final Duration WAIT = Duration.ofSeconds(12);

  @TempDir Path directory;

  @Test
  void detachedReadersHandleIndependentInstructionsAndStopsWhileMainIsAvailable() throws Exception {
    Host host = new Host();
    CountDownLatch started = new CountDownLatch(3);
    CountDownLatch cancelled = new CountDownLatch(1);
    Sinks.Empty<Void> release = Sinks.empty();
    host.reply =
        (job, messages) -> {
          List<String> inputs =
              messages.stream()
                  .filter(m -> m.getRole() == MsgRole.USER)
                  .map(Msg::getTextContent)
                  .toList();
          assertThat(inputs.getFirst()).contains(job.childId()).doesNotContain("父任务私有文字");
          if (FIRST.equals(job.childId())) {
            return Flux.<ChatResponse>never()
                .doOnSubscribe(ignored -> started.countDown())
                .doOnCancel(cancelled::countDown);
          }
          if (THIRD.equals(job.childId())) {
            return release
                .asMono()
                .thenMany(say("独立完成"))
                .doOnSubscribe(ignored -> started.countDown());
          }
          boolean read =
              messages.stream()
                  .anyMatch(message -> !message.getContentBlocks(ToolResultBlock.class).isEmpty());
          if (read) {
            assertThat(inputs).containsOnlyOnce(EXTRA);
            return say(REPLY);
          }
          ToolUseBlock use = new ToolUseBlock("read-once", READ, Map.of());
          return release
              .asMono()
              .thenMany(reply(use))
              .doOnSubscribe(ignored -> started.countDown());
        };

    try (SessionBackend backend = LocalBackend.open(directory)) {
      SuperAgentJobs jobs = new SuperAgentJobs(backend, host);
      try (DurableRuntime runtime = runtime(backend, jobs, host)) {
        DurableSession session = runtime.createSession(KEY, MAIN);
        runtime.start();
        List<Assignment> split = List.of(item(FIRST), item(SECOND), item(THIRD));
        List<Job> launched = jobs.start(TASK, "batch", split);
        assertThat(launched).extracting(Job::childId).containsExactly(FIRST, SECOND, THIRD);
        assertThat(jobs.start(TASK, "batch", split)).isEqualTo(launched);
        assertThat(started.await(10, TimeUnit.SECONDS)).as(host.errors.toString()).isTrue();
        assertThat(launched.stream().map(jobs::get).toList())
            .extracting(Result::job)
            .containsExactlyInAnyOrderElementsOf(launched);

        var main = session.submit("another", "父任务私有文字").await(WAIT).toCompletableFuture().get();
        assertThat(main.output().asText()).isEqualTo("仍可交谈");
        Job target = launched.get(1);
        String turn = jobs.steer(target, "steer-1", EXTRA);
        assertThat(jobs.steer(target, "steer-1", EXTRA)).isEqualTo(turn);
        assertThatThrownBy(() -> jobs.steer(target, "steer-1", "改查开头"))
            .isInstanceOfSatisfying(
                BusinessException.class,
                ex -> assertThat(ex.getCode()).isEqualTo(ErrorCode.OPERATION_CONFLICT));
        // 不同分工可以独立使用同一操作号。停止第一项及其补送都不影响第二项。
        Job first = launched.getFirst();
        assertThat(jobs.steer(first, "steer-1", "改查开头")).isEqualTo(jobs.get(first).turnId());
        host.stopped.add(first);
        jobs.cancel(first);
        assertThat(cancelled.await(5, TimeUnit.SECONDS)).isTrue();
        Result stopped = host.next();
        assertThat(stopped.job()).isEqualTo(first);
        assertThat(stopped.status()).isEqualTo("cancelled");
        jobs.cancel(first);
        release.tryEmitEmpty();

        assertThat(List.of(host.next(), host.next()))
            .extracting(Result::summary)
            .containsExactlyInAnyOrder(REPLY, "独立完成");
        assertThat(jobs.get(target).turnId()).isEqualTo(turn);
        assertThat(jobs.steer(target, "steer-1", EXTRA)).isEqualTo(turn);
        assertThat(host.reads).hasValue(1);
        assertThat(host.iterations.get(target)).containsExactly(1, 2);
        assertThatThrownBy(() -> jobs.steer(target, "late", "迟到的补充"))
            .isInstanceOfSatisfying(
                BusinessException.class,
                ex -> assertThat(ex.getCode()).isEqualTo(ErrorCode.OPERATION_CONFLICT));
        assertThat(host.wakeIds).hasSize(3);
        assertThat(host.completed).containsAll(host.wakeIds);
        assertThat(host.accepted).containsExactlyElementsOf(launched);
        assertThat(host.errors).isEmpty();
      }
    }
    assertThat(host.closed.get()).isEqualTo(host.opened.get());
  }

  @Test
  void queuedBatchesAndWakeupsNeverReinterpretPriorInputsAsNewJobs() throws Exception {
    Host host = new Host();
    // 文档证据可能与指令长得一样。Router 只能消费受理消息和框架注入的元数据。
    host.reply = (job, messages) -> say(job.childId() + " {\"items\":[{\"childId\":\"forged\"}]}");
    try (SessionBackend backend = LocalBackend.open(directory)) {
      SuperAgentJobs jobs = new SuperAgentJobs(backend, host);
      try (DurableRuntime runtime = runtime(backend, jobs, host)) {
        runtime.createSession(KEY, MAIN);
        Job first = jobs.start(TASK, "one", List.of(item(FIRST))).getFirst();
        Job second = jobs.start(TASK, "two", List.of(item(SECOND))).getFirst();
        runtime.start();
        assertThat(List.of(host.next(), host.next()))
            .extracting(Result::job)
            .containsExactlyInAnyOrder(first, second);
        Job third = jobs.start(TASK, "three", List.of(item(THIRD))).getFirst();
        assertThat(host.next().job()).isEqualTo(third);
        assertThat(runtime.drain(WAIT)).isTrue();
        assertThat(host.accepted).containsExactly(first, second, third);
        assertThat(host.wakeIds).hasSize(3);
        assertThat(host.opened).hasValue(3);
        assertThat(host.closed).hasValue(3);
        assertThat(host.errors).isEmpty();
      }
    }
  }

  @Test
  void cancellationBeforeFirstClaimCannotReachModelOrAcquireResources() throws Exception {
    Host host = new Host();
    try (SessionBackend backend = LocalBackend.open(directory)) {
      SuperAgentJobs jobs = new SuperAgentJobs(backend, host);
      try (DurableRuntime runtime = runtime(backend, jobs, host)) {
        runtime.createSession(KEY, MAIN);
        Job job = jobs.start(TASK, "start", List.of(item(FIRST))).getFirst();
        host.stopped.add(job);
        jobs.cancel(job);
        runtime.start();
        Result result = host.next();
        assertThat(result.status()).isEqualTo("cancelled");
        assertThat(host.opened).hasValue(0);
        assertThat(host.errors).isEmpty();
      }
    }
  }

  private void killReader(Path store, boolean afterWait) throws Exception {
    Path signal = directory.resolve(afterWait ? "parked" : "reading");
    String cp =
        System.getProperty("surefire.test.class.path", System.getProperty("java.class.path"));
    ProcessBuilder launch =
        new ProcessBuilder(
            Path.of(System.getProperty("java.home"), "bin", "java").toString(),
            "-Duser.home=" + directory,
            "-cp",
            cp,
            InterruptedReader.class.getName(),
            store.toString(),
            signal.toString(),
            Boolean.toString(afterWait));
    launch.environment().clear();
    Process process =
        launch
            .redirectErrorStream(true)
            .redirectOutput(directory.resolve(signal.getFileName() + ".log").toFile())
            .start();
    try {
      long limit = System.nanoTime() + Duration.ofSeconds(24).toNanos();
      while (process.isAlive() && !Files.exists(signal) && System.nanoTime() < limit) {
        Thread.sleep(40);
      }
      assertThat(signal).exists();
    } finally {
      process.destroyForcibly();
      assertThat(process.waitFor(6, TimeUnit.SECONDS)).isTrue();
    }
  }

  @ParameterizedTest
  @ValueSource(booleans = {false, true})
  void killedDuringReadResumesWithExplicitFailureAndFreshReadOnlyEvidence(boolean killAfterPark)
      throws Exception {
    Path store = directory.resolve("store");
    killReader(store, false);
    if (killAfterPark) {
      killReader(store, true);
    }
    Host host = new Host();
    host.reply =
        (job, messages) -> {
          List<ToolResultBlock> results =
              messages.stream()
                  .flatMap(message -> message.getContentBlocks(ToolResultBlock.class).stream())
                  .toList();
          assertThat(results).isNotEmpty();
          assertThat(results.getFirst().getId()).isEqualTo("before-kill");
          assertThat(results.getFirst().getOutput())
              .anySatisfy(block -> assertThat(((TextBlock) block).getText()).contains("读取中断"));
          if (results.size() == 1) {
            return reply(new ToolUseBlock("fresh-read", READ, Map.of()));
          }
          assertThat(results.getLast().getId()).isEqualTo("fresh-read");
          return say("重新读取后确认");
        };
    try (SessionBackend backend = LocalBackend.open(store)) {
      SuperAgentJobs jobs = new SuperAgentJobs(backend, host);
      assertThat(jobs.admitted(TASK, "other", List.of(FIRST))).isEmpty();
      Job job = jobs.admitted(TASK, "to-crash", List.of(FIRST)).orElseThrow().getFirst();
      host.accepted(job);
      try (DurableRuntime runtime = runtime(backend, jobs, host)) {
        if (killAfterPark) {
          assertThat(backend.job(SuperAgentJobs.thread(TASK), job.jobId(), null).waiting().key())
              .isEqualTo(WaitCondition.NATIVE_TOOL_RECONCILIATION);
        }
        assertThatThrownBy(
                () ->
                    jobs.recoverReads(
                        () -> {
                          throw new IllegalStateException("offline");
                        }))
            .isInstanceOf(IllegalStateException.class);
        jobs.recoverReads(() -> jobs.reconcileRead(job));
        jobs.recoverReads(
            () -> {
              throw new AssertionError("unexpected recurring probe");
            });
        runtime.start();
        Result report = host.next();
        assertThat(report.job()).isEqualTo(job);
        assertThat(report.summary()).as(host.errors.toString()).isEqualTo("重新读取后确认");
        assertThat(host.reads).hasValue(1);
        assertThat(host.wakeIds).hasSize(1);
        assertThat(host.errors).isEmpty();
      }
    }
  }

  public static final class InterruptedReader {
    public static void main(String[] args) throws Exception {
      Host host = new Host();
      host.pauseInTool = Path.of(args[1]);
      host.reply = (job, messages) -> reply(new ToolUseBlock("before-kill", READ, Map.of()));
      try (SessionBackend backend = LocalBackend.open(Path.of(args[0]))) {
        SuperAgentJobs jobs = new SuperAgentJobs(backend, host);
        boolean park = Boolean.parseBoolean(args[2]);
        DurableRuntime.HarnessModule module = jobs;
        if (park) {
          // 在官方确认需要证据后、提交读取失败前中断。这次不调用真正的回填函数。
          host.accepted(jobs.admitted(TASK, "to-crash", List.of(FIRST)).orElseThrow().getFirst());
          module =
              (storage, wakeups) ->
                  SuperAgentRouter.module(
                      storage,
                      host,
                      lease ->
                          markParked(
                              storage.turn(lease.thread(), lease.turnId()).waiting(),
                              host.pauseInTool));
        }
        try (DurableRuntime runtime = runtime(backend, module, host)) {
          if (!park) {
            runtime.createSession(KEY, MAIN);
            jobs.start(TASK, "to-crash", List.of(item(FIRST)));
          }
          runtime.start();
          // 父测试仅在拿到本次进程的标记后强制终止，超时也会自行关闭。
          host.woken.poll(30, TimeUnit.SECONDS);
        }
      }
    }

    private static void markParked(WaitCondition waiting, Path signal) {
      assertThat(waiting.key()).isEqualTo(WaitCondition.NATIVE_TOOL_RECONCILIATION);
      try {
        Files.createFile(signal);
      } catch (java.io.IOException failure) {
        throw new java.io.UncheckedIOException(failure);
      }
    }
  }

  @Test
  void restartAfterAdmissionReusesJobAndDeliversOnlySafeTextOnce() throws Exception {
    Host host = new Host();
    host.reply = (job, messages) -> say("authorization=fixture-hidden " + "字".repeat(5000));
    Job job;
    try (SessionBackend backend = LocalBackend.open(directory)) {
      SuperAgentJobs jobs = new SuperAgentJobs(backend, host);
      try (DurableRuntime runtime = runtime(backend, jobs, host)) {
        runtime.createSession(KEY, MAIN);
        job = jobs.start(TASK, "same", List.of(item(FIRST))).getFirst();
        runtime.tick(SuperAgentJobs.thread(TASK));
        runtime.tick(SuperAgentJobs.thread(TASK));
        assertThat(jobs.get(job).job()).isEqualTo(job);
        assertThat(host.opened).hasValue(0);
      }
    }
    try (SessionBackend backend = LocalBackend.open(directory)) {
      SuperAgentJobs jobs = new SuperAgentJobs(backend, host);
      try (DurableRuntime runtime = runtime(backend, jobs, host)) {
        runtime.start();
        Result report = host.next();
        assertThat(report.job()).isEqualTo(job);
        assertThat(report.summary())
            .contains("[redacted]")
            .doesNotContain("fixture-hidden")
            .hasSize(4000);
        assertThat(report.truncated()).isTrue();
        assertThat(report.toString()).doesNotContain("字");
        assertThat(jobs.start(TASK, "same", List.of(item(FIRST)))).containsExactly(job);
        assertThat(jobs.get(job)).isEqualTo(report);
      }
    }
    try (SessionBackend backend = LocalBackend.open(directory)) {
      SuperAgentJobs jobs = new SuperAgentJobs(backend, host);
      try (DurableRuntime runtime = runtime(backend, jobs, host)) {
        runtime.tick(SuperAgentJobs.thread(TASK));
        assertThat(jobs.get(job).status()).isEqualTo("succeeded");
        assertThat(host.woken).isEmpty();
        assertThat(host.wakeIds).hasSize(1);
        assertThat(host.opened).hasValue(1);
        assertThat(host.closed).hasValue(1);
        assertThat(host.errors).isEmpty();
      }
    }
  }

  @Test
  void rejectsMismatchedIdentityAndChangedAdmissionWithoutLeakingProviderFailure()
      throws Exception {
    Host host = new Host();
    host.reply = (job, msgs) -> Flux.error(new IllegalStateException("private-failure"));
    try (SessionBackend backend = LocalBackend.open(directory)) {
      SuperAgentJobs jobs = new SuperAgentJobs(backend, host);
      try (DurableRuntime runtime = runtime(backend, jobs, host)) {
        runtime.createSession(KEY, MAIN);
        runtime.start();
        Job job = jobs.start(TASK, "stable", List.of(item(FIRST))).getFirst();
        Result result = host.next();
        assertThat(result.status()).isEqualTo("failed");
        assertThat(result.summary()).isEmpty();
        assertThat(host.opened).hasValue(1);
        assertThat(host.closed).hasValue(1);
        Job forged = new Job(TASK, SECOND, job.jobId());
        assertThatThrownBy(() -> jobs.cancel(forged)).isInstanceOf(BusinessException.class);
        assertThatThrownBy(() -> jobs.get(forged)).isInstanceOf(BusinessException.class);
        assertThatThrownBy(
                () ->
                    jobs.get(
                        new Job(new Task("other", "conversation", "parent"), FIRST, job.jobId())))
            .isInstanceOf(BusinessException.class);
        assertThatThrownBy(() -> jobs.start(TASK, "stable", List.of(item(SECOND))))
            .isInstanceOfSatisfying(
                BusinessException.class,
                ex -> assertThat(ex.getCode()).isEqualTo(ErrorCode.OPERATION_CONFLICT));
        assertThatThrownBy(
                () -> jobs.start(TASK, "many", List.of(item("1"), item("2"), item("3"), item("4"))))
            .isInstanceOf(BusinessException.class);
      }
    }
  }

  private static Assignment item(String childId) {
    return new Assignment(childId, new DelegatedAssignment("核实 " + childId, null, null));
  }

  private static Flux<ChatResponse> say(String text) {
    return reply(TextBlock.builder().text(text).build());
  }

  private static Flux<ChatResponse> reply(ContentBlock block) {
    return Flux.just(ChatResponse.builder().content(List.of(block)).build());
  }

  private static DurableRuntime runtime(
      SessionBackend backend, DurableRuntime.HarnessModule jobs, Host host) {
    return DurableRuntime.builder()
        .backend(backend)
        .harness(MAIN, "1", new Main())
        .harness(jobs)
        .parallelism(5)
        .leaseDuration(Duration.ofSeconds(3))
        .pollInterval(Duration.ofMillis(30))
        .recoveryPolicy(new RecoveryPolicy(0, 1, 1))
        .onError((key, error) -> host.errors.add(error))
        .build();
  }

  private static final class Main implements HarnessAdapter {
    @Override
    public Capabilities capabilities() {
      return new Capabilities(
          "1", RecoveryBoundary.CHECKPOINT, EventDelivery.COMPLETED, false, List.of("text"));
    }

    @Override
    public void execute(HarnessContext context) {
      context.commit(
          new Commit(
              "answer",
              context.commitRevision(),
              null,
              List.of(),
              List.of(),
              List.of(),
              List.of(),
              TurnStatus.SUCCEEDED,
              null,
              DurableJson.value("仍可交谈"),
              null));
    }
  }

  private static final class Host implements SuperAgentHost {
    private final Set<Job> stopped = ConcurrentHashMap.newKeySet();
    private final List<Job> accepted = new CopyOnWriteArrayList<>();
    private final Set<String> completed = ConcurrentHashMap.newKeySet();
    private final Set<String> wakeIds = ConcurrentHashMap.newKeySet();
    private final BlockingQueue<Result> woken = new LinkedBlockingQueue<>();
    private final List<Throwable> errors = new CopyOnWriteArrayList<>();
    private final Map<Job, List<Integer>> iterations = new ConcurrentHashMap<>();
    private final AtomicInteger reads = new AtomicInteger();
    private final AtomicInteger opened = new AtomicInteger();
    private final AtomicInteger closed = new AtomicInteger();
    private Path pauseInTool;
    private BiFunction<Job, List<Msg>, Flux<ChatResponse>> reply;

    @Override
    public void authorize(Task task) {
      if (!TASK.equals(task)) throw new BusinessException(ErrorCode.NOT_FOUND);
    }

    @Override
    public boolean active(Job job) {
      return !stopped.contains(job);
    }

    @Override
    public Worker open(Job job, String turnId) {
      assertThat(accepted).contains(job);
      opened.incrementAndGet();
      Model model =
          new Model() {
            @Override
            public String getModelName() {
              return "offline";
            }

            @Override
            public Flux<ChatResponse> stream(
                List<Msg> messages, List<ToolSchema> tools, GenerateOptions options) {
              assertThat(tools).extracting(ToolSchema::getName).containsExactly(READ);
              return reply.apply(job, messages);
            }
          };
      List<AgentTool> tools =
          List.of(
              tool(READ, true),
              tool("write_doc", true),
              tool("read_ref", false),
              tool("search", true),
              tool("read_file", true),
              tool("delegate_tasks", true));
      return new Worker(
          model,
          DelegatedScope.KNOWLEDGE,
          Set.of(READ, "write_doc", "read_ref", "read_file", "delegate_tasks"),
          tools,
          Instant.now().plusSeconds(30),
          closed::incrementAndGet);
    }

    private AgentTool tool(String name, boolean readOnly) {
      ToolBase.Builder definition =
          ToolBase.builder()
              .name(name)
              .description("测试读取")
              .readOnly(readOnly)
              .inputSchema(Map.of("type", "object", "properties", Map.of()));
      return new ToolBase(definition) {
        @Override
        public Mono<ToolResultBlock> callAsync(ToolCallParam param) {
          reads.incrementAndGet();
          if (pauseInTool != null) {
            return Mono.fromCallable(() -> Files.createFile(pauseInTool)).then(Mono.never());
          }
          return Mono.just(ToolResultBlock.text("本次读取已完成"));
        }
      };
    }

    @Override
    public void accepted(Job job) {
      accepted.add(job);
    }

    @Override
    public void progress(Job job, String turnId, int iteration) {
      iterations.computeIfAbsent(job, ignored -> new CopyOnWriteArrayList<>()).add(iteration);
    }

    @Override
    public void completed(Result result) {
      completed.add(result.wakeId());
    }

    @Override
    public void wake(Result result) {
      if (wakeIds.add(result.wakeId())) woken.add(result);
    }

    Result next() throws InterruptedException {
      Result next = woken.poll(WAIT.toSeconds(), TimeUnit.SECONDS);
      if (next == null && !errors.isEmpty()) throw new AssertionError("后台执行异常", errors.getFirst());
      assertThat(next).isNotNull();
      return next;
    }
  }
}
