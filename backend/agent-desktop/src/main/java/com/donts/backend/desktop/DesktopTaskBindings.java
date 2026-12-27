package com.donts.backend.desktop;

import com.donts.backend.agent.infrastructure.engine.durable.MainTurn;
import com.donts.backend.desktop.Conversation.Input;
import com.donts.backend.desktop.Conversation.Turn;
import com.donts.backend.desktop.DesktopEngine.Binding;
import com.donts.backend.desktop.DesktopEngine.Credentials;
import com.donts.backend.desktop.DesktopMainTurn.Command;
import com.donts.backend.desktop.workspace.WorkspaceTools.CommandMode;
import io.agentscope.durable.DurableException;
import java.util.Collections;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.concurrent.ConcurrentHashMap;
import java.util.function.Function;
import lombok.Getter;
import lombok.RequiredArgsConstructor;

/** 只在当前进程持有账号授予的模型和项目权限。会话锁内变更，后台任务只读。 */
@RequiredArgsConstructor
final class DesktopTaskBindings {
  /** 已受理的轮次和项目身份。 */
  private final DesktopJournal journal;

  /** 按本次授权组装模型和可用工具。 */
  private final DesktopEngine engine;

  /** 账号私有的记忆存储。 */
  private final DesktopMemory memory;

  /** 重新检查冻结的目录身份和命令执行方式。 */
  private final Function<Input, CommandMode> verifyGrant;

  /** 一项任务在当前进程只持有其最近一次操作的授权。 */
  private final Map<String, Binding> bindings = new ConcurrentHashMap<>();

  /** 主调度与只读子任务使用同一份授权。 */
  @Getter private final Map<String, Binding> active = Collections.unmodifiableMap(bindings);

  Optional<Turn> unbound() {
    return journal.current().turns().stream()
        .filter(Turn::live)
        .filter(t -> !bindings.containsKey(t.taskId()))
        .findFirst();
  }

  LocalRun current() {
    Turn turn = journal.current().last();
    Binding binding = bindings.get(turn.taskId());
    return turn.active()
            && binding != null
            && turn.operation().equals(binding.run().getOperationId())
        ? binding.run()
        : null;
  }

  /** 审批只能指向当前任务的当前操作，同一任务可因分工接续而再次挂起。 */
  LocalRun current(String taskId, String operationId) {
    LocalRun run = current();
    return run != null
            && taskId.equals(run.lease().taskId())
            && operationId.equals(run.getOperationId())
        ? run
        : null;
  }

  LocalRun control(Turn turn) {
    Binding binding = bindings.get(turn.taskId());
    return binding == null ? new LocalRun(journal, turn, CommandMode.NONE) : binding.run();
  }

  static Map<String, Object> target(Turn turn) {
    return Map.of(
        "resumable",
        true,
        "provider",
        turn.input().provider(),
        "model",
        turn.input().model(),
        "requiresMcp",
        turn.input().mcpFingerprint() != null);
  }

  Binding attach(LocalRun run, Credentials credentials) {
    Binding bound = engine.bind(run, journal.current(), credentials, memory);
    bindings.put(run.lease().taskId(), bound);
    return bound;
  }

  void restore(String provider, String model, Credentials credentials) {
    Conversation conversation = journal.current();
    String fingerprint = credentials.mcp() == null ? null : credentials.mcp().fingerprint();
    boolean sameModel = false;
    boolean matched = false;
    boolean pending = unbound().isPresent();
    for (Turn turn : conversation.turns()) {
      if (!turn.live()
          || (pending && bindings.containsKey(turn.taskId()))
          || !turn.input().provider().equals(provider)
          || !turn.input().model().equals(model)) {
        continue;
      }
      sameModel = true;
      if (!Objects.equals(turn.input().mcpFingerprint(), fingerprint)) {
        continue;
      }
      matched = true;
      CommandMode mode = verifyGrant.apply(turn.input());
      if (!bindings.containsKey(turn.taskId())) {
        attach(new LocalRun(journal, turn, mode), credentials);
      }
    }
    if (!matched) {
      throw new DesktopFailure(sameModel ? "mcp_changed" : DesktopFailure.AUTH);
    }
  }

  /** 会话锁内查找原操作授权，只有已确认的同一批分工才可创建下一轮。 */
  Binding prepare(Command cmd, MainTurn execution) {
    Binding binding = bindings.get(cmd.taskId());
    Turn turn = journal.current().turn(cmd.taskId());
    if (cmd.operationId().equals(turn.operation())) {
      if (!turn.active()) {
        return null;
      }
      if (binding == null) {
        throw new DurableException(
            DurableException.Code.UNAVAILABLE, "Missing desktop authorization");
      }
      return binding;
    }
    if (binding == null
        || !turn.operation().equals(cmd.wakeFrom())
        || !turn.ready()
        || !turn.wakeOperation().equals(cmd.operationId())) {
      return null;
    }
    // 已变更的工作区不能继承旧授权，停止意图和失租优先于续跑。
    if (execution.settling()
        || execution.verifyControl().cancellationRequested()
        || !binding.run().keepWorking()) {
      dismiss(turn);
      return null;
    }
    try {
      return wake(turn, binding);
    } catch (DesktopFailure error) {
      Turn latest = journal.current().turn(cmd.taskId());
      if (latest.active()) {
        new LocalRun(journal, latest, CommandMode.NONE).finish(null, error.getMessage(), () -> {});
      } else {
        dismiss(latest);
      }
      return null;
    }
  }

  void dismiss(Turn turn) {
    journal.dismiss(turn);
    release(turn.taskId());
  }

  private Binding wake(Turn previous, Binding source) {
    CommandMode mode = verifyGrant.apply(previous.input());
    source.run().detach();
    LocalRun run = new LocalRun(journal, journal.wake(previous), mode);
    return attach(run, source.credentials());
  }

  void verify(LocalRun run) {
    if (run.getCommandMode() != verifyGrant.apply(run.turn().input())) {
      throw new DesktopFailure(DesktopFailure.UNAVAILABLE);
    }
  }

  void release(String taskId) {
    Binding removed = bindings.remove(taskId);
    if (removed != null) {
      removed.run().detach();
    }
  }

  void close() {
    bindings.values().forEach(task -> task.run().detach());
    bindings.clear();
  }
}
