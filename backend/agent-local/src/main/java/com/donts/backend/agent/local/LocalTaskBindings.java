package com.donts.backend.agent.local;

import com.donts.backend.agent.infrastructure.engine.durable.MainTurn;
import com.donts.backend.agent.local.Conversation.Input;
import com.donts.backend.agent.local.Conversation.Turn;
import com.donts.backend.agent.local.LocalEngine.Binding;
import com.donts.backend.agent.local.LocalEngine.Credentials;
import com.donts.backend.agent.local.LocalMainTurn.Command;
import com.donts.backend.agent.local.workspace.WorkspaceTools.CommandMode;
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
final class LocalTaskBindings {
  /** 已受理的轮次和项目身份。 */
  private final LocalJournal journal;

  /** 按本次授权组装模型和可用工具。 */
  private final LocalEngine engine;

  /** 账号私有的记忆存储。 */
  private final LocalMemory memory;

  /** 重新检查冻结的目录身份和命令执行方式。 */
  private final Function<Input, CommandMode> verifyGrant;

  /** 一项任务在当前进程只持有其最近一次操作的授权。 */
  private final Map<String, Binding> bindings = new ConcurrentHashMap<>();

  /** 主调度与只读子任务使用同一份授权。 */
  @Getter private final Map<String, Binding> active = Collections.unmodifiableMap(bindings);

  Optional<Turn> unbound() {
    return journal.current().turns().stream()
        .filter(Turn::live)
        .filter(t -> matching(t) == null)
        .findFirst();
  }

  /** 同一任务可以再次唤醒，只有本次操作的绑定仍能执行。 */
  private Binding matching(Turn turn) {
    Binding binding = bindings.get(turn.taskId());
    return binding != null && turn.operation().equals(binding.run().getOperationId())
        ? binding
        : null;
  }

  LocalRun current() {
    Turn turn = journal.current().last();
    Binding binding = matching(turn);
    return turn.active() && binding != null ? binding.run() : null;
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
    Binding binding = matching(turn);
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
          || (pending && matching(turn) != null)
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
      if (matching(turn) == null) {
        attach(new LocalRun(journal, turn, mode), credentials);
      }
    }
    if (!matched) {
      throw new LocalFailure(sameModel ? "mcp_changed" : LocalFailure.AUTH);
    }
  }

  /** 会话锁内查找原操作授权，只有已确认的同一批分工才可创建下一轮。 */
  Binding prepare(Command cmd, MainTurn execution) {
    Turn turn = journal.current().turn(cmd.taskId());
    Binding binding = matching(turn);
    if (cmd.operationId().equals(turn.operation())) {
      if (!turn.active()) {
        return null;
      }
      if (binding == null) {
        throw new DurableException(
            DurableException.Code.UNAVAILABLE, "Missing local authorization");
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
    CommandMode mode;
    try {
      mode = verifyGrant.apply(turn.input());
    } catch (LocalFailure revoked) {
      dismiss(turn);
      return null;
    }

    // 写入失败由 Durable 重领。事务提交前保留原授权和待汇报结果。
    Turn accepted = journal.wake(turn);
    release(turn.taskId());
    LocalRun run = new LocalRun(journal, accepted, mode);
    try {
      return attach(run, binding.credentials());
    } catch (RuntimeException failure) {
      // 已受理的接续与用户消息一样，模型装配失败只能结算这一轮。
      run.finish(null, LocalFailure.modelError(failure), () -> {});
      return null;
    }
  }

  void dismiss(Turn turn) {
    journal.dismiss(turn);
    release(turn.taskId());
  }

  void verify(LocalRun run) {
    if (run.getCommandMode() != verifyGrant.apply(run.turn().input())) {
      throw new LocalFailure(LocalFailure.UNAVAILABLE);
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
