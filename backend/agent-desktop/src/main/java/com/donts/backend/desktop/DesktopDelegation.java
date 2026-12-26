package com.donts.backend.desktop;

import com.donts.backend.agent.application.execution.TraceText;
import com.donts.backend.agent.application.task.dto.DelegatedAssignment;
import com.donts.backend.agent.application.task.dto.DelegatedTaskView;
import com.donts.backend.agent.domain.task.model.DelegatedErrorCode;
import com.donts.backend.agent.infrastructure.engine.delegation.DelegatedScope;
import com.donts.backend.agent.infrastructure.engine.delegation.DelegatedTaskEngine;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.agent.infrastructure.engine.superagent.BackgroundSummary;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentJobs;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.desktop.DesktopEngine.Binding;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.durable.SessionBackend;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.UUID;
import java.util.function.Consumer;
import lombok.Getter;
import org.apache.commons.lang3.StringUtils;
import reactor.core.scheduler.Schedulers;

/** 本机只提供原任务的权限与账本。工作线程、指令、取消和唤醒全部使用框架 Job。 */
final class DesktopDelegation implements SuperAgentHost {
  /** 本机协议中的operation_conflict。 */
  private static final String CONFLICT = "operation_conflict";

  /** 本机协议中的child_expired。 */
  private static final String CHILD_EXPIRED = "child_expired";

  /** 同一账号内的单个本地会话。 */
  private final DesktopJournal journal;

  /** 由本次进程校验过的原始任务凭据，未授权时不得打开模型。 */
  private final Map<String, Binding> bindings;

  /** 完成通知复用原主线程，排在已接纳的消息之后。 */
  private final Consumer<Result> notifyParent;

  /** 注册在同一执行宿主上的后台角色与路由。 */
  @Getter private final SuperAgentJobs jobs;

  DesktopDelegation(
      SessionBackend backend,
      DesktopJournal journal,
      Map<String, Binding> bindings,
      Consumer<Result> notifyParent) {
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
    jobs.start(task, id, work).forEach(this::accepted);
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
      if (existing.size() + items.size() > DelegatedAssignment.MAX_PER_GOAL) {
        throw new BusinessException(ErrorCode.AGENT_BUDGET_EXHAUSTED);
      }
      List<DesktopChildReport> batch = new ArrayList<>();
      for (DelegatedAssignment item : items) {
        String title =
            TraceText.limit(
                StringUtils.normalizeSpace(
                    TraceText.scrub(item.goal()).replaceAll("[\\p{Cc}\\p{Cf}]", " ")),
                80);
        batch.add(
            DesktopChildReport.builder()
                .taskId(run.lease().taskId())
                .childId(UUID.randomUUID().toString())
                .ordinal(existing.size() + batch.size() + 1)
                .title(title)
                .status(Conversation.RUNNING)
                .callId(call)
                .fingerprint(fingerprint)
                .steps(List.of())
                .build());
      }
      run.admitChildren(batch);
      return batch;
    }
  }

  @Override
  public void accepted(Job job) {
    authorize(job.task());
    Binding binding = bindings.get(job.task().taskId());
    if (binding == null) {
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

  @Override
  public boolean active(Job job) {
    Binding binding = bindings.get(job.task().taskId());
    if (binding == null
        || !task(job.task().taskId()).equals(job.task())
        || !binding.run().keepWorking()) {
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
            .selected()
            .forDelegation(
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
    try {
      jobs.steer(job, operation, input);
    } catch (BusinessException e) {
      throw new DesktopFailure(
          e.getCode() == ErrorCode.OPERATION_CONFLICT ? CONFLICT : CHILD_EXPIRED);
    }
  }

  void cancel(String taskId, String id) {
    LocalRun run = require(taskId).run();
    run.updateChild(
        id,
        c ->
            c.running()
                ? c.close().toBuilder()
                    .errorCode(DelegatedErrorCode.CANCELLED_BY_USER.getCode())
                    .build()
                : c);
    if (run.child(id).jobId() != null) {
      jobs.cancel(job(taskId, id), "cancel:" + id);
    }
  }

  @Override
  public void completed(Result result) {
    Job job = result.job();
    Binding binding = bindings.get(job.task().taskId());
    if (binding == null || !task(job.task().taskId()).equals(job.task())) {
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
                    case "succeeded" -> null;
                    case "cancelled" -> DelegatedErrorCode.PARENT_CANCELLED.getCode();
                    default -> DelegatedErrorCode.MODEL_ERROR.getCode();
                  };
              return c.toBuilder()
                  .status(result.status())
                  .wakeId(result.wakeId())
                  .errorCode(error)
                  .steps(c.steps().stream().map(Conversation.Step::close).toList())
                  .build();
            });
  }

  @Override
  public void wake(Result result) {
    Job job = result.job();
    Binding binding = bindings.get(job.task().taskId());
    if (binding != null && result.wakeId().equals(binding.run().child(job.childId()).wakeId())) {
      notifyParent.accept(result);
    }
  }

  void deliver(String taskId, String childId, String wakeId, DesktopEngine engine) {
    Binding binding = require(taskId);
    LocalRun run = binding.run();
    DesktopChildReport item = run.child(childId);
    if (!Objects.equals(wakeId, item.wakeId())) {
      return;
    }
    String operation = DesktopChildReport.operationId(wakeId);
    if (!journal.reported(operation)) {
      String text = "后台任务「" + item.title() + "」未能完成。";
      if ("succeeded".equals(item.status())) {
        Result result = jobs.get(job(taskId, childId));
        if (!wakeId.equals(result.wakeId())) {
          throw new DesktopFailure(CONFLICT);
        }
        text = summary(engine, binding, item, result);
      }
      journal.report(new Conversation.Report(operation, taskId, childId, text));
    }
    run.updateChild(childId, c -> c.toBuilder().wakeId(null).build());
  }

  private static String summary(
      DesktopEngine engine, Binding binding, DesktopChildReport item, Result result) {
    LocalRun run = binding.run();
    Duration time = Duration.between(Instant.now(), run.deadline());
    if (time.isPositive() && StringUtils.isNotBlank(result.summary())) {
      try {
        return BackgroundSummary.generate(
            engine.reportModel(binding),
            run.turn().input().text(),
            run.turn().answer(),
            item.title(),
            result,
            time);
      } catch (RuntimeException failed) {
        // 额度不足或模型不可用时仍然交付已完成的结果，不重跑子任务。
      }
    }
    return "后台任务「" + item.title() + "」的结果：\n" + result.summary();
  }
}
