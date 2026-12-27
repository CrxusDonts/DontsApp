package com.donts.backend.agent.infrastructure.engine.interactive;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatIllegalArgumentException;

import com.donts.backend.agent.application.execution.dto.ExecutionItemStatus;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.NativeToolFailure;
import com.donts.backend.common.json.JsonUtils;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.message.ToolResultState;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.tool.ToolCallParam;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.regex.Pattern;
import org.junit.jupiter.api.Test;
import tools.jackson.core.type.TypeReference;

class InteractiveAnswerToolTest {
  private static final String NAME = AgentToolNames.SHOW_INTERACTIVE;

  @Test
  void skillExamplesAreValidToolCallsAndTheVersionIsOwnedByTheHost() throws Exception {
    try (var file = getClass().getResourceAsStream("/agent-skills/interactive-visual/SKILL.md")) {
      var examples =
          Pattern.compile("```json\\s+(.+?)\\s+```", Pattern.DOTALL)
              .matcher(new String(file.readAllBytes(), StandardCharsets.UTF_8));
      var fixtures =
          JsonUtils.sharedMapper()
              .readTree(
                  Files.readString(Path.of("../../contracts/agent/interactive-answers.json")));
      var count = 0;
      while (examples.find()) {
        var tool = new InteractiveAnswerTool("task");
        var input =
            JsonUtils.sharedMapper()
                .readValue(examples.group(1), new TypeReference<Map<String, Object>>() {});
        var use = ToolUseBlock.builder().name(NAME).id("show").input(input).build();
        var result =
            tool.callAsync(ToolCallParam.builder().toolUseBlock(use).input(input).build()).block();
        assertThat(result.getState()).isEqualTo(ToolResultState.SUCCESS);
        var answer = tool.attach("简短结论。");
        assertThat(answer).startsWith("简短结论。\n\n```dontsapp-interactive\n").endsWith("\n```");
        var encoded = JsonUtils.sharedMapper().readTree(answer.lines().toList().get(3));
        assertThat(encoded).isEqualTo(fixtures.get(count));
        assertThat(encoded.path("version").asInt()).isOne();
        assertThat(encoded.path("title").asText()).isEqualTo(input.get("title"));
        assertThat(encoded.path("options").size()).isEqualTo(2);
        assertThat(tool.attach(" ")).isBlank();
        String nearLimit = "测".repeat(21845);
        assertThat(tool.attach(nearLimit)).isEqualTo(nearLimit);
        count++;
      }
      assertThat(count).isEqualTo(2);
    }
  }

  @Test
  void onlyOneRepairAndOneReceiptSurviveResumeWithinTheSameGoal() {
    var tool = new InteractiveAnswerTool("task");
    var bad = tool.submit("1", Map.of());
    assertThat(NativeToolFailure.traceStatus(bad.getMetadata()))
        .isEqualTo(ExecutionItemStatus.NEEDS_CORRECTION);
    assertThat(tool.attach("说明")).isEqualTo("说明");
    var receipt = tool.submit("2", numbers(0, 15));
    assertThat(receipt.getState()).isEqualTo(ToolResultState.SUCCESS);
    assertThat(NativeToolFailure.traceCode(tool.submit("3", numbers(3, 2)).getMetadata()))
        .isEqualTo("already_shown");
    var saved = Msg.builder().role(MsgRole.TOOL).name("DontsApp").content(List.of(receipt)).build();
    var next = new InteractiveAnswerTool("task");
    next.restore(List.of(saved));
    assertThat(next.attach("说明"))
        .isEqualTo(tool.attach("说明"))
        .containsOnlyOnce("dontsapp-interactive");
    var later = new InteractiveAnswerTool("task:2");
    later.restore(List.of(saved));
    assertThat(later.attach("说明")).isEqualTo("说明");
  }

  @Test
  void resumingAfterARejectionDoesNotGrantAnotherRepairOrAffectOtherGoals() {
    var tool = new InteractiveAnswerTool("task");
    var invalid = tool.submit("bad", numbers(1, 1));
    var saved = Msg.builder().role(MsgRole.TOOL).name("DontsApp").content(List.of(invalid)).build();
    var resumed = new InteractiveAnswerTool("task");
    resumed.restore(List.of(saved));
    resumed.restore(List.of(saved));
    var rejected = resumed.submit("retry", numbers(-1, 1));
    assertThat(NativeToolFailure.traceStatus(rejected.getMetadata()))
        .isEqualTo(ExecutionItemStatus.FAILED);
    assertThat(resumed.submit("extra", numbers(1, 2)).getState()).isEqualTo(ToolResultState.ERROR);
    var other = new InteractiveAnswerTool("other");
    other.restore(List.of(saved));
    var first = other.submit("bad", numbers(1, 1));
    assertThat(NativeToolFailure.traceStatus(first.getMetadata()))
        .isEqualTo(ExecutionItemStatus.NEEDS_CORRECTION);
    assertThat(other.submit("retry", numbers(1, 2)).getState()).isEqualTo(ToolResultState.SUCCESS);
  }

  @Test
  void rejectsDuplicateResultsAndInvalidDataThenKeepsPlainText() {
    var tool = new InteractiveAnswerTool("task");
    tool.submit("1", numbers(4, 4));
    var last = tool.submit("2", numbers(-1, 2));
    assertThat(NativeToolFailure.traceStatus(last.getMetadata()))
        .isEqualTo(ExecutionItemStatus.FAILED);
    assertThat(tool.submit("3", numbers(1, 2)).getState()).isEqualTo(ToolResultState.ERROR);
    assertThat(tool.attach("对照表")).isEqualTo("对照表");
    for (var bad : List.of("3", Double.NaN, Double.POSITIVE_INFINITY, -1, true)) {
      assertThatIllegalArgumentException()
          .isThrownBy(() -> InteractiveAnswer.schema().decode(numbers(bad, 1)));
    }
    for (var extra :
        List.of(
            Map.of("version", 1),
            Map.of("steps", List.of("a", "b")),
            Map.of("script", "无效"),
            Map.of("prompt", "a\nb"),
            Map.of("unit", " ".repeat(10)),
            Map.of("title", "a".repeat(61)))) {
      var input = new HashMap<>(numbers(1, 2));
      input.putAll(extra);
      assertThatIllegalArgumentException()
          .isThrownBy(() -> InteractiveAnswer.schema().decode(input));
    }
  }

  @Test
  void rejectsMisalignedPathsAndRows() {
    var state = Map.of("text", "完成", "tone", "done");
    var path = Map.of("label", "进度", "states", List.of(state, state));
    for (var invalid :
        List.of(
            Map.of("label", "进度", "states", List.of(state)),
            Map.of("label", "进度", "states", List.of(state, Map.of("text", "重来", "tone", "fail"))),
            Map.of("label", "另一行", "states", List.of(state, state)),
            Map.of("label", "进度", "states", List.of(state, state), "extra", true))) {
      var input =
          Map.<String, Object>of(
              "title",
              "任务",
              "prompt",
              "在哪一步？",
              "steps",
              List.of("读取", "写入"),
              "options",
              List.of(
                  Map.of("label", "场景一", "reason", "原因", "summary", "结果", "paths", List.of(path)),
                  Map.of(
                      "label", "场景二", "reason", "原因", "summary", "结果", "paths", List.of(invalid))));
      assertThatIllegalArgumentException()
          .isThrownBy(() -> InteractiveAnswer.schema().decode(input));
    }
  }

  private static Map<String, Object> numbers(Object a, Object b) {
    return Map.of(
        "title",
        "速率",
        "prompt",
        "选一个方案",
        "unit",
        "次",
        "options",
        List.of(choice("甲", a), choice("乙", b)));
  }

  private static Map<String, Object> choice(String label, Object value) {
    return Map.of(
        "label",
        label,
        "summary",
        "结论",
        "reason",
        "解释",
        "bars",
        List.of(Map.of("label", "请求", "value", value)));
  }
}
