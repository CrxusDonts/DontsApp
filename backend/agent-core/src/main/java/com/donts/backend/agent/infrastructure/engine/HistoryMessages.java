package com.donts.backend.agent.infrastructure.engine;

import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.model.ConversationExchange;
import com.donts.backend.agent.domain.task.model.HistoryWindow;
import com.donts.backend.agent.infrastructure.engine.checkpoint.FencedAgentStateStore;
import com.donts.backend.agent.infrastructure.engine.prompt.AgentPrompt;
import com.donts.backend.agent.infrastructure.engine.prompt.PromptContextData;
import com.donts.backend.common.json.JsonUtils;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.state.AgentStateStore;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.apache.commons.lang3.StringUtils;

/** 两端把有限历史、压缩摘要、角色和未完成状态投影为相同的模型输入。 */
public final class HistoryMessages {
  private HistoryMessages() {}

  /** 框架已有上下文时不重复追加历史。工具回执与后台唤醒由主循环在这份输入的基础上恢复。 */
  static List<Msg> initial(RunInput input, AgentStateStore checkpoint, RunBindings bindings) {
    RunLease lease = input.lease();
    boolean first = !checkpoint.exists(lease.ownerId(), FencedAgentStateStore.checkpointId(lease));
    List<Msg> messages = new ArrayList<>();
    if (first && input.history() != null) {
      AgentPrompt recap =
          bindings.host() == RunBindings.Host.LOCAL
              ? AgentPrompt.DESKTOP_HISTORY_RECAP
              : AgentPrompt.HISTORY_RECAP;
      append(messages, input.history(), recap);
    }
    bindings.appendContext(input, messages, first);
    Msg goal = Msg.builder().role(MsgRole.USER).textContent(input.goal()).build();
    messages.add(goal);
    return messages;
  }

  public static void append(List<Msg> input, HistoryWindow history) {
    append(input, history, AgentPrompt.HISTORY_RECAP);
  }

  /** 两端共用有界历史与状态，查阅更早原文的提示由宿主决定。 */
  public static void append(List<Msg> input, HistoryWindow history, AgentPrompt recapPrompt) {
    if (history.compactionSummary() != null) {
      Msg compaction =
          Msg.builder()
              .role(MsgRole.USER)
              .textContent(
                  PromptContextData.render(
                      AgentPrompt.HISTORY_COMPACTION, history.compactionSummary()))
              .build();
      input.add(compaction);
    }
    if (!history.recap().isEmpty()) {
      Msg recap =
          Msg.builder()
              .role(MsgRole.USER)
              .textContent(PromptContextData.render(recapPrompt, history.recap()))
              .build();
      input.add(recap);
    }
    for (ConversationExchange exchange : history.exchanges()) {
      if (exchange.question() != null) {
        Msg question = Msg.builder().role(MsgRole.USER).textContent(exchange.question()).build();
        input.add(question);
      }
      if (StringUtils.isNotBlank(exchange.answer())) {
        Msg answer = Msg.builder().role(MsgRole.ASSISTANT).textContent(exchange.answer()).build();
        input.add(answer);
      }
      if (exchange.status() != null && !"completed".equals(exchange.status())) {
        Map<String, Object> state = new LinkedHashMap<>();
        state.put("status", exchange.status());
        if (exchange.reason() != null) {
          state.put("reason", exchange.reason());
        }
        Msg outcome =
            Msg.builder()
                .role(MsgRole.USER)
                .textContent("以上历史任务的已记录状态（数据）：" + JsonUtils.toJson(state))
                .build();
        input.add(outcome);
      }
    }
    if (history.omitted() > 0) {
      Msg omitted =
          Msg.builder()
              .role(MsgRole.USER)
              .textContent("历史窗口省略 " + history.omitted() + " 轮对话（数量或字符上限）。")
              .build();
      input.add(omitted);
    }
  }
}
