package com.donts.backend.agent.infrastructure.engine;

import static org.assertj.core.api.Assertions.assertThat;

import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.model.ConversationDigest;
import com.donts.backend.agent.domain.task.model.ConversationExchange;
import com.donts.backend.agent.domain.task.model.HistoryWindow;
import com.donts.backend.agent.domain.task.model.TaskRef;
import com.donts.backend.agent.infrastructure.engine.checkpoint.FencedAgentStateStore;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.state.AgentState;
import io.agentscope.core.state.InMemoryAgentStateStore;
import java.util.List;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.EnumSource;

class HistoryMessagesTest {
  @ParameterizedTest
  @EnumSource(RunBindings.Host.class)
  void ordersHistoryBeforeHostContextAndGoalOnlyOncePerRevision(RunBindings.Host host) {
    var lease =
        RunLease.builder().ownerId("owner").taskId("task").runId("run").goalRevision(3).build();
    var history =
        new HistoryWindow(
            List.of(new ConversationExchange("old", "上次问题", "已停止解释", "blocked", "实际原因")),
            3,
            List.of(
                new ConversationDigest(
                    new TaskRef("earlier", 2), "周报归档", "completed", null, List.of("旧图表"))),
            "更早轮次的压缩摘要");
    var input = RunInput.builder().lease(lease).history(history).goal("精简刚才那篇").build();
    var checkpoint = new InMemoryAgentStateStore();
    RunBindings bindings =
        new RunBindings() {
          @Override
          public Host host() {
            return host;
          }

          @Override
          public void appendContext(RunInput run, List<Msg> messages, boolean first) {
            if (first) {
              messages.add(Msg.builder().role(MsgRole.USER).textContent("宿主工作集").build());
            }
          }
        };

    List<Msg> first = HistoryMessages.initial(input, checkpoint, bindings);
    assertThat(first)
        .extracting(Msg::getRole)
        .containsExactly(
            MsgRole.USER,
            MsgRole.USER,
            MsgRole.USER,
            MsgRole.ASSISTANT,
            MsgRole.USER,
            MsgRole.USER,
            MsgRole.USER,
            MsgRole.USER);
    assertThat(first.getFirst().getTextContent()).contains("history_compaction", "更早轮次的压缩摘要");
    String recap = first.get(1).getTextContent();
    assertThat(recap).contains("history_recap", "earlier", "周报归档", "旧图表");
    if (host == RunBindings.Host.CLOUD) {
      assertThat(recap).contains("read_ref");
    } else {
      assertThat(recap).doesNotContain("read_ref");
    }
    assertThat(first.get(2).getTextContent()).isEqualTo("上次问题");
    assertThat(first.get(3).getTextContent()).isEqualTo("已停止解释");
    assertThat(first.get(4).getTextContent()).contains("blocked", "实际原因");
    assertThat(first.get(5).getTextContent()).contains("省略", "3");
    assertThat(first.get(6).getTextContent()).isEqualTo("宿主工作集");
    assertThat(first.getLast().getTextContent()).isEqualTo(input.goal());

    checkpoint.save(
        lease.ownerId(),
        FencedAgentStateStore.checkpointId(lease),
        "agent_state",
        AgentState.builder().context(first).build());
    var resumed = input.toBuilder().lease(lease.toBuilder().runId("restart").build()).build();
    assertThat(HistoryMessages.initial(resumed, checkpoint, bindings))
        .extracting(Msg::getTextContent)
        .containsExactly(input.goal());

    var changed =
        input.toBuilder().lease(lease.toBuilder().goalRevision(4).build()).goal("整理全部时间线").build();
    assertThat(HistoryMessages.initial(changed, checkpoint, bindings))
        .extracting(Msg::getTextContent)
        .endsWith("宿主工作集", changed.goal());
  }
}
