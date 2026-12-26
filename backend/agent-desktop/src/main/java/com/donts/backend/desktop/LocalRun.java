package com.donts.backend.desktop;

import com.donts.backend.agent.application.capability.TaskToolCatalog;
import com.donts.backend.agent.application.execution.dto.ExecutionItem;
import com.donts.backend.agent.application.execution.dto.ExecutionItemDetail;
import com.donts.backend.agent.application.execution.port.ExecutionRecorder;
import com.donts.backend.agent.application.execution.port.RunControl;
import com.donts.backend.agent.application.model.dto.ModelTokenUsage;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.AnswerControl;
import com.donts.backend.agent.application.task.port.StreamSink;
import com.donts.backend.agent.application.task.port.TaskFence;
import com.donts.backend.agent.domain.approval.ApprovalState;
import com.donts.backend.agent.domain.approval.ApprovalState.Outcome;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.domain.task.model.HistoryWindow;
import com.donts.backend.desktop.Conversation.Effect;
import com.donts.backend.desktop.Conversation.Step;
import com.donts.backend.desktop.Conversation.Turn;
import com.donts.backend.desktop.workspace.WorkspaceApproval;
import com.donts.backend.desktop.workspace.WorkspaceRequest;
import com.donts.backend.desktop.workspace.WorkspaceTools.CommandMode;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.CancellationException;
import java.util.function.Consumer;
import java.util.function.Supplier;
import lombok.Getter;
import lombok.Setter;
import reactor.core.publisher.Mono;
import reactor.core.publisher.Sinks;

/** 单轮租约。控制面和模型回调共享同一把锁，终态落盘后迟到的信号没有写权限。 */
final class LocalRun
    implements RunControl,
        TaskFence,
        StreamSink,
        AnswerControl,
        ExecutionRecorder,
        WorkspaceApproval {
  /** 主回答增量与最终正文。 */
  private static final String TEXT = "text";

  /** 本机协议中的child。 */
  private static final String CHILD = "child";

  /** 本机每轮的墙钟预算，包含审批等待。 */
  private final Instant end;

  /** 仅持有本次任务上下文，不跨账号和进程使用。 */
  private final RunLease lease;

  /** 防止同任务被唤醒后，前一回合的异步回调污染新答。 */
  @Getter private final String operationId;

  /** 同一会话各轮只共享业务回执与有序输出，不共享模型凭据。 */
  private final DesktopJournal journal;

  /** 已退出的宿主不能生成新回执或提交工作区修改。 */
  private volatile boolean detached;

  /** 真正释放工作区副作用前核验框架的执行权。 */
  @Setter private volatile Runnable verifyApproval = () -> {};

  /** 通知共享循环取消订阅。 */
  private final Sinks.Empty<Void> stopped = Sinks.empty();

  /** 正文按流追加，边界和审批前持久化。 */
  private final StringBuilder text = new StringBuilder();

  /** 一条工具轨迹从运行中更新到终态，不保存工具参数和正文。 */
  private final Map<String, Step> steps = new LinkedHashMap<>();

  /** 不允许与后续任务共用的结束标记。 */
  private volatile boolean terminal;

  /** 由用户或进程退出触发。 */
  private volatile boolean cancelled;

  /** 存储出错或外部结果未知时停止后续动作。 */
  private volatile String blocker;

  /** 最近正文快照时间。 */
  private long flushedAt;

  /** 并行调用依次确认，同一时刻只允许一份提案。 */
  private Map<String, Object> pending;

  /** 控制面已记录的决定。 */
  private Boolean decision;

  /** 思考只推送状态，不输出或保存模型私有推理。 */
  private boolean thinking;

  /** 审批标识字段。 */
  private static final String APPROVAL_ID = "approvalId";

  /** 只绑定接纳时探测到的执行路径。重开历史不携带这次执行权。 */
  @Getter private final CommandMode commandMode;

  LocalRun(Conversation conversation, DesktopStore files, Consumer<Map<String, Object>> output) {
    this(new DesktopJournal(files, output, conversation), conversation.last(), CommandMode.NONE);
  }

  LocalRun(DesktopJournal journal, Turn admitted, CommandMode commandMode) {
    this.commandMode = commandMode;
    this.journal = journal;
    Conversation conversation = journal.current();
    String id = admitted.taskId();
    operationId = admitted.operation();
    end = Instant.ofEpochMilli(admitted.deadlineMillis());
    terminal = !admitted.active();
    text.append(admitted.answer());
    admitted.steps().forEach(step -> steps.put(UUID.randomUUID().toString(), step.close()));
    lease =
        RunLease.builder()
            .ownerId("desktop")
            .conversationId(conversation.id())
            .taskId(id)
            .runId(UUID.randomUUID().toString())
            .fencing(admitted.ordinal())
            .goalRevision(1)
            .build();
  }

  HistoryWindow history() {
    return journal.store().history(lease.conversationId(), operationId);
  }

  DesktopDatabase database() {
    return journal.store().database();
  }

  RunLease lease() {
    return lease;
  }

  @Override
  public boolean keepRunning() {
    return !terminal && keepWorking();
  }

  Turn turn() {
    return journal.current().operation(operationId);
  }

  boolean keepWorking() {
    return !detached
        && !cancelled
        && blocker == null
        && Instant.now().isBefore(end)
        && (!terminal || turn().live());
  }

  void requireWorking(RunLease current) {
    if (!lease.equals(current) || !keepWorking()) {
      throw new CancellationException();
    }
  }

  void detach() {
    synchronized (this) {
      detached = true;
      notifyAll();
    }
    stopped.tryEmitEmpty();
  }

  @Override
  public Instant deadline() {
    return end;
  }

  @Override
  public Mono<Void> cancelSignal() {
    return stopped.asMono();
  }

  /** 同步接受停止意图。若主答已交付，由宿主停止仍待交付的分工。 */
  boolean cancel() {
    synchronized (this) {
      if (terminal) {
        return false;
      }
      if (cancelled) {
        return true;
      }
      cancelled = true;
      notifyAll();
    }
    stopped.tryEmitEmpty();
    return true;
  }

  @Override
  public void assertActive(RunLease current) {
    if (!lease.equals(current) || !keepRunning()) {
      throw new CancellationException();
    }
  }

  @Override
  public synchronized <T> T fenced(RunLease current, Supplier<T> work) {
    assertActive(current);
    return work.get();
  }

  synchronized Map<String, Object> view() {
    Conversation saved = journal.current();
    Map<String, Object> result = saved.update(withText()).view();
    result.put("updatedAt", saved.updatedAt());
    if (pending != null && decision == null && keepRunning()) {
      result.put("approval", pending);
    }
    return result;
  }

  private Turn withText() {
    if (terminal && !turn().active()) {
      return turn();
    }
    return turn().toBuilder().answer(text.toString()).steps(List.copyOf(steps.values())).build();
  }

  private void persist(Turn turn) {
    if (detached) {
      throw new CancellationException();
    }
    try {
      journal.save(turn);
    } catch (DesktopFailure error) {
      blocker = DesktopFailure.STORAGE;
      throw error;
    }
    flushedAt = System.nanoTime();
  }

  private void emit(String event, Map<String, ?> fields) {
    journal.emit(event, lease.taskId(), turn().input().operationId(), fields);
  }

  @Override
  public synchronized void accept(String delta) {
    assertActive(lease);
    if (delta == null || delta.isEmpty()) {
      return;
    }
    text.append(delta);
    thinking = false;
    if (System.nanoTime() - flushedAt >= Duration.ofMillis(500).toNanos()) {
      boundary();
    }
    emit("delta", Map.of(TEXT, delta));
  }

  @Override
  public synchronized void thinking(String ignored) {
    if (!thinking && keepRunning()) {
      progress(lease, "thinking");
      thinking = true;
    }
  }

  @Override
  public synchronized void boundary() {
    if (keepRunning() && !turn().answer().contentEquals(text)) {
      persist(withText());
    }
  }

  @Override
  public synchronized void progress(RunLease current, String action) {
    assertActive(current);
    if (action != null && !action.isBlank()) {
      emit("activity", Map.of("action", action));
    }
  }

  @Override
  public synchronized void toolExecution(RunLease current, ExecutionItemDetail detail) {
    ExecutionItem item = detail.item();
    if (!"tool".equals(item.kind()) || !keepRunning()) {
      return;
    }
    progress(current, item.name());
    if (TaskToolCatalog.LOCAL_READS.contains(item.name())) {
      String state =
          switch (item.status()) {
            case Conversation.COMPLETED, Conversation.RUNNING -> item.status();
            default -> Conversation.FAILED;
          };
      steps.put(item.id(), new Step(item.name(), item.workspacePath(), state));
    }
  }

  @Override
  public synchronized void retryAnswer(RunLease current) {
    assertActive(current);
    boundary();
  }

  @Override
  public synchronized void discardAnswer(RunLease current) {
    assertActive(current);
    replace("");
    boundary();
  }

  private void replace(String value) {
    if (!value.contentEquals(text)) {
      text.setLength(0);
      text.append(value);
      emit("reset", Map.of(TEXT, value));
    }
  }

  synchronized void admitChildren(List<DesktopChildReport> batch) {
    assertActive(lease);
    List<DesktopChildReport> entries = new ArrayList<>(turn().children());
    entries.addAll(batch);
    Turn changed = withText().toBuilder().children(entries).build();
    persist(changed);
    batch.forEach(item -> emit(CHILD, Map.of(CHILD, item.view())));
  }

  DesktopChildReport child(String id) {
    return turn().children().stream()
        .filter(c -> c.childId().equals(id))
        .findFirst()
        .orElseThrow(() -> new DesktopFailure("child_expired"));
  }

  synchronized void updateChild(
      String id, java.util.function.UnaryOperator<DesktopChildReport> update) {
    DesktopChildReport current = child(id);
    DesktopChildReport next = update.apply(current);
    if (detached || current.equals(next)) {
      return;
    }
    List<DesktopChildReport> entries = new ArrayList<>(turn().children());
    entries.set(entries.indexOf(current), next);
    Turn changed = withText().toBuilder().children(entries).build();
    persist(changed);
    if (!current.view().equals(next.view())) {
      emit(CHILD, Map.of(CHILD, next.view()));
    }
  }

  synchronized void meter(int requests, int settled, ModelTokenUsage usage, int toolCount) {
    if (!detached && blocker == null) {
      Turn metered =
          withText().toBuilder()
              .requests(requests)
              .settled(settled)
              .usage(usage)
              .toolCount(toolCount)
              .build();
      persist(metered);
    }
  }

  @Override
  public synchronized boolean confirm(WorkspaceRequest request) throws InterruptedException {
    while (pending != null) {
      awaitChange();
    }
    assertActive(lease);
    String id = UUID.randomUUID().toString();
    List<Effect> effects = new ArrayList<>(turn().effects());
    Effect awaiting = Effect.pending(id, request);
    effects.add(awaiting);
    Turn proposed = withText().toBuilder().status(Conversation.AWAITING).effects(effects).build();
    persist(proposed);
    Map<String, Object> details = new LinkedHashMap<>();
    details.put(APPROVAL_ID, id);
    details.put("tool", request.tool());
    details.put("path", request.path());
    details.put("preview", request.preview());
    if (AgentToolNames.EXECUTE.equals(request.tool())) {
      details.put(Conversation.COMMAND_MODE, turn().input().commandMode());
      awaiting.describeScope(details);
    }
    pending = Map.copyOf(details);
    try {
      emit("approval", pending);
      while (decision == null) {
        awaitChange();
      }
      assertActive(lease);
      return decision;
    } finally {
      decision = null;
      pending = null;
      notifyAll();
    }
  }

  private void awaitChange() throws InterruptedException {
    assertActive(lease);
    wait(Math.max(1, Duration.between(Instant.now(), end).toMillis()));
  }

  synchronized void decide(String id, boolean approved) {
    Effect proposal =
        turn().effects().stream()
            .filter(e -> e.id().equals(id))
            .findFirst()
            .orElseThrow(() -> new DesktopFailure(DesktopFailure.EXPIRED));
    boolean expired = pending == null || !id.equals(pending.get(APPROVAL_ID)) || !keepRunning();
    ApprovalState.Decision action =
        proposal.approval().decide(approved, decision != null && decision == approved, expired);
    switch (action) {
      case EXECUTE -> verifyApproval.run();
      case REJECT -> {}
      case REPLAY, CONFLICT, EXPIRE -> throw new DesktopFailure(DesktopFailure.EXPIRED);
    }
    persist(changeEffect(proposal, action.next(), null));
    decision = approved;
    notifyAll();
  }

  private Turn changeEffect(Effect target, ApprovalState next, CommandReceipt command) {
    Effect changed = target.toBuilder().approval(next).command(command).build();
    List<Effect> effects =
        turn().effects().stream().map(e -> e.id().equals(target.id()) ? changed : e).toList();
    String status =
        effects.stream().anyMatch(e -> e.approval() == ApprovalState.PENDING)
            ? Conversation.AWAITING
            : Conversation.RUNNING;
    return withText().toBuilder().status(status).effects(effects).build();
  }

  private Turn effectResult(WorkspaceRequest request, Outcome outcome, CommandReceipt command) {
    Effect executed =
        turn().effects().stream()
            .filter(
                e ->
                    e.approval() == ApprovalState.EXECUTING
                        && request.digest().equals(e.digest())
                        && request.tool().equals(e.tool()))
            .findFirst()
            .orElseThrow(() -> new DesktopFailure(DesktopFailure.EXPIRED));
    return changeEffect(executed, executed.approval().settle(outcome), command);
  }

  @Override
  public synchronized void recordResult(
      WorkspaceRequest request, Outcome outcome, CommandReceipt command) {
    if (terminal) {
      return;
    }
    if (outcome == Outcome.UNKNOWN) {
      blocker = DesktopFailure.UNCERTAIN;
      notifyAll();
    }
    persist(effectResult(request, outcome, command));
  }

  /** 只在本账号业务库中提交记忆修订和相应回执，事务内不等待用户或模型。 */
  synchronized void commitMemory(WorkspaceRequest request, DesktopDatabase.Work<Void> mutation) {
    assertActive(lease);
    if (!AgentToolNames.MEMORY.equals(request.tool())) {
      throw new DesktopFailure(DesktopFailure.INVALID);
    }
    Turn success = effectResult(request, Outcome.SUCCESS, null);
    try {
      verifyApproval.run();
      journal.save(success, mutation);
    } catch (RuntimeException failure) {
      recordResult(request, Outcome.FAILED, null);
      throw failure;
    }
  }

  synchronized void finish(String answer, String failure, Runnable afterSave) {
    if (terminal || detached) {
      return;
    }
    String code = terminalCode(failure);
    if (code == null) {
      replace(answer);
    }
    String outcome =
        code == null
            ? Conversation.COMPLETED
            : DesktopFailure.CANCELLED.equals(code)
                ? DesktopFailure.CANCELLED
                : Conversation.FAILED;
    Turn result = withText().finish(outcome, code);
    try {
      persist(result);
    } catch (DesktopFailure error) {
      // 回到最后一个已落盘的正文和审批账本。仍无法写入时，不能给客户端或 Durable 确认终态。
      result = turn().finish(Conversation.FAILED, DesktopFailure.STORAGE);
      persist(result);
    }
    terminal = true;
    notifyAll();
    afterSave.run();
    Map<String, Object> done = new HashMap<>();
    result.details(done);
    if (!DesktopFailure.STORAGE.equals(result.code())) {
      try {
        done.put("contextUsage", DesktopContext.usage(journal.store(), journal.current()));
      } catch (DesktopFailure ignored) {
        // 已完成的回执不能因额外的上下文估算失败而丢失。重连时会重新计算。
      }
    }
    done.put("status", result.status());
    done.put(TEXT, result.answer());
    if (result.code() != null) {
      done.putAll(DesktopFailure.error(result.code()));
    }
    emit("done", done);
  }

  private String terminalCode(String failure) {
    if (DesktopFailure.UNCERTAIN.equals(failure)) {
      return failure;
    }
    if (blocker != null) {
      return blocker;
    }
    if (cancelled) {
      return DesktopFailure.CANCELLED;
    }
    return Instant.now().isBefore(end) ? failure : DesktopFailure.TIMEOUT;
  }
}
