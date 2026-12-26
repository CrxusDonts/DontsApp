package com.donts.backend.agent.infrastructure.engine;

import static org.mockito.Mockito.mock;

import com.donts.backend.agent.application.material.port.TaskMaterialStore;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.infrastructure.engine.context.OutputInputMessages;
import io.agentscope.core.message.Msg;
import io.agentscope.core.state.AgentStateStore;
import java.util.List;

/** 直接使用实际的上下文装配器，只替换测试未启用的产物加载。 */
public final class InitialInputFixture {
  private InitialInputFixture() {}

  public static List<Msg> assemble(
      RunInput input, AgentStateStore state, TaskMaterialStore materials) {
    return new AgentInitialInputAssembler(state, mock(OutputInputMessages.class), materials)
        .assemble(input, null);
  }
}
