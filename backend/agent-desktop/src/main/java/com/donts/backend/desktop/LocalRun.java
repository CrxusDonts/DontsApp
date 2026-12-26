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
import com.donts.backend.agent.domain.task.model.AgentToolNames;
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
  /** 本机每轮的墙钟预算，包含审批等待。 */
  private final Instant end = Instant.now().plus(Duration.ofMinutes(15));

  /** 仅持有本次任务上下文，不跨账号和进程使用。 */
  private final RunLease lease;

  /** 原子会话存储。 */
  private final DesktopStore files;

  /** 进程事件输出。 */
  private final Consumer<Map<String, Object>> output;

  /** 通知共享循环取消订阅。 */
  private final Sinks.Empty<Void> stopped = Sinks.empty();

  /** 正文按流追加，边界和审批前持久化。 */
  private final StringBuilder text = new StringBuilder();

  /** 一条工具轨迹从运行中更新到终态，不保存工具参数和正文。 */
  private final Map<String, Step> steps = new LinkedHashMap<>();

  /** 同一子任务的运行、工具和结算事件替换同一份快照，不重复累加父账单。 */
  private final Map<String, DesktopChildReport> children = new LinkedHashMap<>();

  /** 单停信号在父锁之外派发，避免与子任务向父会话写回进度形成锁反转。 */
  @Setter private volatile Consumer<String> childStopper;

  /** 最近一次提交的同一会话。 */
  private Conversation saved;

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
    this(conversation, files, output, CommandMode.NONE);
  }

  LocalRun(
      Conversation conversation,
      DesktopStore files,
      Consumer<Map<String, Object>> output,
      CommandMode commandMode) {
    this.commandMode = commandMode;
    this.saved = conversation;
    this.files = files;
    this.output = output;
    String id = conversation.last().taskId();
    lease =
        RunLease.builder()
            .ownerId("desktop")
            .conversationId(conversation.id())
            .taskId(id)
            .runId(UUID.randomUUID().toString())
            .fencing(conversation.turns().size())
            .goalRevision(1)
            .build();
  }

  RunLease lease() {
    return lease;
  }

  @Override
  public boolean keepRunning() {
    return !terminal && !cancelled && blocker == null && Instant.now().isBefore(end);
  }

  @Override
  public Instant deadline() {
    return end;
  }

  @Override
  public Mono<Void> cancelSignal() {
    return stopped.asMono();
  }

  void cancel() {
    synchronized (this) {
      if (terminal || cancelled) {
        return;
      }
      cancelled = true;
      notifyAll();
    }
    stopped.tryEmitEmpty();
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
    Map<String, Object> result = saved.update(withText()).view();
    result.put("updatedAt", saved.updatedAt());
    if (pending != null && decision == null && keepRunning()) {
      result.put("approval", pending);
    }
    return result;
  }

  private Turn withText() {
    return saved.last().toBuilder()
        .answer(text.toString())
        .steps(List.copyOf(steps.values()))
        .children(List.copyOf(children.values()))
        .build();
  }

  private void persist(Turn turn) {
    Conversation changed = saved.update(turn);
    try {
      files.save(changed);
    } catch (DesktopFailure error) {
      blocker = DesktopFailure.STORAGE;
      throw error;
    }
    saved = changed;
    flushedAt = System.nanoTime();
  }

  private void emit(String event, Map<String, ?> fields) {
    Map<String, Object> payload = new HashMap<>(fields);
    payload.put("event", event);
    payload.put("conversationId", lease.conversationId());
    payload.put("taskId", lease.taskId());
    payload.put("operationId", saved.last().input().operationId());
    output.accept(payload);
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
    emit("delta", Map.of("text", delta));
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
    if (keepRunning() && !saved.last().answer().contentEquals(text)) {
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
      emit("reset", Map.of("text", value));
    }
  }

  synchronized void child(DesktopChildReport report) {
    if (!keepRunning() || !report.advances(children.get(report.childId()))) {
      return;
    }
    children.put(report.childId(), report);
    persist(withText());
    emit("child", Map.of("child", report));
  }

  void stopChild(String taskId, String childId) {
    Consumer<String> stop = childStopper;
    if (stop == null || !keepRunning() || !lease.taskId().equals(taskId)) {
      throw new DesktopFailure("child_expired");
    }
    stop.accept(childId);
  }

  synchronized void meter(int requests, int settled, ModelTokenUsage usage) {
    if (keepRunning()) {
      Turn metered =
          withText().toBuilder().requests(requests).settled(settled).usage(usage).build();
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
    List<Effect> effects = new ArrayList<>(saved.last().effects());
    Effect awaiting =
        Effect.builder()
            .id(id)
            .tool(request.tool())
            .path(request.path())
            .digest(request.digest())
            .gitRead(request.gitRead() ? Boolean.TRUE : null)
            .state(Conversation.AWAITING)
            .build();
    effects.add(awaiting);
    Turn proposed = withText().toBuilder().status(Conversation.AWAITING).effects(effects).build();
    persist(proposed);
    Map<String, Object> details = new LinkedHashMap<>();
    details.put(APPROVAL_ID, id);
    details.put("tool", request.tool());
    details.put("path", request.path());
    details.put("preview", request.preview());
    if (AgentToolNames.EXECUTE.equals(request.tool())) {
      details.put(Conversation.COMMAND_MODE, saved.last().input().commandMode());
      if (request.gitRead()) {
        details.put("gitRead", true);
      }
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
    if (pending == null
        || !id.equals(pending.get(APPROVAL_ID))
        || decision != null
        || !keepRunning()) {
      throw new DesktopFailure(DesktopFailure.EXPIRED);
    }
    changeEffect(id, approved ? Conversation.RUNNING : "denied", null, null);
    decision = approved;
    notifyAll();
  }

  private void changeEffect(String id, String state, String result, CommandReceipt command) {
    List<Effect> effects =
        saved.last().effects().stream()
            .map(
                e ->
                    e.id().equals(id)
                        ? e.toBuilder().state(state).status(result).command(command).build()
                        : e)
            .toList();
    String status =
        effects.stream().anyMatch(e -> Conversation.AWAITING.equals(e.state()))
            ? Conversation.AWAITING
            : Conversation.RUNNING;
    Turn changed = withText().toBuilder().status(status).effects(effects).build();
    persist(changed);
  }

  private void effectResult(
      WorkspaceRequest request, String state, String result, CommandReceipt command) {
    if (!terminal) {
      Effect executed =
          saved.last().effects().stream()
              .filter(
                  e ->
                      request.digest().equals(e.digest()) && Conversation.RUNNING.equals(e.state()))
              .findFirst()
              .orElseThrow();
      changeEffect(executed.id(), state, result, command);
    }
  }

  @Override
  public synchronized void completed(WorkspaceRequest request, boolean success) {
    completed(request, success, null);
  }

  @Override
  public synchronized void completed(
      WorkspaceRequest request, boolean success, CommandReceipt command) {
    effectResult(request, "resolved", success ? "success" : Conversation.FAILED, command);
  }

  @Override
  public synchronized void unknown(WorkspaceRequest request) {
    unknown(request, null);
  }

  @Override
  public synchronized void unknown(WorkspaceRequest request, CommandReceipt command) {
    blocker = DesktopFailure.UNCERTAIN;
    notifyAll();
    effectResult(request, Conversation.UNKNOWN, null, command);
  }

  synchronized void finish(String answer, String failure, Runnable release) {
    if (terminal) {
      return;
    }
    String code = terminalCode(failure);
    terminal = true;
    notifyAll();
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
      result = withText().finish(Conversation.FAILED, DesktopFailure.STORAGE);
      saved = saved.update(result);
    }
    release.run();
    Map<String, Object> done = new HashMap<>();
    result.details(done);
    done.put("status", result.status());
    if (result.code() != null) {
      done.putAll(DesktopFailure.error(result.code()));
    }
    emit("done", done);
  }

  private String terminalCode(String failure) {
    if (blocker != null) {
      return blocker;
    }
    if (cancelled) {
      return DesktopFailure.CANCELLED;
    }
    return Instant.now().isBefore(end) ? failure : DesktopFailure.TIMEOUT;
  }
}
