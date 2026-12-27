package com.donts.backend.agent.infrastructure.engine;

import static org.mockito.Mockito.mock;

import com.donts.backend.agent.application.execution.port.ExecutionHistoryStore;
import com.donts.backend.agent.application.material.port.TaskMaterialStore;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.infrastructure.engine.approval.ApprovalResumption;
import com.donts.backend.agent.infrastructure.engine.checkpoint.CheckpointInput;
import com.donts.backend.agent.infrastructure.engine.cloud.AgentInitialInputAssembler;
import com.donts.backend.agent.infrastructure.engine.context.cloud.OutputInputMessages;
import io.agentscope.core.message.Msg;
import io.agentscope.core.state.AgentState;
import io.agentscope.core.state.AgentStateStore;
import java.util.List;

/** 直接使用实际的上下文装配器，只替换测试未启用的产物加载。 */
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

  public static List<Msg> assemble(
      RunInput input, AgentStateStore state, TaskMaterialStore materials) {
    var assembler =
        new AgentInitialInputAssembler(
            mock(OutputInputMessages.class), materials, mock(ExecutionHistoryStore.class));
    return assemble(input, state, assembler);
  }

  static List<Msg> assemble(
      RunInput input, AgentStateStore state, AgentInitialInputAssembler assembler) {
    RunBindings bindings =
        new RunBindings() {
          @Override
          public Host host() {
            return Host.CLOUD;
          }

          @Override
          public void appendContext(RunInput run, List<Msg> messages, boolean first) {
            assembler.append(run, messages, first, null);
          }
        };
    return HistoryMessages.initial(input, state, bindings);
  }
}
