package com.donts.backend.agent.infrastructure.engine.cloud;

import static org.mockito.Mockito.mock;

import com.donts.backend.agent.application.execution.port.ExecutionHistoryStore;
import com.donts.backend.agent.application.material.port.TaskMaterialStore;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.infrastructure.engine.approval.ApprovalResumption;
import com.donts.backend.agent.infrastructure.engine.checkpoint.CheckpointInput;
import com.donts.backend.agent.infrastructure.engine.context.cloud.OutputInputMessages;
import io.agentscope.core.message.Msg;
import io.agentscope.core.state.AgentState;
import io.agentscope.core.state.AgentStateStore;
import java.util.ArrayList;
import java.util.List;

/** 通过云端材料装配器和审批账本验证宿主输入。 */
public final class InitialInputFixture {
  private InitialInputFixture() {}

  public static List<Msg> resume(
      ApprovalResumption approvals, RunLease lease, AgentStateStore state, List<Msg> fallback) {
    return CheckpointInput.restore(
        state.get(lease.ownerId(), lease.runId(), "agent_state", AgentState.class),
        fallback,
        ignored -> {},
        pending -> approvals.resolve(lease, pending));
  }

  public static List<Msg> assemble(RunInput input, boolean first, TaskMaterialStore materials) {
    var assembler =
        new AgentInitialInputAssembler(
            mock(OutputInputMessages.class), materials, mock(ExecutionHistoryStore.class));
    List<Msg> messages = new ArrayList<>();
    assembler.append(input, messages, first, null);
    return messages;
  }
}
