package com.donts.backend.desktop;

import com.donts.backend.agent.application.execution.port.RunControl;
import com.donts.backend.agent.application.model.dto.ModelTokenUsage;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.TaskFence;
import com.donts.backend.agent.domain.approval.ApprovalState;
import com.donts.backend.agent.domain.task.model.HistoryWindow;
import com.donts.backend.desktop.Conversation.Turn;
import com.donts.backend.desktop.workspace.WorkspaceTools.CommandMode;
import java.time.Instant;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.CancellationException;
import java.util.function.Supplier;
import lombok.AccessLevel;
import lombok.Getter;
import lombok.experimental.Accessors;
import reactor.core.publisher.Mono;
import reactor.core.publisher.Sinks;

/** 单轮租约。控制面和模型回调共享同一把锁，终态落盘后迟到的信号没有写权限。 */
final class LocalRun implements RunControl, TaskFence {
  /** 本机每轮的墙钟预算，包含审批等待。 */
  private final Instant end;

  /** 仅持有本次任务上下文，不跨账号和进程使用。 */
  private final RunLease lease;

  /** 防止同任务被唤醒后，前一回合的异步回调污染新答。 */
  @Getter private final String operationId;

  /** 同一会话各轮只共享业务回执与有序输出，不共享模型凭据。 */
  private final DesktopJournal journal;

  /** 已退出的宿主不能生成新回执或提交工作区修改。 */
  @Getter(AccessLevel.PACKAGE)
  private volatile boolean detached;

  /** 此轮工具的单次审批账本，与消息、用量和分工共用同一把写锁。 */
  @Getter(AccessLevel.PACKAGE)
  @Accessors(fluent = true)
  private final DesktopApprovals approvals = new DesktopApprovals(this);

  /** 通知共享循环取消订阅。 */
  private final Sinks.Empty<Void> stopped = Sinks.empty();

  /** 仅供本轮使用的正文流与候选回答控制。 */
  @Getter(AccessLevel.PACKAGE)
  @Accessors(fluent = true)
  private final DesktopOutput output;

  /** 工具调用的有序执行记录。 */
  @Getter(AccessLevel.PACKAGE)
  @Accessors(fluent = true)
  private final DesktopExecution execution;

  /** 主答交付后，仍可在同一轮的账本上结算后台分工。 */
  @Getter(AccessLevel.PACKAGE)
  @Accessors(fluent = true)
  private final DesktopChildren children = new DesktopChildren(this);

  /** 不允许与后续任务共用的结束标记。 */
  private volatile boolean terminal;

  /** 由用户或进程退出触发。 */
  private volatile boolean cancelled;

  /** 存储出错或外部结果未知时停止后续动作。 */
  private volatile String blocker;

  /** 上次包含正文的持久化时间，供输出流限制写入频率。 */
  @Getter(AccessLevel.PACKAGE)
  private long savedAt;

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
    output = new DesktopOutput(this, admitted.answer());
    execution = new DesktopExecution(this, admitted.steps());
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
    Map<String, Object> result = saved.update(snapshot()).view();
    result.put("updatedAt", saved.updatedAt());
    approvals.visible().ifPresent(details -> result.put("approval", details));
    return result;
  }

  /** 同一次写入合并正文和工具轨迹。主答完成后，后台计量不得覆盖已结算的内容。 */
  Turn snapshot() {
    Turn current = turn();
    return current.active()
        ? current.toBuilder().answer(output.text()).steps(execution.steps()).build()
        : current;
  }

  /** 输出、计量和分工均在本轮锁内组织完整变更，SQLite 提交失败后停止后续工作。 */
  synchronized void persist(Turn turn, DesktopDatabase.Work<Void> mutation) {
    if (detached) {
      throw new CancellationException();
    }
    try {
      journal.save(turn, mutation);
    } catch (DesktopFailure error) {
      blocker = DesktopFailure.STORAGE;
      throw error;
    }
    savedAt = System.nanoTime();
  }

  void emit(String event, Map<String, ?> fields) {
    journal.emit(event, lease.taskId(), operationId, fields);
  }

  synchronized void meter(int requests, int settled, ModelTokenUsage usage, int toolCount) {
    if (!detached && blocker == null) {
      Turn metered =
          snapshot().toBuilder()
              .requests(requests)
              .settled(settled)
              .usage(usage)
              .toolCount(toolCount)
              .build();
      persist(metered, null);
    }
  }

  /** 此时尚未派发任何操作。决定写入失败时原预览仍可重试，不把它记为执行失败。 */
  synchronized void recordDecision(Turn changed) {
    assertActive(lease);
    journal.save(changed);
  }

  /** 记忆与审批共用同一 SQLite 事务。执行结果未知时终止本轮，禁止模型自行重试。 */
  synchronized void recordEffect(Turn changed, DesktopDatabase.Work<Void> mutation) {
    if (detached || terminal) {
      throw new CancellationException();
    }
    if (mutation == null) {
      persist(changed, null);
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
      output.replace(answer);
    }
    String outcome =
        code == null
            ? Conversation.COMPLETED
            : DesktopFailure.CANCELLED.equals(code)
                ? DesktopFailure.CANCELLED
                : Conversation.FAILED;
    Turn result = snapshot().finish(outcome, code);
    try {
      persist(result, null);
    } catch (DesktopFailure error) {
      // 回到最后一个已落盘的正文和审批账本。仍无法写入时，不能给客户端或 Durable 确认终态。
      result = turn().finish(Conversation.FAILED, DesktopFailure.STORAGE);
      persist(result, null);
    }
    terminal = true;
    afterSave.run();
    journal.done(result);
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
