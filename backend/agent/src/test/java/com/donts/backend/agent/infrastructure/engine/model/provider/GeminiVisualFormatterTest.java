package com.donts.backend.agent.infrastructure.engine.model.provider;

import static org.assertj.core.api.Assertions.assertThat;

import com.donts.backend.agent.infrastructure.engine.prompt.AgentPrompt;
import com.google.genai.types.GenerateContentConfig;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.model.GenerateOptions;
import java.util.List;
import org.junit.jupiter.api.Test;

class GeminiVisualFormatterTest {
  @Test
  void aToolReceiptRemainsLastDuringBackgroundContinuation() {
    var formatter = new GeminiVisualFormatter(null);
    var task = Msg.builder().role(MsgRole.USER).textContent("仅回答命令输出").build();
    var call =
        ToolUseBlock.builder()
            .id("read-1")
            .name("read_file")
            .input(java.util.Map.of("path", "note.md"))
            .build();
    var requested = Msg.builder().role(MsgRole.ASSISTANT).content(List.of(call)).build();
    var receipt = ToolResultBlock.text("PINE").withIdAndName("read-1", "read_file");
    var result = Msg.builder().role(MsgRole.TOOL).content(List.of(receipt)).build();
    var core = Msg.builder().role(MsgRole.SYSTEM).textContent("按真实回执回答").build();
    String instruction =
        "使用简体中文\n\n"
            + AgentPrompt.BACKGROUND_CONTINUATION.render(java.util.Map.of("batch", "batch-17"));
    var language = Msg.builder().role(MsgRole.SYSTEM).textContent(instruction).build();
    var original = List.of(core, task, requested, result, language);
    var request =
        GeminiVisualFormatter.prepare(original, GenerateOptions.builder().maxTokens(1024).build());
    var config = GenerateContentConfig.builder();
    formatter.applyOptions(config, request.options(), null);
    var wire = config.build();
    assertThat(wire.systemInstruction().orElseThrow().parts().orElseThrow().getFirst().text())
        .contains("按真实回执回答\n\n" + instruction);
    assertThat(wire.maxOutputTokens()).contains(1024);
    assertThat(request.messages()).containsExactly(task, requested, result);
    assertThat(formatter.format(request.messages()).getLast().toString()).contains("PINE");
    assertThat(original.getLast()).isEqualTo(language);
    var followUp = GenerateContentConfig.builder();
    formatter.applyOptions(followUp, GenerateOptions.builder().build(), null);
    assertThat(followUp.build().systemInstruction()).isEmpty();
  }

  @Test
  void adaptiveThinkingKeepsItsDefaultBudgetAndHonorsExplicitLimits() {
    var budget =
        com.donts.backend.agent.application.model.ModelReasoningEffortPolicy.GeminiThinkingMode
            .THINKING_BUDGET;
    var level =
        com.donts.backend.agent.application.model.ModelReasoningEffortPolicy.GeminiThinkingMode
            .THINKING_LEVEL;
    var explicit = GenerateOptions.builder().thinkingBudget(4096).build();
    var selected = GeminiRequestModel.thinking(explicit, budget, "high", true);
    assertThat(selected.getThinkingBudget()).isEqualTo(4096);
    assertThat(selected.getIncludeThoughts()).isTrue();
    assertThat(selected.getReasoningEffort()).isNull();
    var adaptive = GeminiRequestModel.thinking(null, level, null, true);
    assertThat(adaptive.getIncludeThoughts()).isTrue();
    assertThat(adaptive.getThinkingBudget()).isNull();
    assertThat(adaptive.getReasoningEffort()).isNull();
  }
}
