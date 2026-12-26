package com.donts.backend.agent.infrastructure.engine.checkpoint;

import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.ToolCallState;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.observation.ActionObservation;
import io.agentscope.core.state.AgentState;
import io.agentscope.core.state.InMemoryAgentStateStore;
import io.agentscope.core.state.State;
import io.agentscope.durable.DurableJson;
import io.agentscope.durable.DurableTypes.Commit;
import io.agentscope.durable.DurableTypes.Frame;
import io.agentscope.durable.DurableTypes.TurnStatus;
import io.agentscope.durable.HarnessContext;
import io.agentscope.harness.agent.observation.StoredActionObservation;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.function.Supplier;

/** 以当前 Durable 执行权保存 Harness 的原生状态。跨响应式线程只传递本次运行的存储实例。 */
public final class DurableCheckpoint extends InMemoryAgentStateStore {
  /** AgentScope 的原生检查点键。 */
  private static final String STATE = "agent_state";

  /** 重启时可重新读取、不会重复提交业务副作用的工具。未分类工具按写操作保护。 */
  private static final Set<String> READS =
      Set.of(
          AgentToolNames.READ_DOC,
          AgentToolNames.READ_REF,
          AgentToolNames.READ_FILE,
          AgentToolNames.LIST_FILES,
          AgentToolNames.SEARCH_FILES,
          AgentToolNames.SEARCH,
          AgentToolNames.TOOL_SEARCH,
          AgentToolNames.WEB_FETCH,
          AgentToolNames.WEB_SEARCH,
          AgentToolNames.LOAD_SKILL,
          AgentToolNames.SHOW_INTERACTIVE,
          AgentToolNames.DELEGATE_TASKS);

  /** 当前已持有的单次执行权。 */
  private final HarnessContext context;

  /** 当前任务及目标修订的隔离键。 */
  private final String scope;

  /** 已开始但尚未在原生检查点确认结果的写操作调用标识。 */
  private final Set<String> pending = new HashSet<>();

  /** 最近一次可恢复的原生状态。 */
  private String nativeState;

  /**
   * 单线程原生检查点。工具结果只由原生状态或受控回执读取，避免复制命令内容。
   *
   * @param scope 任务及目标修订
   * @param state AgentScope 的原生状态 JSON
   * @param pending 未确认的副作用调用
   */
  private record Snapshot(String scope, String state, Set<String> pending) {}

  public DurableCheckpoint(HarnessContext context, RunLease lease, Supplier<String> legacyState) {
    this.context = context;
    this.scope = FencedAgentStateStore.checkpointId(lease);
    Snapshot previous = read(context.initialFrame());
    if (previous != null && scope.equals(previous.scope())) {
      nativeState = previous.state();
      pending.addAll(previous.pending());
    } else {
      // 旧版本任务首次接管时只读一次旧存储，此后的恢复与保存仅由 Durable 负责。
      nativeState = legacyState.get();
    }
    if (nativeState != null) {
      super.save(lease.ownerId(), scope, STATE, AgentState.fromJsonString(nativeState));
    }
  }

  private static Snapshot read(Frame frame) {
    return frame.checkpoint().isNull()
        ? null
        : DurableJson.convert(frame.checkpoint(), Snapshot.class);
  }

  public static boolean hasUnconfirmedAction(Frame frame, RunLease lease) {
    Snapshot snapshot = read(frame);
    if (snapshot == null || snapshot.pending().isEmpty()) {
      return false;
    }
    return snapshot.scope().equals(FencedAgentStateStore.checkpointId(lease));
  }

  @Override
  public synchronized void save(String user, String session, String key, State value) {
    persist(value);
    super.save(user, session, key, value);
  }

  @Override
  public synchronized long saveIfVersion(
      String user, String session, String key, State value, long version) {
    if (version != UNVERSIONED
        && super.getVersioned(user, session, key, State.class).version() != version) {
      return UNVERSIONED;
    }
    persist(value);
    return super.saveIfVersion(user, session, key, value, version);
  }

  private void persist(State value) {
    if (value instanceof AgentState state) {
      nativeState = state.toJson();
      acknowledge(state);
    } else if (value instanceof StoredActionObservation record) {
      ActionObservation action = record.observation();
      if (action.status() != ActionObservation.Status.STARTED
          || READS.contains(action.toolName())) {
        return;
      }
      pending.add(action.toolCallId() == null ? action.actionId() : action.toolCallId());
    } else {
      return;
    }
    Snapshot snapshot = new Snapshot(scope, nativeState, Set.copyOf(pending));
    long revision = context.commitRevision();
    context.commit(
        new Commit(
            "state:" + context.plannedRunId() + ":" + revision,
            revision,
            DurableJson.value(snapshot),
            List.of(),
            List.of(),
            List.of(),
            List.of(),
            TurnStatus.RUNNING,
            null,
            null,
            null));
  }

  private void acknowledge(AgentState state) {
    if (pending.isEmpty()) {
      return;
    }
    state
        .getContext()
        .forEach(
            message -> {
              for (ToolResultBlock result : message.getContentBlocks(ToolResultBlock.class)) {
                if (!result.hasUnknownOutcome()) {
                  pending.remove(result.getId());
                }
              }
              Object external =
                  message.getMetadata() == null
                      ? null
                      : message.getMetadata().get(Msg.METADATA_EXTERNAL_EXECUTION_REQUEST_REPLY_ID);
              boolean hostReceipt = external instanceof String replyId && !replyId.isBlank();
              for (ToolUseBlock tool : message.getContentBlocks(ToolUseBlock.class)) {
                if (tool.getState() == ToolCallState.SUBMITTED
                    || (hostReceipt && tool.getState() == ToolCallState.ALLOWED)) {
                  // 两种挂起态均由 CheckpointInput 核对同一调用的受控回执，禁止再次执行。
                  pending.remove(tool.getId());
                }
              }
            });
  }
}
