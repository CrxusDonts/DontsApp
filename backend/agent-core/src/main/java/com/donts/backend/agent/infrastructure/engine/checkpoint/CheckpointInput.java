package com.donts.backend.agent.infrastructure.engine.checkpoint;

import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import io.agentscope.core.message.ContentBlock;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.message.ToolCallState;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.state.AgentState;
import io.agentscope.core.state.AgentStateStore;
import io.agentscope.core.util.MessageUtils;
import java.util.List;
import java.util.Optional;
import java.util.function.Consumer;
import java.util.function.Function;

/** 只从当前运行的可信检查点恢复。宿主负责按原调用标识读取审批事实。 */
public final class CheckpointInput {
  private CheckpointInput() {}

  public static List<Msg> restore(
      RunLease lease,
      AgentStateStore state,
      List<Msg> fallback,
      Consumer<List<Msg>> onRestore,
      Function<List<ToolUseBlock>, List<ContentBlock>> resolve) {
    Optional<AgentState> saved =
        state.get(lease.ownerId(), lease.runId(), "agent_state", AgentState.class);
    if (saved.isEmpty()) {
      return fallback;
    }
    onRestore.accept(saved.get().getContext());
    List<ToolUseBlock> pending =
        MessageUtils.extractPendingToolCalls(saved.get().getContext(), "DontsApp");
    if (pending.isEmpty()) {
      return fallback;
    }
    if (pending.stream().allMatch(call -> call.getState() == ToolCallState.PENDING)) {
      return List.of();
    }
    Msg lastAssistant = MessageUtils.lastAssistantMessage(saved.get().getContext());
    Object externalReply =
        lastAssistant == null || lastAssistant.getMetadata() == null
            ? null
            : lastAssistant.getMetadata().get(Msg.METADATA_EXTERNAL_EXECUTION_REQUEST_REPLY_ID);
    boolean nativeExternal = externalReply instanceof String replyId && !replyId.isBlank();
    boolean submitted =
        pending.stream().allMatch(call -> call.getState() == ToolCallState.SUBMITTED);
    boolean externalAllowed =
        nativeExternal
            && pending.stream().allMatch(call -> call.getState() == ToolCallState.ALLOWED);
    if (!submitted && !externalAllowed) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }

    List<ContentBlock> blocks = resolve.apply(pending);
    if (blocks.size() != pending.size()) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    Msg receipts = Msg.builder().role(MsgRole.TOOL).name("DontsApp").content(blocks).build();
    return List.of(receipts);
  }
}
