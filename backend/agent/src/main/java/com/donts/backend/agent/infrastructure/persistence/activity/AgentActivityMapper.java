package com.donts.backend.agent.infrastructure.persistence.activity;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;
import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Param;
import org.apache.ibatis.annotations.Select;

/** Agent 对话活跃度与模型用量只读查询 Mapper，仅访问 {@code agent_*} 基表。 */
@Mapper
public interface AgentActivityMapper {
  /** 云端请求同时参与会话活跃度与模型用量。本机请求只计入下方账号用量汇总。 */
  String MODEL_REQUESTS_CTE =
      """
      WITH model_requests AS (
          SELECT mc.owner_id, t.conversation_id, mc.created_at,
              mc.binding, mc.settled, mc.input_tokens, mc.charged_output
          FROM agent_model_calls mc
          JOIN agent_tasks t
            ON t.id = mc.task_id AND t.owner_id = mc.owner_id
          WHERE mc.binding IS NOT NULL
            AND mc.reserved_output IS NOT NULL
            AND mc.owner_id = #{owner}
            AND mc.created_at >= COALESCE(CAST(#{start} AS timestamptz), '-infinity'::timestamptz)
            AND mc.created_at < #{end}
      )
      """;

  /** 按账号与半开时间区间聚合 Agent 对话消息、任务创建与模型请求活动。 */
  String CONVERSATION_ACTIVITY_CTE =
      MODEL_REQUESTS_CTE
          + """
      , conversation_activity AS (
          SELECT c.owner_id, c.id, c.title, a.occurred_at
          FROM (
              SELECT m.owner_id, m.conversation_id, m.created_at AS occurred_at
              FROM agent_conversation_messages m
              WHERE m.owner_id = #{owner}
                AND m.created_at >= COALESCE(CAST(#{start} AS timestamptz), '-infinity'::timestamptz)
                AND m.created_at < #{end}
              UNION ALL
              SELECT t.owner_id, t.conversation_id, t.created_at AS occurred_at
              FROM agent_tasks t
              WHERE t.owner_id = #{owner}
                AND t.created_at >= COALESCE(CAST(#{start} AS timestamptz), '-infinity'::timestamptz)
                AND t.created_at < #{end}
              UNION ALL
              SELECT owner_id, conversation_id, created_at AS occurred_at
              FROM model_requests
          ) a
          JOIN agent_conversations c
            ON c.id = a.conversation_id AND c.owner_id = a.owner_id
      )
      """;

  /**
   * 统计区间内按目标时区切分的每日活跃对话数与区间去重总计。
   *
   * @param owner 所属账号标识
   * @param start 起始时刻（含，可空）
   * @param end 截止时刻（不含）
   * @param zone IANA 时区名
   * @return 每日计数及末尾总计行
   */
  @Select(
      CONVERSATION_ACTIVITY_CTE
          + """
      SELECT (occurred_at AT TIME ZONE #{zone})::date AS date,
          COUNT(DISTINCT id) AS active_conversations
      FROM conversation_activity
      GROUP BY GROUPING SETS ((date), ())
      ORDER BY date NULLS LAST
      """)
  List<DailyCountRow> counts(
      @Param("owner") String owner,
      @Param("start") Instant start,
      @Param("end") Instant end,
      @Param("zone") String zone);

  /**
   * 汇总区间内模型请求次数、已知 Token 总量、未知请求数与主用模型。
   *
   * @param owner 所属账号标识
   * @param start 起始时刻（含，可空）
   * @param end 截止时刻（不含）
   * @return 模型用量汇总行
   */
  @Select(
      MODEL_REQUESTS_CTE
          + """
          , usage_by_request AS (
              SELECT NULLIF(mc.binding #>> '{model,name}', '') AS model_name,
                  CASE WHEN mc.settled THEN mc.input_tokens::bigint + mc.charged_output END AS known_tokens,
                  mc.created_at
              FROM model_requests mc
              JOIN agent_conversations c
                ON c.id = mc.conversation_id AND c.owner_id = mc.owner_id
              UNION ALL
              SELECT NULLIF(l.model_name, ''), l.known_tokens, l.created_at
              FROM agent_local_model_calls l
              WHERE l.owner_id = #{owner}
                AND l.created_at >= COALESCE(CAST(#{start} AS timestamptz), '-infinity'::timestamptz)
                AND l.created_at < #{end}
          ),
          models AS (
              SELECT model_name,
                  COUNT(*) AS requests,
                  SUM(known_tokens) AS tokens,
                  MIN(created_at) AS first_request_at,
                  COUNT(*) FILTER (WHERE known_tokens IS NULL) AS unknown
              FROM usage_by_request
              GROUP BY model_name
          )
          SELECT COALESCE(SUM(requests),0) AS model_requests,
              CASE WHEN COUNT(*)=0 THEN 0 ELSE SUM(tokens) END AS known_tokens,
              COALESCE(SUM(unknown),0) AS unknown_requests,
              (SELECT model_name FROM models WHERE model_name IS NOT NULL
               ORDER BY requests DESC, model_name COLLATE "C" LIMIT 1) AS top_model,
              MIN(first_request_at) AS first_request_at
          FROM models
          """)
  ModelUsageRow models(
      @Param("owner") String owner, @Param("start") Instant start, @Param("end") Instant end);

  /**
   * 查询窗口内按最近活跃倒序的去重对话切片与窗口去重总数。
   *
   * @param owner 所属账号标识
   * @param start 起始时刻（含）
   * @param end 截止时刻（不含）
   * @param limit 最大返回行数
   * @return 窗口切片及总数行
   */
  @Select(
      CONVERSATION_ACTIVITY_CTE
          + """
      , objects AS MATERIALIZED (
          SELECT id, MAX(title) AS title, MAX(occurred_at) AS recent
          FROM conversation_activity
          GROUP BY id
      ), page AS MATERIALIZED (
          SELECT id, title, recent FROM objects
          ORDER BY recent DESC, id COLLATE "C"
          LIMIT #{limit}
      )
      SELECT p.id, p.title, p.recent, totals.total
      FROM (SELECT COUNT(*) AS total FROM objects) totals
      LEFT JOIN page p ON TRUE
      ORDER BY p.recent DESC, p.id COLLATE "C"
      """)
  List<ConversationActivityRow> items(
      @Param("owner") String owner,
      @Param("start") Instant start,
      @Param("end") Instant end,
      @Param("limit") int limit);

  /**
   * 每日活跃对话计数行。
   *
   * @param date 自然日（末尾合计行时为空）
   * @param activeConversations 去重活跃对话数
   */
  record DailyCountRow(LocalDate date, long activeConversations) {}

  /**
   * 模型请求用量统计行。
   *
   * @param modelRequests 模型请求总数
   * @param knownTokens 已知 Token 总量
   * @param unknownRequests 未知 Token 请求数
   * @param topModel 调用次数最多模型名
   * @param firstRequestAt 区间内最早请求时间，无请求时为空
   */
  record ModelUsageRow(
      long modelRequests,
      Long knownTokens,
      long unknownRequests,
      String topModel,
      Instant firstRequestAt) {}

  /**
   * 对话活动窗口投影行。
   *
   * @param id 对话标识
   * @param title 对话标题
   * @param recent 最近活跃时刻
   * @param total 窗口内去重对话总数
   */
  record ConversationActivityRow(String id, String title, Instant recent, long total) {}
}
