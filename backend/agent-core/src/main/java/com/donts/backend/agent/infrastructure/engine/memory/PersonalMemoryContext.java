package com.donts.backend.agent.infrastructure.engine.memory;

import com.donts.backend.agent.application.memory.port.MemoryRecall;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.infrastructure.engine.prompt.AgentPrompt;
import com.donts.backend.agent.infrastructure.engine.prompt.PromptContextData;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import java.util.ArrayList;
import java.util.List;
import lombok.RequiredArgsConstructor;

/**
 * 每次模型请求重读已确认记忆，只为当前请求临时注入，不保存到 Agent 状态或检查点。
 */
@RequiredArgsConstructor
public class PersonalMemoryContext {
  /** 读取已确认的个人记忆。 */
  private final MemoryRecall memories;

  /** 从执行租约传入的可信账号标识。 */
  private final RunLease lease;

  public List<Msg> messages(List<Msg> messages) {
    if (memories == null) {
      return messages;
    }
    // 业务召回已按租约做归属、范围和条数限制。额外的文件分页会截断合法多行偏好。
    String memory = memories.recall(lease);
    if (memory == null || memory.isBlank()) {
      return messages;
    }
    ArrayList<Msg> ephemeral = new ArrayList<>(messages);
    Msg memoryMessage =
        Msg.builder()
            .role(MsgRole.USER)
            .textContent(PromptContextData.render(AgentPrompt.PERSONAL_MEMORY, memory))
            .build();
    int insertion = 0;
    for (int i = ephemeral.size() - 1; i >= 0; i--) {
      if (ephemeral.get(i).getRole() == MsgRole.USER) {
        insertion = i;
        break;
      }
      if (ephemeral.get(i).getRole() == MsgRole.SYSTEM) {
        insertion = i + 1;
      }
    }
    ephemeral.add(insertion, memoryMessage);
    return ephemeral;
  }
}
