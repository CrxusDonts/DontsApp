package com.donts.backend.agent.infrastructure.engine.memory;

import static com.donts.backend.agent.application.execution.tool.ToolSchemas.arrayRange;
import static com.donts.backend.agent.application.execution.tool.ToolSchemas.described;
import static com.donts.backend.agent.application.execution.tool.ToolSchemas.integerMin;
import static com.donts.backend.agent.application.execution.tool.ToolSchemas.integerRange;
import static com.donts.backend.agent.application.execution.tool.ToolSchemas.stringRange;

import com.donts.backend.agent.application.execution.dto.ToolFailureCategory;
import com.donts.backend.agent.application.execution.dto.ToolOutcome;
import com.donts.backend.agent.application.execution.tool.ToolActionSchema;
import com.donts.backend.agent.application.execution.tool.ToolInputSchema;
import com.donts.backend.agent.application.memory.dto.PreferenceEvidence;
import com.donts.backend.agent.application.memory.dto.PreferenceListPage;
import com.donts.backend.agent.application.memory.dto.PreferenceOutcome;
import com.donts.backend.agent.application.memory.dto.PreferenceReceipt;
import com.donts.backend.agent.domain.memory.service.PersonalMemoryPolicy;
import com.donts.backend.common.validation.UuidValidator;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import lombok.Builder;
import org.apache.commons.lang3.StringUtils;

/** 两端共享记忆工具的动作约束、输入校验、分页和结果协议。情景召回只由具备该能力的宿主启用。 */
public abstract class MemoryToolProtocol {
  /** 参数名：动作类型。 */
  private static final String FIELD_ACTION = "action";

  /** 参数名：偏好主题词。 */
  private static final String FIELD_TOPIC = "topic";

  /** 参数名：偏好适用范围。 */
  private static final String FIELD_SCOPE = "scope";

  /** 参数名：偏好规则正文。 */
  private static final String FIELD_ASSERTION = "assertion";

  /** 参数名：偏好 ID。 */
  private static final String FIELD_ID = "id";

  /** 参数名：偏好修订号。 */
  private static final String FIELD_REVISION = "revision";

  /** 参数名：单组检索关键词。 */
  private static final String FIELD_QUERY = "query";

  /** 参数名：多组近义/多角度检索关键词数组。 */
  private static final String FIELD_QUERIES = "queries";

  /** 参数名：近况时间窗口天数。 */
  private static final String FIELD_RECENT_DAYS = "recentDays";

  /** 参数名：分页偏移量。 */
  private static final String FIELD_OFFSET = "offset";

  /** 参数名：单页返回条数上限。 */
  private static final String FIELD_LIMIT = "limit";

  /** 动作编码：保存新偏好。 */
  public static final String ACTION_SAVE = "save";

  /** 动作编码：修正已有偏好。 */
  public static final String ACTION_CORRECT = "correct";

  /** 动作编码：撤回已有偏好。 */
  public static final String ACTION_FORGET = "forget";

  /** 动作编码：查阅/搜索全部生效个人记忆。 */
  public static final String ACTION_LIST = "list";

  /** 动作编码：跨会话情景召回。 */
  public static final String ACTION_RECALL = "recall";

  /** 单条检索关键词最大长度。 */
  private static final int QUERY_LIMIT = 256;

  /** 本机单页最多返回十条，避免长条目超出工具正文预算。 */
  private static final int LOCAL_PAGE = 10;

  /** list 动作默认单页条数。 */
  private static final int DEFAULT_LIST_LIMIT = 50;

  /** list 动作单页最大条数。 */
  private static final int MAX_LIST_LIMIT = 100;

  /** 个人记忆列表最大偏移。 */
  private static final int MAX_LIST_OFFSET = 10_000;

  public static ToolOutcome<Object> listOutcome(PreferenceListPage page) {
    if (page == null) {
      return new ToolOutcome.Failed<>(
          ToolFailureCategory.PERMISSION_DENIED, "memory_disabled", "账号当前已关闭个人记忆功能。", false, null);
    }
    Map<String, Object> payload = new LinkedHashMap<>();
    payload.put("total", page.total());
    payload.put("offset", page.offset());
    payload.put("items", page.items());
    return new ToolOutcome.Succeeded<>(
        payload,
        "共检索到 " + page.total() + " 条个人记忆（本次返回 " + page.items().size() + " 条）。",
        List.of(),
        Map.of());
  }

  public static ToolOutcome<Object> preferenceOutcome(PreferenceReceipt receipt) {
    PreferenceReceipt safe =
        receipt == null ? PreferenceReceipt.of(PreferenceOutcome.REJECTED) : receipt;
    if (safe.outcome() == PreferenceOutcome.DISABLED) {
      return new ToolOutcome.Failed<>(
          ToolFailureCategory.PERMISSION_DENIED,
          "memory_disabled",
          StringUtils.defaultIfBlank(safe.reason(), "账号当前已关闭个人记忆功能。"),
          false,
          safe.hint());
    }
    if (safe.outcome() == PreferenceOutcome.REJECTED) {
      return new ToolOutcome.Failed<>(
          ToolFailureCategory.INVALID_ARGUMENTS,
          "memory_rejected",
          StringUtils.defaultIfBlank(safe.reason(), "当前记忆操作未满足校验要求。"),
          true,
          safe.hint());
    }
    Map<String, Object> payload = new LinkedHashMap<>();
    payload.put("outcome", safe.outcome().name());
    if (safe.memoryId() != null) {
      payload.put("memoryId", safe.memoryId());
    }
    if (safe.revision() != null) {
      payload.put("revision", safe.revision());
    }
    if (StringUtils.isNotBlank(safe.reason())) {
      payload.put("reason", safe.reason());
    }
    if (StringUtils.isNotBlank(safe.hint())) {
      payload.put("hint", safe.hint());
    }
    return new ToolOutcome.Succeeded<>(payload, safe.reason(), List.of(), Map.of());
  }

  /**
   * @param queryLength 单条检索关键词长度
   * @param queries 最多合并的检索词条数
   * @param minDays 最短回顾天数
   * @param maxDays 最长回顾天数
   */
  public record EpisodeLimits(int queryLength, int queries, int minDays, int maxDays) {}

  /** 只能处理当前范围内已获授权的个人记忆。 */
  public static ToolInputSchema<Input> personal() {
    return schema(null);
  }

  protected static ToolInputSchema<Input> schema(EpisodeLimits episodes) {
    boolean local = episodes == null;
    int limit = local ? LOCAL_PAGE : DEFAULT_LIST_LIMIT;
    Map<String, Object> properties = new LinkedHashMap<>();
    Map<String, Object> topic = stringRange(2, PersonalMemoryPolicy.TOPIC_LIMIT);
    properties.put(FIELD_TOPIC, local ? described(topic, "从本轮用户原话逐字摘录的简短主题，如周报") : topic);
    properties.put(
        FIELD_SCOPE,
        described(
            stringRange(1, PersonalMemoryPolicy.SCOPE_LIMIT),
            local ? "从本轮用户原话逐字摘录的适用场景，可省略，不改变所属项目" : "适用场景，全局偏好省略"));
    properties.put(
        FIELD_ASSERTION,
        described(
            stringRange(1, PersonalMemoryPolicy.ASSERTION_LIMIT),
            local ? "须逐字摘自本轮用户消息中的一段连续原话" : "向用户展示的完整规则或事实"));
    properties.put(FIELD_ID, stringRange(36, 36));
    properties.put(FIELD_REVISION, integerMin(1));
    properties.put(
        FIELD_QUERY,
        local
            ? stringRange(1, QUERY_LIMIT)
            : described(
                stringRange(1, episodes.queryLength()), "recall 至少传 query、queries、recentDays 之一"));
    properties.put(FIELD_OFFSET, integerRange(0, MAX_LIST_OFFSET));
    properties.put(
        FIELD_LIMIT,
        described(integerRange(1, local ? LOCAL_PAGE : MAX_LIST_LIMIT), "默认 " + limit));
    ToolActionSchema actions =
        new ToolActionSchema()
            .action(ACTION_SAVE, List.of(FIELD_TOPIC, FIELD_ASSERTION), FIELD_SCOPE)
            .action(
                ACTION_CORRECT,
                List.of(FIELD_ID, FIELD_REVISION, FIELD_ASSERTION),
                FIELD_TOPIC,
                FIELD_SCOPE)
            .action(ACTION_FORGET, List.of(FIELD_ID, FIELD_REVISION))
            .action(ACTION_LIST, List.of(), FIELD_QUERY, FIELD_OFFSET, FIELD_LIMIT);
    if (episodes != null) {
      properties.put(
          FIELD_QUERIES,
          described(
              arrayRange(stringRange(1, episodes.queryLength()), 1, episodes.queries()),
              "与 query 合并去重后取前 " + episodes.queries() + " 组"));
      properties.put(FIELD_RECENT_DAYS, integerRange(episodes.minDays(), episodes.maxDays()));
      actions.action(ACTION_RECALL, List.of(), FIELD_QUERY, FIELD_QUERIES, FIELD_RECENT_DAYS);
    }
    return actions.compile(
        properties,
        local ? Set.of(ACTION_LIST) : Set.of(ACTION_LIST, ACTION_RECALL),
        raw -> decodeInput(raw, limit, local ? 0 : episodes.queries()));
  }

  private static Input decodeInput(Map<String, Object> raw, int defaultLimit, int maxQueries) {
    String action = ToolInputSchema.text(raw, FIELD_ACTION);
    String id = ToolInputSchema.text(raw, FIELD_ID);
    String assertion = ToolInputSchema.text(raw, FIELD_ASSERTION);
    PreferenceEvidence evidence =
        assertion == null
            ? null
            : new PreferenceEvidence(
                ToolInputSchema.text(raw, FIELD_TOPIC),
                ToolInputSchema.text(raw, FIELD_SCOPE),
                assertion,
                null);
    String query = ToolInputSchema.text(raw, FIELD_QUERY);
    List<String> queries = List.of();
    Number days = (Number) raw.get(FIELD_RECENT_DAYS);
    if (ACTION_RECALL.equals(action)) {
      queries = recallQueries(query, raw.get(FIELD_QUERIES), maxQueries);
      if (queries.isEmpty() && days == null) {
        throw new IllegalArgumentException("recall 至少需提供 query、queries 或 recentDays 之一");
      }
      query = queries.isEmpty() ? null : queries.getFirst();
    }
    return Input.builder()
        .action(action)
        .id(id == null ? null : UuidValidator.requireCanonical(id))
        .revision(((Number) raw.getOrDefault(FIELD_REVISION, 0L)).longValue())
        .evidence(evidence)
        .query(query)
        .queries(queries)
        .recentDays(days == null ? null : days.intValue())
        .offset(((Number) raw.getOrDefault(FIELD_OFFSET, 0)).intValue())
        .limit(((Number) raw.getOrDefault(FIELD_LIMIT, defaultLimit)).intValue())
        .build();
  }

  private static List<String> recallQueries(String query, Object extra, int maxQueries) {
    Set<String> merged = new LinkedHashSet<>();
    if (query != null) {
      merged.add(query);
    }
    if (extra instanceof List<?> queries) {
      for (Object item : queries) {
        if (merged.size() >= maxQueries) {
          break;
        }
        merged.add(((String) item).strip());
      }
    }
    return List.copyOf(merged);
  }

  /**
   * 统一记忆工具解码入参。
   *
   * @param action 操作类型（save/correct/forget/list/recall）
   * @param id 目标记忆 UUID（correct/forget）
   * @param revision 目标记忆修订号（correct/forget）
   * @param evidence 偏好内容（save/correct）
   * @param query 单组检索关键词（list 可选；recall 保留首个合并查询词）
   * @param queries recall 合并去重后的多组检索词列表（0..4 条）
   * @param recentDays recall 可选时间窗口天数（1..365）
   * @param offset list 分页偏移量
   * @param limit list 单页最大条数
   */
  @Builder
  public record Input(
      String action,
      String id,
      long revision,
      PreferenceEvidence evidence,
      String query,
      List<String> queries,
      Integer recentDays,
      int offset,
      int limit) {}
}
