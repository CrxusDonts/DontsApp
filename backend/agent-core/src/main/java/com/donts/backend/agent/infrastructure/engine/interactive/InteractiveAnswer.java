package com.donts.backend.agent.infrastructure.engine.interactive;

import com.donts.backend.agent.application.execution.tool.ToolInputSchema;
import com.donts.backend.agent.application.execution.tool.ToolSchemas;
import com.donts.backend.common.json.JsonUtils;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.function.Function;

/** 交互回答的受控内容。展示层只收到文字、状态和数字，不执行模型生成的程序。
 * @param json 两端按版本读取的规范化内容
 */
record InteractiveAnswer(String json) {
  /** 演示标题。 */
  private static final String TITLE = "title";

  /** 交互提示和固定前提。 */
  private static final String PROMPT = "prompt";

  /** 流程的列标题。 */
  private static final String STEPS = "steps";

  /** 数值的共同单位。 */
  private static final String UNIT = "unit";

  /** 供用户切换的条件。 */
  private static final String OPTIONS = "options";

  /** 行或条件的可见名称。 */
  private static final String LABEL = "label";

  /** 当前结论。 */
  private static final String SUMMARY = "summary";

  /** 变化的原因。 */
  private static final String REASON = "reason";

  /** 流程行。 */
  private static final String PATHS = "paths";

  /** 按步骤排列的状态。 */
  private static final String STATES = "states";

  /** 无色彩时可读的状态说明。 */
  private static final String TEXT = "text";

  /** 状态的语义。 */
  private static final String TONE = "tone";

  /** 数值行。 */
  private static final String BARS = "bars";

  /** 条形长度对应的值。 */
  private static final String VALUE = "value";

  /** 行校验的提示名。 */
  private static final String ROW_LABEL = "行名";

  /** 单个演示的传输预算。 */
  private static final int MAX_BYTES = 32 * 1024;

  /** 双方约定的流程状态。 */
  private static final List<String> TONES = List.of("done", "next", "idle", "redo");

  static ToolInputSchema<InteractiveAnswer> schema() {
    Map<String, Object> label = ToolSchemas.stringRange(1, 24);
    Map<String, Object> state =
        ToolSchemas.object(
            Map.of(TEXT, ToolSchemas.stringRange(1, 16), TONE, ToolSchemas.stringEnum(TONES)),
            List.of(TEXT, TONE));
    Map<String, Object> path =
        ToolSchemas.object(
            Map.of(LABEL, label, STATES, ToolSchemas.arrayRange(state, 2, 5)),
            List.of(LABEL, STATES));
    Map<String, Object> bar =
        ToolSchemas.object(
            Map.of(LABEL, label, VALUE, Map.of("type", "number", "minimum", 0)),
            List.of(LABEL, VALUE));
    Map<String, Object> option =
        ToolSchemas.object(
            Map.of(
                LABEL,
                label,
                SUMMARY,
                ToolSchemas.stringRange(1, 100),
                REASON,
                ToolSchemas.stringRange(1, 240),
                PATHS,
                ToolSchemas.arrayRange(path, 1, 3),
                BARS,
                ToolSchemas.arrayRange(bar, 1, 6)),
            List.of(LABEL, SUMMARY, REASON));
    return ToolInputSchema.object(
        Map.of(
            TITLE,
            ToolSchemas.stringRange(1, 60),
            PROMPT,
            ToolSchemas.described(ToolSchemas.stringRange(1, 80), "交代固定前提和可以切换的条件"),
            STEPS,
            ToolSchemas.described(
                ToolSchemas.arrayRange(ToolSchemas.stringRange(1, 16), 2, 5), "流程的阶段名，按操作顺序"),
            UNIT,
            ToolSchemas.described(ToolSchemas.stringRange(1, 12), "数值比较的共同单位"),
            OPTIONS,
            ToolSchemas.described(
                ToolSchemas.arrayRange(option, 2, 6), "每个选项展示结论、原因和各行变化。第一个为默认，行名与顺序保持一致")),
        List.of(TITLE, PROMPT, OPTIONS),
        InteractiveAnswer::validate);
  }

  private static InteractiveAnswer validate(Map<String, Object> input) {
    boolean flow = input.containsKey(STEPS);
    require(flow != input.containsKey(UNIT), "流程传 steps，数值比较传 unit，二选一");
    String title = text(input.get(TITLE), TITLE, 60);
    String prompt = text(input.get(PROMPT), PROMPT, 80);
    List<String> steps =
        flow ? list(input.get(STEPS), STEPS, 2, 5, v -> text(v, "步骤名", 16)) : List.of();
    require(new HashSet<>(steps).size() == steps.size(), "步骤名需要互不相同");
    String field = flow ? PATHS : BARS;
    List<Map<String, Object>> options =
        list(
            input.get(OPTIONS),
            OPTIONS,
            2,
            6,
            raw -> {
              Map<?, ?> o = object(raw, "选项", Set.of(LABEL, SUMMARY, REASON, field));
              List<Map<String, Object>> rows =
                  list(o.get(field), field, 1, flow ? 3 : 6, row -> row(row, steps.size()));
              unique(rows, ROW_LABEL);
              return Map.<String, Object>of(
                  LABEL,
                  text(o.get(LABEL), "选项名", 24),
                  SUMMARY,
                  text(o.get(SUMMARY), "结论", 100),
                  REASON,
                  text(o.get(REASON), "原因", 240),
                  field,
                  rows);
            });
    unique(options, "选项名");
    List<String> names = labels(options.getFirst().get(field));
    for (Map<String, Object> option : options) {
      require(names.equals(labels(option.get(field))), "所有选项的行名与行顺序必须一致");
    }
    require(
        options.stream().map(o -> o.get(field)).distinct().count() > 1, "切换条件时至少有一步状态或一个数值应发生变化");
    String encoded =
        JsonUtils.toCanonicalJson(
            Map.of(
                "version",
                1,
                TITLE,
                title,
                PROMPT,
                prompt,
                flow ? STEPS : UNIT,
                flow ? steps : text(input.get(UNIT), "单位", 12),
                OPTIONS,
                options));
    require(encoded.getBytes(StandardCharsets.UTF_8).length <= MAX_BYTES, "交互内容超过 32 KiB，请精简场景");
    return new InteractiveAnswer(encoded);
  }

  private static Map<String, Object> row(Object raw, int count) {
    if (count == 0) {
      Map<?, ?> bar = object(raw, "数值行", Set.of(LABEL, VALUE));
      if (!(bar.get(VALUE) instanceof Number value)
          || !Double.isFinite(value.doubleValue())
          || value.doubleValue() < 0) {
        throw new IllegalArgumentException("value 必须是非负有限数字");
      }
      return Map.of(LABEL, text(bar.get(LABEL), ROW_LABEL, 24), VALUE, value.doubleValue());
    }
    Map<?, ?> path = object(raw, "流程行", Set.of(LABEL, STATES));
    List<Map<String, String>> states =
        list(
            path.get(STATES),
            STATES,
            count,
            count,
            value -> {
              Map<?, ?> state = object(value, "步骤状态", Set.of(TONE, TEXT));
              String tone = text(state.get(TONE), TONE, 4);
              require(TONES.contains(tone), "tone 仅允许 done、next、idle 和 redo");
              return Map.of(TONE, tone, TEXT, text(state.get(TEXT), "状态说明", 16));
            });
    return Map.of(LABEL, text(path.get(LABEL), ROW_LABEL, 24), STATES, states);
  }

  private static void unique(List<Map<String, Object>> rows, String field) {
    require(
        rows.stream().map(row -> row.get(LABEL)).distinct().count() == rows.size(), field + "不能重复");
  }

  private static List<String> labels(Object rows) {
    return ((List<?>) rows).stream().map(row -> (String) ((Map<?, ?>) row).get(LABEL)).toList();
  }

  private static Map<?, ?> object(Object raw, String field, Set<String> keys) {
    if (raw instanceof Map<?, ?> map && map.keySet().equals(keys)) {
      return map;
    }
    throw new IllegalArgumentException(field + "必须且只能包含 " + String.join("、", keys));
  }

  private static String text(Object raw, String field, int max) {
    if (raw instanceof String value) {
      String text = value.strip();
      if (!text.isEmpty()
          && text.codePointCount(0, text.length()) <= max
          && text.codePoints()
              .noneMatch(c -> Character.isISOControl(c) || c == 0x2028 || c == 0x2029)) {
        return text;
      }
    }
    throw new IllegalArgumentException(field + "需要 1 至 " + max + " 个字符的单行文字");
  }

  private static <T> List<T> list(
      Object value, String field, int min, int max, Function<Object, T> parse) {
    if (!(value instanceof List<?> items) || items.size() < min || items.size() > max) {
      throw new IllegalArgumentException(
          field + "需要 " + (min == max ? min : min + " 至 " + max) + " 项");
    }
    List<T> result = new ArrayList<>();
    for (Object item : items) {
      result.add(parse.apply(item));
    }
    return List.copyOf(result);
  }

  private static void require(boolean condition, String message) {
    if (!condition) {
      throw new IllegalArgumentException(message);
    }
  }
}
