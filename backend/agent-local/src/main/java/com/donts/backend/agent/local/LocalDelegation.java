package com.donts.backend.agent.local;

import com.donts.backend.agent.application.execution.TraceText;
import com.donts.backend.agent.application.task.dto.BackgroundCompletion;
import com.donts.backend.agent.application.task.dto.BackgroundCompletion.Outcome;
import com.donts.backend.agent.application.task.dto.DelegatedTaskBatch;
import com.donts.backend.agent.application.task.dto.DelegatedTaskView;
import com.donts.backend.agent.domain.task.delegation.DelegatedAssignment;
import com.donts.backend.agent.domain.task.delegation.DelegationAdmission;
import com.donts.backend.agent.domain.task.delegation.DelegationAdmission.Receipt;
import com.donts.backend.agent.domain.task.model.DelegatedErrorCode;
import com.donts.backend.agent.infrastructure.engine.delegation.DelegatedScope;
import com.donts.backend.agent.infrastructure.engine.delegation.DelegatedTaskEngine;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentJobs;
import com.donts.backend.agent.local.Conversation.Turn;
import com.donts.backend.agent.local.LocalEngine.Binding;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.durable.SessionBackend;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.function.Consumer;
import java.util.function.Function;
import java.util.stream.Collectors;
import lombok.Getter;
import org.apache.commons.lang3.StringUtils;
import reactor.core.scheduler.Schedulers;

/** 本机只提供原任务的权限与账本。工作线程、指令、取消和唤醒全部使用框架 Job。 */
final class LocalDelegation implements SuperAgentHost {
  /** 仅成功且有可用证据的结果可以触发续跑。 */
  private static final String SUCCEEDED = "succeeded";

  /** 本机协议中的operation_conflict。 */
  private static final String CONFLICT = "operation_conflict";

  /** 本机协议中的child_expired。 */
  private static final String CHILD_EXPIRED = "child_expired";

  /** 同一账号内的单个本地会话。 */
  private final LocalJournal journal;

  /** 由本次进程校验过的原始任务绑定，未授权时不得调用模型。 */
  private final Map<String, Binding> bindings;

  /** 完成通知复用原主线程，排在已接纳的消息之后。 */
  private final Consumer<String> notifyParent;

  /** 注册在同一执行宿主上的后台角色与路由。 */
  @Getter private final SuperAgentJobs jobs;

  LocalDelegation(
      SessionBackend backend,
      LocalJournal journal,
      Map<String, Binding> bindings,
      Consumer<String> notifyParent) {
    this.journal = journal;
    this.bindings = bindings;
    this.notifyParent = notifyParent;
    jobs = new SuperAgentJobs(backend, this);
  }

  AgentTool tool(LocalRun run) {
    return DelegatedTaskEngine.tool(
        DelegatedScope.WORKSPACE,
        Schedulers.boundedElastic(),
        (id, items) -> start(run, id, items));
  }

  private Task task(String taskId) {
    return new Task(Conversation.OWNER_ID, journal.current().id(), taskId);
  }

  @Override
  public void authorize(Task task) {
    if (!task.equals(task(task.taskId()))) {
      throw new LocalFailure(CHILD_EXPIRED);
    }
    journal.current().turn(task.taskId());
  }

  private Binding require(String taskId) {
    Binding binding = bindings.get(taskId);
    if (binding == null) {
      throw new LocalFailure(CHILD_EXPIRED);
    }
    return binding;
  }

  /** @param selected 按调用顺序返回的全部分工
   * @param fresh 仅本次首次登记、需要交给框架的新分工
   */
  private record Admission(List<LocalChildReport> selected, List<Assignment> fresh) {}

  private DelegatedTaskBatch start(LocalRun run, String id, List<DelegatedAssignment> items) {
    DelegationAdmission request = new DelegationAdmission(id, items);
    Admission batch = admit(run, request);
    // 读取已完成的 Job 或交接新 Job 都不能持有进度锁。
    if (!batch.fresh().isEmpty()) {
      try {
        Task task = task(run.lease().taskId());
        jobs.start(task, run.getOperationId() + ":" + request.getCallId(), batch.fresh())
            .forEach(this::accepted);
      } catch (RuntimeException failure) {
        // 提交回执可能在 SQLite 提交后丢失。只按原调用号核对，绝不另派一批。
        repairAdmission(
            run, request.getCallId(), batch.fresh().stream().map(Assignment::childId).toList());
        throw failure;
      }
    }
    List<DelegatedTaskView> tasks = new ArrayList<>();
    Set<String> pending = new HashSet<>();
    for (LocalChildReport child : batch.selected()) {
      DelegatedTaskView.DelegatedTaskViewBuilder view =
          DelegatedTaskView.builder()
              .id(child.childId())
              .goal(child.title())
              .status(child.status());
      if (child.wakeId() != null) {
        // 待汇报项由原回合接续时统一读取，工具重试只投影进度。
        pending.add(child.childId());
      } else if (SUCCEEDED.equals(child.status())) {
        Outcome evidence = outcome(child);
        view.summary(evidence.summary()).truncated(evidence.truncated());
      }
      DelegatedTaskView task = view.build();
      tasks.add(task);
    }
    return new DelegatedTaskBatch(tasks, !batch.fresh().isEmpty(), pending);
  }

  private Admission admit(LocalRun run, DelegationAdmission request) {
    synchronized (run) {
      run.assertActive(run.lease());
      String task = run.lease().taskId();
      SqliteDelegationCall call =
          new SqliteDelegationCall(run.lease().conversationId(), task, request.getCallId());
      Receipt previous = call.find(run.database());
      // 续跑沿用同一任务、目录授权和预算，先前批次的结果也可以按指纹复用。
      Map<String, LocalChildReport> current =
          journal.current().turns().stream()
              .filter(turn -> turn.taskId().equals(task))
              .flatMap(turn -> turn.children().stream())
              .collect(Collectors.toMap(LocalChildReport::childId, Function.identity()));
      int offset = run.turn().children().size();
      List<LocalChildReport> created = new ArrayList<>();
      List<Assignment> fresh = new ArrayList<>();
      List<LocalChildReport> selected =
          request.resolve(
              current,
              previous,
              item -> {
                LocalChildReport child =
                    newChild(task, request.getCallId(), offset + created.size() + 1, item);
                created.add(child);
                fresh.add(new Assignment(child.childId(), item.assignment()));
                return child;
              });
      if (previous == null) {
        Receipt receipt =
            new Receipt(
                request.getFingerprint(),
                selected.stream().map(LocalChildReport::childId).toList());
        run.children().admit(created, call.append(receipt));
      }
      return new Admission(selected, fresh);
    }
  }

  private static LocalChildReport newChild(
      String task, String call, int ordinal, DelegationAdmission.Item item) {
    String title =
        TraceText.limit(
            StringUtils.normalizeSpace(
                TraceText.scrub(item.assignment().goal()).replaceAll("[\\p{Cc}\\p{Cf}]", " ")),
            80);
    return LocalChildReport.builder()
        .taskId(task)
        .childId(UUID.randomUUID().toString())
        .ordinal(ordinal)
        .title(title)
        .status(Conversation.RUNNING)
        .callId(call)
        .fingerprint(item.fingerprint())
        .steps(List.of())
        .build();
  }

  @Override
  public void accepted(Job job) {
    authorize(job.task());
    Binding binding = bindings.get(job.task().taskId());
    if (!owns(binding, job)) {
      return;
    }
    binding
        .run()
        .children()
        .update(
            job.childId(),
            current -> {
              if (current.jobId() != null && !current.jobId().equals(job.jobId())) {
                throw new LocalFailure(CONFLICT);
              }
              return current.toBuilder().jobId(job.jobId()).build();
            });
  }

  private boolean owns(Binding binding, Job job) {
    return binding != null
        && task(job.task().taskId()).equals(job.task())
        && binding.run().turn().children().stream()
            .anyMatch(c -> c.childId().equals(job.childId()));
  }

  @Override
  public boolean active(Job job) {
    Binding binding = bindings.get(job.task().taskId());
    if (!owns(binding, job) || !binding.run().keepWorking()) {
      return false;
    }
    LocalChildReport item = binding.run().children().get(job.childId());
    return item.running() && job.jobId().equals(item.jobId());
  }

  @Override
  public Worker open(Job job, String turnId) {
    Binding binding = require(job.task().taskId());
    LocalRun run = binding.run();
    String id = job.childId();
    SelectedTaskModel model =
        binding
            .runtime()
            .delegatedModel(
                request -> {
                  run.children().update(id, c -> c.toBuilder().requests(c.requests() + 1).build());
                  binding
                      .models()
                      .onChildReceipt(
                          request,
                          usage ->
                              run.children()
                                  .update(
                                      id,
                                      c ->
                                          c.toBuilder()
                                              .settled(c.settled() + 1)
                                              .usage(LocalModels.add(c.usage(), usage))
                                              .build()));
                });
    model.setKeepRunning(() -> active(job));
    List<AgentTool> tools =
        LocalChildReads.open(binding, journal.current().root(), id, () -> active(job));
    return new Worker(
        model, DelegatedScope.WORKSPACE, binding.snapshot().toolNames(), tools, run.deadline());
  }

  @Override
  public void progress(Job job, String turnId, int iteration) {
    require(job.task().taskId())
        .run()
        .children()
        .update(
            job.childId(),
            c ->
                c.running()
                    ? c.toBuilder().iteration(Math.max(iteration, c.iteration())).build()
                    : c);
  }

  private Job job(String taskId, String id) {
    LocalChildReport current = require(taskId).run().children().get(id);
    if (current.jobId() == null) {
      throw new LocalFailure(CHILD_EXPIRED);
    }
    return new Job(task(taskId), id, current.jobId());
  }

  void steer(String taskId, String id, String operation, String input) {
    Job job = job(taskId, id);
    if (!active(job)) {
      throw new LocalFailure(CHILD_EXPIRED);
    }
    try {
      jobs.steer(job, operation, input);
    } catch (BusinessException e) {
      throw new LocalFailure(
          e.getCode() == ErrorCode.OPERATION_CONFLICT ? CONFLICT : CHILD_EXPIRED);
    }
  }

  /** 未重新授权仍可撤回尚未送达的汇报，避免原模型不可用时会话无法关闭。 */
  void cancel(LocalRun run, String id, boolean suspended) {
    LocalChildReport existing = run.children().get(id);
    run.children()
        .update(
            id,
            c -> {
              if (c.running() || (suspended && c.wakeId() != null)) {
                return c.close().toBuilder()
                    .status(LocalFailure.CANCELLED)
                    .errorCode(DelegatedErrorCode.CANCELLED_BY_USER.getCode())
                    .build();
              }
              if (LocalFailure.CANCELLED.equals(c.status())) {
                return c;
              }
              throw new LocalFailure(CHILD_EXPIRED);
            });
    stop(existing);
  }

  void stopChildren(Turn turn) {
    turn.children().forEach(this::stop);
  }

  private void stop(LocalChildReport child) {
    // 主答受阻时业务回执已关闭，仍须通知 Durable 取消正在等待的模型请求。
    if (child.jobId() != null
        && (child.running()
            || DelegatedErrorCode.PARENT_CANCELLED.getCode().equals(child.errorCode()))) {
      jobs.cancel(new Job(task(child.taskId()), child.childId(), child.jobId()));
    }
  }

  void recoverAdmissions(LocalRun run) {
    run.turn().children().stream()
        .filter(LocalChildReport::running)
        .filter(c -> c.jobId() == null)
        .collect(
            Collectors.groupingBy(
                LocalChildReport::callId,
                Collectors.mapping(LocalChildReport::childId, Collectors.toList())))
        .forEach((id, batch) -> repairAdmission(run, id, batch));
  }

  /** 冷启动或框架提示回执未送达时，只核对已授权、已受理且还在执行的分工。 */
  void recoverReads() {
    jobs.recoverReads(
        () -> {
          for (Binding binding : bindings.values()) {
            for (LocalChildReport child : binding.run().turn().children()) {
              if (child.running() && child.jobId() != null) {
                jobs.reconcileRead(new Job(task(child.taskId()), child.childId(), child.jobId()));
              }
            }
          }
        });
  }

  private void repairAdmission(LocalRun run, String call, List<String> ids) {
    jobs.admitted(task(run.lease().taskId()), run.getOperationId() + ":" + call, ids)
        .ifPresentOrElse(
            jobs -> jobs.forEach(this::accepted),
            () ->
                ids.forEach(
                    id ->
                        run.children()
                            .update(
                                id,
                                c ->
                                    c.running()
                                        ? c.toBuilder()
                                            .status(Conversation.FAILED)
                                            .errorCode(DelegatedErrorCode.INTERNAL_ERROR.getCode())
                                            .build()
                                        : c)));
  }

  @Override
  public void completed(Result result) {
    Job job = result.job();
    Binding binding = bindings.get(job.task().taskId());
    if (!owns(binding, job)) {
      return;
    }
    binding
        .run()
        .children()
        .update(
            job.childId(),
            c -> {
              if (!c.running() || !job.jobId().equals(c.jobId())) {
                return c;
              }
              String error =
                  switch (result.status()) {
                    case SUCCEEDED -> null;
                    case "cancelled" -> DelegatedErrorCode.PARENT_CANCELLED.getCode();
                    default -> DelegatedErrorCode.MODEL_ERROR.getCode();
                  };
              return c.toBuilder()
                  .status(result.status())
                  .wakeId(
                      SUCCEEDED.equals(result.status()) && StringUtils.isNotBlank(result.summary())
                          ? result.wakeId()
                          : null)
                  .errorCode(error)
                  .steps(c.steps().stream().map(Conversation.Step::close).toList())
                  .build();
            });
  }

  @Override
  public void wake(Result result) {
    notifyParent.accept(result.job().task().taskId());
  }

  BackgroundCompletion completion(Turn turn) {
    if (!turn.waking()) {
      return null;
    }
    Turn original = journal.current().operation(turn.wakeFrom());
    if (!turn.taskId().equals(original.taskId())
        || !original.wakeOperation().equals(turn.operation())) {
      throw new LocalFailure(CONFLICT);
    }
    List<Outcome> outcomes = original.children().stream().map(this::outcome).toList();
    return new BackgroundCompletion(turn.operation(), outcomes);
  }

  private Outcome outcome(LocalChildReport item) {
    if (!SUCCEEDED.equals(item.status())) {
      return new Outcome(item.childId(), item.title(), item.status(), "", false);
    }
    Result result = jobs.get(new Job(task(item.taskId()), item.childId(), item.jobId()));
    if (!item.status().equals(result.status())) {
      throw new LocalFailure(CONFLICT);
    }
    return new Outcome(
        item.childId(), item.title(), item.status(), result.summary(), result.truncated());
  }
}
