package com.donts.backend.agent.infrastructure.engine.context;

import static org.assertj.core.api.Assertions.assertThat;

import com.donts.backend.agent.application.task.dto.BackgroundCompletion;
import com.donts.backend.agent.application.task.dto.BackgroundCompletion.Outcome;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.message.TextBlock;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.middleware.ReasoningInput;
import io.agentscope.core.state.AgentState;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import org.junit.jupiter.api.Test;

class BackgroundContinuationTest {
  @Test
  void repeatedCompactionAndRestartAcceptEachBatchOnceAndKeepTheLatestToolReceipt() {
    var first = batch("A", "第一批结论");
    var next = batch("B", "第二批结论");
    var state = AgentState.builder().sessionId("run").userId("owner").build();
    state.contextMutable().addAll(BackgroundInput.resume(first, Optional.of(state)));
    state = compactAndReopen(state, "read-1");
    state = compactAndReopen(state, "read-2");
    assertThat(state.getContext().getFirst().getTextContent()).containsOnlyOnce(first.wakeId());
    assertThat(BackgroundInput.resume(first, Optional.of(state))).isEmpty();
    var notification = BackgroundInput.resume(next, Optional.of(state));
    assertThat(notification)
        .singleElement()
        .satisfies(
            message ->
                assertThat(message.getTextContent()).contains("第二批结论").doesNotContain("第一批结论"));
    state.contextMutable().addAll(notification);
    state = compactAndReopen(state, "read-3");
    assertThat(state.getContext().getFirst().getTextContent())
        .containsOnlyOnce(next.wakeId())
        .doesNotContain(first.wakeId());
    assertThat(BackgroundInput.resume(next, Optional.of(state))).isEmpty();
  }

  private static BackgroundCompletion batch(String id, String evidence) {
    var outcomes = List.of(new Outcome(id, "核对", "succeeded", evidence, false));
    return new BackgroundCompletion(BackgroundCompletion.requestId(outcomes), outcomes);
  }

  private static AgentState compactAndReopen(AgentState state, String id) {
    state
        .contextMutable()
        .add(
            Msg.builder()
                .role(MsgRole.ASSISTANT)
                .content(ToolUseBlock.builder().id(id).name("read_file").input(Map.of()).build())
                .build());
    state
        .contextMutable()
        .add(
            Msg.builder()
                .role(MsgRole.TOOL)
                .content(
                    ToolResultBlock.builder()
                        .id(id)
                        .name("read_file")
                        .output(TextBlock.builder().text("核对完成").build())
                        .build())
                .build());
    var input = new ReasoningInput(state.getContext(), List.of(), null);
    var split = ContextCompactionPlanner.splitMessages(state.getContext());
    var units = ContextCompactionPlanner.partitionAtomicTurns(split.turns());
    ContextCompactionPlanner.applyCompactedSummary(
        state, input, split, units, units.size() - 1, 0, "继续核对");
    AgentState reopened = AgentState.fromJsonString(state.toJson());
    assertThat(reopened.getContext())
        .extracting(Msg::getRole)
        .containsExactly(MsgRole.USER, MsgRole.ASSISTANT, MsgRole.TOOL);
    assertThat(reopened.getContext().getLast().getContentBlocks(ToolResultBlock.class))
        .extracting(ToolResultBlock::getId)
        .containsExactly(id);
    return reopened;
  }
}
