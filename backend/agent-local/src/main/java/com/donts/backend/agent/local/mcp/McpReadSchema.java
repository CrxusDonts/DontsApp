package com.donts.backend.agent.local.mcp;

import com.donts.backend.agent.application.execution.tool.ToolSchemas;
import com.donts.backend.agent.application.mcp.dto.McpToolRisk;
import com.donts.backend.agent.application.mcp.dto.McpToolView;
import com.donts.backend.agent.domain.mcp.service.McpActionPolicy;
import com.donts.backend.agent.infrastructure.engine.context.BoundedToolOutput;
import com.donts.backend.agent.infrastructure.engine.mcp.GitHubToolRisk;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.common.net.OutboundTargetPolicy;
import com.donts.backend.common.security.SecretRedactor;
import com.google.common.base.Utf8;
import java.math.BigDecimal;
import java.net.URI;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.regex.Pattern;

/**
 * 仅投影可核验的参数子集，拒绝动态引用、开放参数、隐式认证和写操作。远端注解只能收紧本机授权。
 *
 * @param view 不含服务端说明、示例、默认值和元数据的模型可见定义
 * @param digest 调用前复查的完整工具定义版本
 */
record McpReadSchema(McpToolView view, String digest) {
  /** 整数类型。 */
  private static final String INTEGER = "integer";

  /** 封闭对象类型。 */
  private static final String OBJECT = "object";

  /** 数组元素定义。 */
  private static final String ITEMS = "items";

  /** 原始值的可选范围。 */
  private static final String ENUM = "enum";

  /** 工具名只允许可核对的 ASCII 标识符，禁止通配和分隔符歧义。 */
  private static final Pattern NAME = Pattern.compile("[A-Za-z][A-Za-z0-9_.-]{0,127}");

  /** 用户显式授权依然不能开放可执行、写入、通用请求或交互浏览器原语。 */
  private static final Pattern UNSAFE =
      Pattern.compile(
          "(^|[_.-])(add|apply|approve|attach|auth|bash|browser|cancel|change|click|close|commit|"
              + "command|create|curl|delete|dispatch|download|edit|eval|exec|execute|fetch_url|grant|http|insert|"
              + "install|invoke|login|manage|merge|modify|move|navigate|open_url|patch|post|publish|"
              + "push|put|remove|replace|run|save|script|send|set|shell|sql|submit|terminal|update|upsert|webdriver|"
              + "upload|webhook|write)([_.-]|$)");

  /** 远端不允许通过参数定义要求本机密钥、任意目标地址、动态请求或脚本。 */
  private static final Pattern PRIVATE_FIELD =
      Pattern.compile(
          "(password|passwd|secret|token|authorization|credential|cookie|apikey|accesskey|"
              + "privatekey|sessionid|header|endpoint|url|uri|webhook|script|command|shell|"
              + "proxy|^auth$|^action$|^method$|^operation$|^mode$|^host$|^sql$|^meta$)");

  /** 不接受需要完整外部解释器、正则执行或网络解析的约束。 */
  private static final Set<String> UNSUPPORTED =
      Set.of(
          "$ref",
          "$dynamicRef",
          "oneOf",
          "anyOf",
          "allOf",
          "if",
          "not",
          "patternProperties",
          "pattern",
          "dependentRequired",
          "dependentSchemas",
          "prefixItems",
          "contains");

  /** 简单标量，不会触发动态类型解析。 */
  private static final Set<String> SCALARS = Set.of("string", "boolean", INTEGER, "number");

  static boolean readName(URI endpoint, String name) {
    if (!NAME.matcher(name).matches() || SecretRedactor.containsSecret(name)) {
      return false;
    }
    if ("api.githubcopilot.com".equalsIgnoreCase(OutboundTargetPolicy.normalizedHost(endpoint))) {
      return GitHubToolRisk.classify(name) == McpToolRisk.READ;
    }
    String normalized = name.replaceAll("([a-z0-9])([A-Z])", "$1_$2").toLowerCase(Locale.ROOT);
    return !UNSAFE.matcher(normalized).find();
  }

  static McpReadSchema freeze(String name, Map<?, ?> definition, LocalMcp config) {
    if (!name.equals(definition.get("name"))
        || !(definition.get("annotations") instanceof Map<?, ?> annotations)
        || !Boolean.TRUE.equals(annotations.get("readOnlyHint"))
        || (annotations.containsKey("destructiveHint")
            && !Boolean.FALSE.equals(annotations.get("destructiveHint")))) {
      throw new IllegalArgumentException();
    }
    Map<String, Object> schema = project(definition.get("inputSchema"), 0);
    String publicShape = JsonUtils.toJson(schema);
    if (!OBJECT.equals(schema.get(ToolSchemas.PROP_TYPE))
        || Utf8.encodedLength(publicShape) > 12_288
        || config.sensitive(publicShape)
        || SecretRedactor.containsSecret(publicShape)) {
      throw new IllegalArgumentException();
    }
    McpToolView view = new McpToolView(name, "已配置的只读查询", McpToolRisk.READ.getCode(), true, schema);
    String version = DigestUtils.sha256Hex(JsonUtils.toCanonicalJson(definition));
    return new McpReadSchema(view, version);
  }

  private static Map<String, Object> project(Object raw, int depth) {
    if (depth > 6
        || !(raw instanceof Map<?, ?> source)
        || !(source.get(ToolSchemas.PROP_TYPE) instanceof String type)
        || source.keySet().stream().anyMatch(UNSUPPORTED::contains)) {
      throw new IllegalArgumentException();
    }
    if (OBJECT.equals(type)) {
      return object(source, depth);
    }
    Map<String, Object> result = new LinkedHashMap<>();
    result.put(ToolSchemas.PROP_TYPE, type);
    if ("array".equals(type)) {
      result.put(ITEMS, project(source.get(ITEMS), depth + 1));
    } else if (!SCALARS.contains(type)) {
      throw new IllegalArgumentException();
    }
    if (source.containsKey(ENUM)) {
      if (!(source.get(ENUM) instanceof List<?> items)
          || items.isEmpty()
          || items.size() > 64
          || !items.stream().allMatch(McpReadSchema::literal)) {
        throw new IllegalArgumentException();
      }
      result.put(ENUM, List.copyOf(items));
    }
    for (String key :
        List.of("minimum", "maximum", "minLength", "maxLength", "minItems", "maxItems")) {
      if (source.get(key) instanceof Number bound) {
        result.put(key, bound);
      }
    }
    return Map.copyOf(result);
  }

  private static boolean literal(Object value) {
    return value instanceof Number
        || value instanceof Boolean
        || (value instanceof String text && text.matches("[A-Za-z0-9_.-]{1,64}"));
  }

  private static Map<String, Object> object(Map<?, ?> source, int depth) {
    Object properties =
        source.containsKey(ToolSchemas.PROP_PROPERTIES)
            ? source.get(ToolSchemas.PROP_PROPERTIES)
            : Map.of();
    Object required =
        source.containsKey(ToolSchemas.PROP_REQUIRED)
            ? source.get(ToolSchemas.PROP_REQUIRED)
            : List.of();
    if (!(properties instanceof Map<?, ?> props)
        || !(required instanceof List<?> keys)
        || props.size() > 64
        || keys.size() > props.size()) {
      throw new IllegalArgumentException();
    }
    Map<String, Object> fields = new LinkedHashMap<>();
    List<String> requiredNames = new ArrayList<>();
    for (Map.Entry<?, ?> entry : props.entrySet()) {
      if (!(entry.getKey() instanceof String key)
          || !NAME.matcher(key).matches()
          || PRIVATE_FIELD.matcher(key.replaceAll("[_.-]", "").toLowerCase(Locale.ROOT)).find()) {
        throw new IllegalArgumentException();
      }
      fields.put(key, project(entry.getValue(), depth + 1));
    }
    for (Object key : keys) {
      if (!(key instanceof String name)
          || !fields.containsKey(name)
          || requiredNames.contains(name)) {
        throw new IllegalArgumentException();
      }
      requiredNames.add(name);
    }
    return ToolSchemas.object(Map.copyOf(fields), List.copyOf(requiredNames));
  }

  /** 审批前冻结，并确保网络发送的参数与预览是同一 JSON 值。 */
  static String canonicalArguments(Object raw) {
    if (!(raw instanceof Map<?, ?> map)) {
      throw new IllegalArgumentException();
    }
    Map<String, Object> args = new LinkedHashMap<>();
    map.forEach((key, value) -> args.put((String) key, value));
    McpActionPolicy.arguments(args);
    String canonical = JsonUtils.toCanonicalJson(args);
    if (Utf8.encodedLength(canonical) > BoundedToolOutput.MAX_READ_BYTES
        || canonical.codePoints().anyMatch(c -> Character.getType(c) == Character.FORMAT)
        || SecretRedactor.containsSecret(canonical)) {
      throw new IllegalArgumentException();
    }
    return canonical;
  }

  /** 首次审批前和实际发送前均以冻结定义校验同一份规范化参数。 */
  Map<?, ?> checkedArguments(String canonical) {
    Map<?, ?> arguments = JsonUtils.fromJson(canonical, Map.class);
    if (!accepts(view.inputSchema(), arguments)) {
      throw new IllegalArgumentException();
    }
    return arguments;
  }

  private static boolean accepts(Map<?, ?> schema, Object value) {
    if (schema.get(ENUM) instanceof List<?> choices && !choices.contains(value)) {
      return false;
    }
    return switch ((String) schema.get(ToolSchemas.PROP_TYPE)) {
      case OBJECT -> value instanceof Map<?, ?> map && matchesFields(schema, map);
      case "array" ->
          value instanceof List<?> items
              && items.size() <= 256
              && within(schema, BigDecimal.valueOf(items.size()), "minItems", "maxItems")
              && items.stream().allMatch(item -> accepts((Map<?, ?>) schema.get(ITEMS), item));
      case "string" ->
          value instanceof String text
              && within(
                  schema,
                  BigDecimal.valueOf(text.codePointCount(0, text.length())),
                  "minLength",
                  "maxLength");
      case "boolean" -> value instanceof Boolean;
      case "number", INTEGER -> value instanceof Number number && matchesNumber(schema, number);
      default -> false;
    };
  }

  private static boolean matchesFields(Map<?, ?> schema, Map<?, ?> input) {
    Map<?, ?> fields = (Map<?, ?>) schema.get(ToolSchemas.PROP_PROPERTIES);
    if (!input.keySet().containsAll((List<?>) schema.get(ToolSchemas.PROP_REQUIRED))) {
      return false;
    }
    for (Map.Entry<?, ?> entry : input.entrySet()) {
      if (!(fields.get(entry.getKey()) instanceof Map<?, ?> field)
          || !accepts(field, entry.getValue())) {
        return false;
      }
    }
    return true;
  }

  private static boolean matchesNumber(Map<?, ?> schema, Number number) {
    BigDecimal decimal = new BigDecimal(number.toString());
    return (!INTEGER.equals(schema.get(ToolSchemas.PROP_TYPE))
            || decimal.stripTrailingZeros().scale() <= 0)
        && within(schema, decimal, "minimum", "maximum");
  }

  private static boolean within(Map<?, ?> schema, BigDecimal value, String low, String high) {
    return (!(schema.get(low) instanceof Number min)
            || value.compareTo(new BigDecimal(min.toString())) >= 0)
        && (!(schema.get(high) instanceof Number max)
            || value.compareTo(new BigDecimal(max.toString())) <= 0);
  }
}
