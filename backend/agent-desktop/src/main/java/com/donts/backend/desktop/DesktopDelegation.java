package com.donts.backend.desktop;

import com.donts.backend.agent.application.execution.TraceText;
import com.donts.backend.agent.application.task.dto.BackgroundCompletion;
import com.donts.backend.agent.application.task.dto.BackgroundCompletion.Outcome;
import com.donts.backend.agent.application.task.dto.DelegatedAssignment;
import com.donts.backend.agent.application.task.dto.DelegatedTaskView;
import com.donts.backend.agent.domain.task.model.DelegatedErrorCode;
import com.donts.backend.agent.infrastructure.engine.delegation.DelegatedScope;
import com.donts.backend.agent.infrastructure.engine.delegation.DelegatedTaskEngine;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentJobs;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.desktop.Conversation.Turn;
import com.donts.backend.desktop.DesktopEngine.Binding;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.durable.SessionBackend;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.function.Consumer;
import java.util.stream.Collectors;
import lombok.Getter;
import org.apache.commons.lang3.StringUtils;
import reactor.core.scheduler.Schedulers;

/** 本机只提供原任务的权限与账本。工作线程、指令、取消和唤醒全部使用框架 Job。 */
final class DesktopDelegation implements SuperAgentHost {
  /** 仅成功且有可用证据的结果可以触发续跑。 */
  private static final String SUCCEEDED = "succeeded";

  /** 本机协议中的operation_conflict。 */
  private static final String CONFLICT = "operation_conflict";

  /** 本机协议中的child_expired。 */
  private static final String CHILD_EXPIRED = "child_expired";

  /** 同一账号内的单个本地会话。 */
  private final DesktopJournal journal;

  /** 由本次进程校验过的原始任务凭据，未授权时不得打开模型。 */
  private final Map<String, Binding> bindings;

  /** 完成通知复用原主线程，排在已接纳的消息之后。 */
  private final Consumer<String> notifyParent;

  /** 注册在同一执行宿主上的后台角色与路由。 */
  @Getter private final SuperAgentJobs jobs;

  DesktopDelegation(
      SessionBackend backend,
      DesktopJournal journal,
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
    return new Task("desktop", journal.current().id(), taskId);
  }

  @Override
  public void authorize(Task task) {
    if (!task.equals(task(task.taskId()))) {
      throw new DesktopFailure(CHILD_EXPIRED);
    }
    journal.current().turn(task.taskId());
  }

  private Binding require(String taskId) {
    Binding binding = bindings.get(taskId);
    if (binding == null) {
      throw new DesktopFailure(CHILD_EXPIRED);
    }
    return binding;
  }

  private List<DelegatedTaskView> start(LocalRun run, String id, List<DelegatedAssignment> items) {
    Task task = task(run.lease().taskId());
    List<DesktopChildReport> admitted = admit(run, id, items);
    List<Assignment> work = new ArrayList<>();
    for (int i = 0; i < items.size(); i++) {
      work.add(new Assignment(admitted.get(i).childId(), items.get(i)));
    }
    // 不持有进度锁进入 SQLite。执行端可能在受理返回前就接到相同的 jobId。
    if (admitted.stream().anyMatch(DesktopChildReport::running)) {
      try {
        jobs.start(task, run.getOperationId() + ":" + id, work).forEach(this::accepted);
      } catch (RuntimeException failure) {
        // 提交回执可能在 SQLite 提交后丢失。只按原调用号核对，绝不另派一批。
        repairAdmission(run, id, admitted);
        throw failure;
      }
    }
    return admitted.stream()
        .map(
            item ->
                DelegatedTaskView.builder()
                    .id(item.childId())
                    .goal(item.title())
                    .status(item.status())
                    .build())
        .toList();
  }

  private List<DesktopChildReport> admit(
      LocalRun run, String call, List<DelegatedAssignment> items) {
    String fingerprint = DigestUtils.sha256Hex(JsonUtils.toCanonicalJson(items));
    synchronized (run) {
      run.assertActive(run.lease());
      List<DesktopChildReport> existing = run.turn().children();
      List<DesktopChildReport> same =
          existing.stream().filter(c -> call.equals(c.callId())).toList();
      if (!same.isEmpty()) {
        if (same.size() != items.size()
            || same.stream().anyMatch(c -> !fingerprint.equals(c.fingerprint()))) {
          throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
        }
        return same;
      }
      int total =
          journal.current().turns().stream()
              .filter(t -> t.taskId().equals(run.lease().taskId()))
              .mapToInt(t -> t.children().size())
              .sum();
      if (total + items.size() > DelegatedAssignment.MAX_PER_GOAL) {
        throw new BusinessException(ErrorCode.AGENT_BUDGET_EXHAUSTED);
      }
      List<DesktopChildReport> batch = new ArrayList<>();
      for (DelegatedAssignment item : items) {
        String title =
            TraceText.limit(
                StringUtils.normalizeSpace(
                    TraceText.scrub(item.goal()).replaceAll("[\\p{Cc}\\p{Cf}]", " ")),
                80);
        DesktopChildReport child =
            DesktopChildReport.builder()
                .taskId(run.lease().taskId())
                .childId(UUID.randomUUID().toString())
                .ordinal(existing.size() + batch.size() + 1)
                .title(title)
                .status(Conversation.RUNNING)
                .callId(call)
                .fingerprint(fingerprint)
                .steps(List.of())
                .build();
        batch.add(child);
      }
      run.admitChildren(batch);
      return batch;
    }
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
        .updateChild(
            job.childId(),
            current -> {
              if (current.jobId() != null && !current.jobId().equals(job.jobId())) {
                throw new DesktopFailure(CONFLICT);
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
    DesktopChildReport item = binding.run().child(job.childId());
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
                  run.updateChild(id, c -> c.toBuilder().requests(c.requests() + 1).build());
                  binding
                      .models()
                      .onChildReceipt(
                          request,
                          usage ->
                              run.updateChild(
                                  id,
                                  c ->
                                      c.toBuilder()
                                          .settled(c.settled() + 1)
                                          .usage(LocalModels.add(c.usage(), usage))
                                          .build()));
                });
    model.setKeepRunning(() -> active(job));
    List<AgentTool> tools =
        DesktopChildReads.open(binding, journal.current().root(), id, () -> active(job));
    return new Worker(
        model, DelegatedScope.WORKSPACE, binding.snapshot().toolNames(), tools, run.deadline());
  }

  @Override
  public void progress(Job job, String turnId, int iteration) {
    require(job.task().taskId())
        .run()
        .updateChild(
            job.childId(),
            c ->
                c.running()
                    ? c.toBuilder().iteration(Math.max(iteration, c.iteration())).build()
                    : c);
  }

  private Job job(String taskId, String id) {
    DesktopChildReport current = require(taskId).run().child(id);
    if (current.jobId() == null) {
      throw new DesktopFailure(CHILD_EXPIRED);
    }
    return new Job(task(taskId), id, current.jobId());
  }

  void steer(String taskId, String id, String operation, String input) {
    Job job = job(taskId, id);
    if (!active(job)) {
      throw new DesktopFailure(CHILD_EXPIRED);
    }
    try {
      jobs.steer(job, operation, input);
    } catch (BusinessException e) {
      throw new DesktopFailure(
          e.getCode() == ErrorCode.OPERATION_CONFLICT ? CONFLICT : CHILD_EXPIRED);
    }
  }

  /** 尚未绑定凭据时也能放弃未送达的汇报，避免失去密钥后会话无法关闭。 */
  void cancel(LocalRun run, String id, boolean suspended) {
    DesktopChildReport existing = run.child(id);
    run.updateChild(
        id,
        c -> {
          if (c.running() || (suspended && c.wakeId() != null)) {
            return c.close().toBuilder()
                .status(DesktopFailure.CANCELLED)
                .errorCode(DelegatedErrorCode.CANCELLED_BY_USER.getCode())
                .build();
          }
          if (DesktopFailure.CANCELLED.equals(c.status())) {
            return c;
          }
          throw new DesktopFailure(CHILD_EXPIRED);
        });
    stop(existing);
  }

  void stopChildren(Turn turn) {
    turn.children().forEach(this::stop);
  }

  private void stop(DesktopChildReport child) {
    if (child.running() && child.jobId() != null) {
      jobs.cancel(
          new Job(task(child.taskId()), child.childId(), child.jobId()),
          "cancel:" + child.childId());
    }
  }

  void recover(LocalRun run) {
    run.turn().children().stream()
        .filter(DesktopChildReport::running)
        .filter(c -> c.jobId() == null)
        .collect(Collectors.groupingBy(DesktopChildReport::callId))
        .forEach((id, batch) -> repairAdmission(run, id, batch));
    for (DesktopChildReport child : run.turn().children()) {
      if (child.running() && child.jobId() != null) {
        jobs.reconcileRead(new Job(task(child.taskId()), child.childId(), child.jobId()));
      }
    }
  }

  private void repairAdmission(LocalRun run, String call, List<DesktopChildReport> batch) {
    List<String> ids = batch.stream().map(DesktopChildReport::childId).toList();
    jobs.admitted(task(run.lease().taskId()), run.getOperationId() + ":" + call, ids)
        .ifPresentOrElse(
            jobs -> jobs.forEach(this::accepted),
            () ->
                ids.forEach(
                    id ->
                        run.updateChild(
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
        .updateChild(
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
      throw new DesktopFailure(CONFLICT);
    }
    List<Outcome> outcomes =
        original.children().stream().map(item -> outcome(original, item)).toList();
    return new BackgroundCompletion(turn.operation(), original.answer(), outcomes);
  }

  private Outcome outcome(Turn original, DesktopChildReport item) {
    if (!SUCCEEDED.equals(item.status())) {
      return new Outcome(item.childId(), item.title(), item.status(), "", false);
    }
    Result result = jobs.get(new Job(task(original.taskId()), item.childId(), item.jobId()));
    if (!item.status().equals(result.status())) {
      throw new DesktopFailure(CONFLICT);
    }
    return new Outcome(
        item.childId(), item.title(), item.status(), result.summary(), result.truncated());
  }
}
