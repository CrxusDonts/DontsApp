package com.donts.backend.agent.infrastructure.engine.model;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.model.cloud.ModelProfiles;
import com.donts.backend.agent.application.model.cloud.dto.ModelProfileCommand;
import com.donts.backend.agent.application.model.cloud.dto.ModelProviderRecord;
import com.donts.backend.agent.application.model.cloud.port.ModelCredentials;
import com.donts.backend.agent.application.model.cloud.port.ModelDefaults;
import com.donts.backend.agent.application.model.cloud.port.ModelProfileStore;
import com.donts.backend.agent.application.model.dto.ModelProfileView;
import com.google.genai.types.GenerateContentConfig;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.model.GenerateOptions;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;

class GeminiVisualFormatterTest {
  @Test
  void aToolReceiptRemainsLastWhenTheAgentAddsItsEphemeralLanguageRule() {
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
    var language = Msg.builder().role(MsgRole.SYSTEM).textContent("使用简体中文").build();
    var original = List.of(core, task, requested, result, language);
    var request =
        GeminiVisualFormatter.prepare(original, GenerateOptions.builder().maxTokens(1024).build());
    var config = GenerateContentConfig.builder();
    formatter.applyOptions(config, request.options(), null);
    var wire = config.build();
    assertThat(wire.systemInstruction().orElseThrow().parts().orElseThrow().getFirst().text())
        .contains("按真实回执回答\n\n使用简体中文");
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

  @Test
  void modelProfilesDefaultsReasoningSummaryTrueForNewGeminiThinkingProfile() {
    ModelProfileStore store = mock(ModelProfileStore.class);
    ModelCredentials credentials = mock(ModelCredentials.class);
    when(credentials.available()).thenReturn(true);
    String geminiProviderId = "00000000-0000-4000-8000-000000000021";
    ModelProviderRecord geminiProvider =
        ModelProviderRecord.builder()
            .id(geminiProviderId)
            .ownerId("owner")
            .apiStyle("gemini")
            .baseUrl("https://generativelanguage.googleapis.com")
            .currentVersionId("ver-gem")
            .build();
    when(store.provider("owner", geminiProviderId)).thenReturn(Optional.of(geminiProvider));
    ModelProfiles service = new ModelProfiles(store, credentials, mock(ModelDefaults.class), null);

    // 1. 新建 Gemini 思考模型且未显式传入 reasoningSummary 时默认开启 true。
    ModelProfileView thinkingDefault =
        service.create(
            "owner",
            ModelProfileCommand.builder()
                .operationId(UUID.randomUUID().toString())
                .baseRevision(0L)
                .name("Gemini 4 Neon Default")
                .providerId(geminiProviderId)
                .modelName("gemini-4-neon")
                .enabled(true)
                .build());
    assertThat(thinkingDefault.reasoningSummary()).isTrue();

    // 2. 显式关闭 reasoningSummary=false 时尊重用户选择。
    ModelProfileView thinkingExplicitFalse =
        service.create(
            "owner",
            ModelProfileCommand.builder()
                .operationId(UUID.randomUUID().toString())
                .baseRevision(0L)
                .name("Gemini 4 Neon Disabled")
                .providerId(geminiProviderId)
                .modelName("gemini-4-neon")
                .enabled(true)
                .reasoningSummary(false)
                .build());
    assertThat(thinkingExplicitFalse.reasoningSummary()).isFalse();

    // 3. 非思考 Gemini（如 gemini-2.0-flash）未显式传入时默认 false，不触发校验报错。
    ModelProfileView nonThinkingDefault =
        service.create(
            "owner",
            ModelProfileCommand.builder()
                .operationId(UUID.randomUUID().toString())
                .baseRevision(0L)
                .name("Gemini 2.0 Flash")
                .providerId(geminiProviderId)
                .modelName("gemini-2.0-flash")
                .enabled(true)
                .build());
    assertThat(nonThinkingDefault.reasoningSummary()).isFalse();
  }
}
