package com.donts.backend.agent.infrastructure.engine.context;

import com.donts.backend.agent.application.execution.TraceText;
import com.donts.backend.agent.application.task.dto.BackgroundCompletion;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.message.UserMessage;
import io.agentscope.core.state.AgentState;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;

/** 沿用 AgentScope 的合成消息协议。只给主循环注入一次同批结果，不在会话里增加用户消息。 */
public final class BackgroundInput {
  /** 框架保存的合成输入标记，只由主任务的接续通知及其摘要写入。 */
  private static final String WAKE = "donts.completedBatch";

  private BackgroundInput() {}

  public static List<Msg> resume(BackgroundCompletion completed, Optional<AgentState> checkpoint) {
    AgentState state =
        checkpoint.orElseThrow(() -> new BusinessException(ErrorCode.OPERATION_CONFLICT));
    if (state.getContext().stream().anyMatch(m -> completed.wakeId().equals(received(m)))) {
      // 续跑中的审批、工具和中断恢复继续使用原生检查点内的这一条通知。
      return List.of();
    }
    String input =
        "后台分工完成通知（批次 " + completed.wakeId() + "）\n" + TraceText.json(completed.outcomes());
    Msg notification =
        UserMessage.builder()
            .id("completion:" + completed.wakeId())
            .textContent(input)
            .metadata(Map.of(Msg.METADATA_SYNTHETIC, true, WAKE, completed.wakeId()))
            .build();
    return List.of(notification);
  }

  /** 压缩保留最近批次的身份，模型据此对应本轮系统确认，检查点据此去重。 */
  static Msg summary(List<List<Msg>> prefix, String text) {
    String batch =
        prefix.reversed().stream()
            .flatMap(turn -> turn.reversed().stream())
            .map(BackgroundInput::received)
            .filter(Objects::nonNull)
            .findFirst()
            .orElse(null);
    return Msg.builder()
        .role(MsgRole.USER)
        .textContent(batch == null ? text : text + "\n（摘要包含已结束的后台批次 " + batch + "）")
        .metadata(batch == null ? Map.of() : Map.of(WAKE, batch))
        .build();
  }

  private static String received(Msg message) {
    return message.getRole() == MsgRole.USER
            && message.getMetadata() != null
            && message.getMetadata().get(WAKE) instanceof String id
        ? id
        : null;
  }
}
