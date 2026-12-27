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
import com.donts.backend.agent.domain.task.model.HistoryWindow;
import com.donts.backend.desktop.Conversation.Step;
import com.donts.backend.desktop.Conversation.Turn;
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
import java.util.function.Supplier;
import lombok.Getter;
import reactor.core.publisher.Mono;
import reactor.core.publisher.Sinks;

/** 单轮租约。控制面和模型回调共享同一把锁，终态落盘后迟到的信号没有写权限。 */
final class LocalRun
    implements RunControl, TaskFence, StreamSink, AnswerControl, ExecutionRecorder {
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

  /** 此轮工具的单次审批账本，与消息、用量和分工共用同一把写锁。 */
  @Getter(lombok.AccessLevel.PACKAGE)
  @lombok.experimental.Accessors(fluent = true)
  private final DesktopApprovals approvals = new DesktopApprovals(this);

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

  /** 思考只推送状态，不输出或保存模型私有推理。 */
  private boolean thinking;

  /** 只绑定接纳时探测到的执行路径。重开历史不携带这次执行权。 */
  @Getter private final CommandMode commandMode;

  LocalRun(DesktopJournal journal, Turn admitted, CommandMode commandMode) {
    this.commandMode = commandMode;
    this.journal = journal;
    Conversation conversation = journal.current();
    String id = admitted.taskId();
    operationId = admitted.operation();
    end = Instant.ofEpochMilli(admitted.deadlineMillis());
    terminal = !admitted.active();
    text.append(admitted.answer());
    admitted.steps().forEach(step -> steps.put(step.callId(), step));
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
    approvals.visible().ifPresent(details -> result.put("approval", details));
    return result;
  }

  Turn withText() {
    if (terminal && !turn().active()) {
      return turn();
    }
    return turn().toBuilder().answer(text.toString()).steps(List.copyOf(steps.values())).build();
  }

  private void persist(Turn turn) {
    persist(turn, null);
  }

  private void persist(Turn turn, DesktopDatabase.Work<Void> mutation) {
    if (detached) {
      throw new CancellationException();
    }
    try {
      journal.save(turn, mutation);
    } catch (DesktopFailure error) {
      blocker = DesktopFailure.STORAGE;
      throw error;
    }
    flushedAt = System.nanoTime();
  }

  void emit(String event, Map<String, ?> fields) {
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
      // 外部目录发现同样以 tool_search 开始。挂起时无法推断成败，由受控回执结算原步骤。
      if (turn().effects().stream().anyMatch(e -> e.callId().equals(item.callId()))) {
        return;
      }
      String state =
          switch (item.status()) {
            case Conversation.COMPLETED, Conversation.RUNNING -> item.status();
            default -> Conversation.FAILED;
          };
      steps.put(item.callId(), new Step(item.callId(), item.name(), item.workspacePath(), state));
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

  synchronized void admitChildren(
      List<DesktopChildReport> batch, DesktopDatabase.Work<Void> receipt) {
    assertActive(lease);
    List<DesktopChildReport> entries = new ArrayList<>(turn().children());
    entries.addAll(batch);
    Turn changed = withText().toBuilder().children(entries).build();
    persist(changed, receipt);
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

  void settleRead(String callId, ApprovalState state) {
    if (!state.uncertain() && state != ApprovalState.PENDING) {
      steps.computeIfPresent(callId, (id, step) -> step.finish(state == ApprovalState.APPLIED));
    }
  }

  /** 此时尚未派发任何操作。决定写入失败时原预览仍可重试，不把它记为执行失败。 */
  void recordDecision(Turn changed) {
    assertActive(lease);
    journal.save(changed);
  }

  /** 记忆与审批共用同一 SQLite 事务。执行结果未知时终止本轮，禁止模型自行重试。 */
  void recordEffect(Turn changed, DesktopDatabase.Work<Void> mutation) {
    if (detached || terminal) {
      throw new CancellationException();
    }
    if (mutation == null) {
      persist(changed);
    } else {
      journal.save(changed, mutation);
    }
    if (changed.effects().stream().anyMatch(effect -> effect.approval() == ApprovalState.UNKNOWN)) {
      blocker = DesktopFailure.UNCERTAIN;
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
