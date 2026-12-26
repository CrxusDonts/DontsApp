package com.donts.backend.desktop;

import com.donts.backend.agent.application.execution.TraceText;
import com.donts.backend.agent.application.model.dto.ModelTokenUsage;
import com.donts.backend.agent.application.task.dto.DelegatedAssignment;
import com.donts.backend.agent.application.task.dto.DelegatedTaskBatch;
import com.donts.backend.agent.application.task.dto.DelegatedTaskOutcome;
import com.donts.backend.agent.application.task.dto.DelegatedTaskStepView;
import com.donts.backend.agent.application.task.dto.DelegatedTaskView;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.DelegatedTaskRuntime;
import com.donts.backend.agent.domain.task.model.DelegatedErrorCode;
import com.donts.backend.agent.infrastructure.engine.delegation.ActiveDelegatedRunRegistry;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.common.validation.RelativePath;
import com.donts.backend.desktop.Conversation.Step;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import java.util.function.Consumer;
import lombok.Getter;
import lombok.RequiredArgsConstructor;
import org.apache.commons.lang3.StringUtils;

/** 父运行内的临时子任务账本。每批原子准入，按调用号幂等，仅发送允许展示的操作与用量。 */
@RequiredArgsConstructor
final class DesktopChildren implements DelegatedTaskRuntime {
  /** 任务租约与取消围栏。 */
  private final LocalRun run;

  /** 只发送快照，不暴露子模型上下文。 */
  private final Consumer<DesktopChildReport> reports;

  /** 使用与云端相同的单停信号，每一轮互相隔离。 */
  @Getter private final ActiveDelegatedRunRegistry active = new ActiveDelegatedRunRegistry();

  /** 同一工具调用只运行一次。 */
  private final Map<String, Batch> batches = new HashMap<>();

  /** 本轮子任务，不跨会话或重启复用。 */
  private final Map<String, Child> children = new HashMap<>();

  /**
   * @param hash 规范化分工摘要
   * @param items 按原始顺序排列的子任务
   */
  private record Batch(String hash, List<Child> items) {
    DelegatedTaskBatch view(boolean started) {
      return new DelegatedTaskBatch(items.stream().map(item -> item.view).toList(), started);
    }
  }

  /** 每个子任务保存有界的父模型回执，只有白名单字段可以出现在进度中。 */
  private static final class Child {
    /** 本轮稳定序号。 */
    private final int ordinal;

    /** 向界面展示的分工目标。 */
    private final String title;

    /** 已经取得预算绑定的请求。 */
    private final Set<String> requests = new HashSet<>();

    /** 按请求 ID 去重的已结算用量。 */
    private final Map<String, ModelTokenUsage> receipts = new HashMap<>();

    /** 执行顺序与工具调用顺序一致。 */
    private final Map<String, Step> steps = new LinkedHashMap<>();

    /** 仅留在本轮内存中，用于向父模型重放结果。 */
    private DelegatedTaskView view;

    Child(int ordinal, DelegatedAssignment assignment) {
      this.ordinal = ordinal;
      this.title =
          TraceText.limit(
              StringUtils.normalizeSpace(
                  TraceText.scrub(assignment.goal()).replaceAll("[\\p{Cc}\\p{Cf}]", " ")),
              80);
      view =
          DelegatedTaskView.builder()
              .id(UUID.randomUUID().toString())
              .goal(assignment.goal())
              .role(assignment.role())
              .status(Conversation.RUNNING)
              .maxIterations(DelegatedAssignment.MAX_ITERATIONS)
              .build();
    }

    boolean running() {
      return Conversation.RUNNING.equals(view.status());
    }

    DesktopChildReport report() {
      List<Step> progress =
          running()
              ? List.copyOf(steps.values())
              : steps.values().stream().map(Step::close).toList();
      return DesktopChildReport.builder()
          .childId(view.id())
          .ordinal(ordinal)
          .title(title)
          .status(view.status())
          .requests(requests.size())
          .settled(receipts.size())
          .usage(LocalModels.total(receipts.values()))
          .steps(progress)
          .errorCode(view.errorCode())
          .build();
    }
  }

  @Override
  public synchronized DelegatedTaskBatch start(
      RunLease lease, String callId, List<DelegatedAssignment> assignments) {
    run.assertActive(lease);
    if (StringUtils.isBlank(callId)
        || assignments.isEmpty()
        || assignments.size() > DelegatedAssignment.MAX_BATCH) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    String hash = DigestUtils.sha256Hex(JsonUtils.toCanonicalJson(assignments));
    Batch previous = batches.get(callId);
    if (previous != null) {
      if (!previous.hash().equals(hash)) {
        throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
      }
      return previous.view(false);
    }
    if (children.size() + assignments.size() > DelegatedAssignment.MAX_PER_GOAL) {
      throw new BusinessException(ErrorCode.AGENT_BUDGET_EXHAUSTED);
    }
    List<Child> items = new ArrayList<>(assignments.size());
    for (DelegatedAssignment assignment : assignments) {
      Child child = new Child(children.size() + 1, assignment);
      children.put(child.view.id(), child);
      items.add(child);
    }
    Batch batch = new Batch(hash, List.copyOf(items));
    batches.put(callId, batch);
    items.forEach(child -> reports.accept(child.report()));
    return batch.view(true);
  }

  synchronized void request(String id, String request) {
    Child child = children.get(id);
    // 观测发生在父账本预留之后。若恰逢单停，仍需把已占用的额度记到这项分工。
    if (child.requests.add(request)) {
      reports.accept(child.report());
    }
  }

  synchronized void receipt(String id, String request, ModelTokenUsage usage) {
    Child child = children.get(id);
    if (child.requests.contains(request)
        && usage != null
        && usage.isTrustworthy()
        && child.receipts.putIfAbsent(request, usage) == null) {
      reports.accept(child.report());
    }
  }

  @Override
  public synchronized void recordIteration(
      RunLease lease, String childId, int iteration, String activity) {
    run.assertActive(lease);
    Child child = children.get(childId);
    if (child.running()) {
      child.view = child.view.toBuilder().iterationCount(iteration).build();
    }
  }

  @Override
  public synchronized DelegatedTaskStepView recordStepStart(
      RunLease lease,
      String childId,
      String kind,
      String title,
      String detailSummary,
      String inputJson,
      String activity) {
    run.assertActive(lease);
    Child child = children.get(childId);
    if (!child.running()) {
      return null;
    }
    String id = UUID.randomUUID().toString();
    child.steps.put(id, new Step(title, displayPath(detailSummary), Conversation.RUNNING));
    child.view = child.view.toBuilder().toolCallCount(child.steps.size()).build();
    reports.accept(child.report());
    return DelegatedTaskStepView.builder().id(id).build();
  }

  private static String displayPath(String raw) {
    // 工具校验前即产生开始事件，不将非法绝对路径、相对跳转或方向控制符写入操作记录。
    if (raw == null || ".".equals(raw)) {
      return raw;
    }
    try {
      for (String part : raw.split("/", -1)) {
        if (part.startsWith(".")
            || part.codePoints().anyMatch(c -> Character.getType(c) == Character.FORMAT)) {
          return null;
        }
        RelativePath.normalize(part);
      }
      return raw;
    } catch (IllegalArgumentException invalid) {
      return null;
    }
  }

  @Override
  public synchronized void finishStep(
      RunLease lease,
      String childId,
      String stepId,
      String status,
      String detailSummary,
      String outputPreview,
      String materialId,
      Long durationMs,
      String nextActivity) {
    run.assertActive(lease);
    Child child = children.get(childId);
    Step step = child.steps.get(stepId);
    if (child.running() && step != null && Conversation.RUNNING.equals(step.status())) {
      child.steps.put(
          stepId,
          new Step(
              step.tool(),
              step.path(),
              Conversation.COMPLETED.equals(status)
                  ? Conversation.COMPLETED
                  : Conversation.FAILED));
      reports.accept(child.report());
    }
  }

  @Override
  public void recordThinkingStep(
      RunLease lease,
      String childId,
      String title,
      String detailSummary,
      String thinkingText,
      Long durationMs) {
    // 本机不记录子任务思考内容。
  }

  @Override
  public synchronized DelegatedTaskView finish(
      RunLease lease, String id, DelegatedTaskOutcome outcome) {
    run.assertActive(lease);
    Child child = children.get(id);
    if (!child.running()) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    child.view =
        child.view.toBuilder()
            .status(outcome.status())
            .summary(outcome.summary())
            .errorCode(outcome.errorCode())
            .errorMessage(outcome.errorMessage())
            .durationMs(outcome.durationMs())
            .truncated(outcome.truncated())
            .fullResultChars(outcome.fullResultChars())
            .build();
    reports.accept(child.report());
    return child.view;
  }

  void stop(String id) {
    DesktopChildReport stopped;
    synchronized (this) {
      Child child = children.get(id);
      if (!run.keepRunning() || child == null || !child.running()) {
        throw new DesktopFailure("child_expired");
      }
      child.view =
          child.view.toBuilder()
              .status("cancelled")
              .errorCode(DelegatedErrorCode.CANCELLED_BY_USER.getCode())
              .errorMessage("用户已停止这项分工。")
              .build();
      stopped = child.report();
    }
    // 先中断在途请求。写盘或事件输出可能阻塞、失败，不能让它们决定是否发送停止信号。
    active.cancel(id);
    reports.accept(stopped);
  }

  /** 确认登记活跃句柄之前收到的停止信号也能阻止第一笔模型调用。 */
  synchronized void beforeStart(String id) {
    if (!children.get(id).running()) {
      active.cancel(id);
      throw new java.util.concurrent.CancellationException();
    }
  }

  @Override
  public synchronized void interrupted(RunLease lease, String childId) {
    Child child = children.get(childId);
    if (run.lease().equals(lease) && child != null && child.running()) {
      child.view =
          child.view.toBuilder()
              .status("cancelled")
              .errorCode(DelegatedErrorCode.PARENT_CANCELLED.getCode())
              .build();
      reports.accept(child.report());
    }
  }

  @Override
  public synchronized Optional<DelegatedTaskView> findCurrent(RunLease lease, String id) {
    run.assertActive(lease);
    return Optional.ofNullable(children.get(id)).map(child -> child.view);
  }

  @Override
  public Optional<String> fullResultRef(RunLease lease, String id) {
    return Optional.empty();
  }
}
