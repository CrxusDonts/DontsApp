package com.donts.backend.agent.infrastructure.persistence.task;

import com.donts.backend.agent.application.task.dto.ExecutionBudgetRemaining;
import com.donts.backend.agent.application.task.dto.RunLease;
import org.apache.ibatis.annotations.Insert;
import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Options;
import org.apache.ibatis.annotations.Param;
import org.apache.ibatis.annotations.Select;
import org.apache.ibatis.annotations.Update;

/**
 * 任务活跃时间、模型请求、输出 token 及工具调用预算预留与结算的专属 MyBatis Mapper。
 */
@Mapper
public interface TaskBudgetMapper {
  /**
   * 外层 t 为授权任务。主运行沿用已结算时长（含外部操作预留），活跃运行最多计到有效执行权结束。
   * 后台分工从首次模型预留开始计时，同期并行区间先并集，再扣除主运行已覆盖的部分。
   * 没有任何 Agent 执行的排队、待批、交接时间不产生消耗。
   */
  String ACTIVE_BY_EPOCH =
      """
      SELECT r.budget_epoch,r.charged + COALESCE((
        SELECT SUM(EXTRACT(EPOCH FROM (upper(span)-lower(span)))*1000)
        FROM unnest((
          SELECT range_agg(tstzrange(m.first_call,
            GREATEST(m.first_call,LEAST(d.finished_at,statement_timestamp(),
      """
          + BackgroundJobMapper.DEADLINE
          + """
            ))))
          FROM (
            SELECT c.delegated_child_id,MIN(c.created_at) AS first_call
            FROM agent_model_calls c
            WHERE c.task_id=t.id AND c.budget_epoch=r.budget_epoch
              AND c.delegated_child_id IS NOT NULL AND c.reserved_output IS NOT NULL
            GROUP BY c.delegated_child_id
          ) m JOIN agent_delegated_tasks d ON d.id=m.delegated_child_id
            AND d.parent_task_id=t.id AND d.owner_id=t.owner_id
        ) - r.covered) AS extra(span)
      ),0)::bigint AS active_millis
      FROM (
        SELECT a.budget_epoch,
          SUM(GREATEST(a.active_millis,EXTRACT(EPOCH FROM (a.end_at-a.started_at))*1000))::bigint AS charged,
          range_agg(tstzrange(a.started_at,GREATEST(a.started_at,a.end_at))) AS covered
        FROM (
          SELECT b.budget_epoch,b.active_millis,b.started_at,
            CASE WHEN b.status='running' AND b.fencing=t.fence
              THEN LEAST(statement_timestamp(),b.lease_until)
              ELSE LEAST(b.updated_at,b.started_at + b.active_millis * interval '1 millisecond')
            END AS end_at
          FROM agent_runs b WHERE b.task_id=t.id
        ) a GROUP BY a.budget_epoch
      ) r
      """;

  /** 当前预算轮次的同一读数供守护通道、模型、工具、沙箱和外部操作使用。 */
  String CURRENT_ACTIVE =
      "COALESCE((SELECT active_millis FROM ("
          + ACTIVE_BY_EPOCH
          + ") usage WHERE usage.budget_epoch=t.budget_epoch),0)";

  /** 即使原主运行已结束，分工也只能在原任务的同一预算轮次中预留。 */
  String RESERVE_RUN =
      " FROM agent_tasks t WHERE agent_runs.id=#{run} AND t.id=agent_runs.task_id"
          + " AND t.budget_epoch=agent_runs.budget_epoch AND ";

  @Select(
      "SELECT GREATEST(0,#{maxActiveMillis}-"
          + CURRENT_ACTIVE
          + ") AS"
          + " active_millis, GREATEST(0,#{maxModelRequests}-COALESCE((SELECT SUM(r.model_requests)"
          + " FROM agent_runs r WHERE r.task_id=t.id AND"
          + " r.budget_epoch=t.budget_epoch),0))::integer AS model_requests FROM agent_tasks t"
          + " WHERE t.id=#{task} AND t.owner_id=#{owner}")
  ExecutionBudgetRemaining remaining(
      @Param("owner") String owner,
      @Param("task") String task,
      @Param("maxActiveMillis") long maxActiveMillis,
      @Param("maxModelRequests") int maxModelRequests);

  @Select(
      """
      SELECT owner_id,task_id,run_id,delegated_child_id AS child_id,
             reserved_output,charged_output,input_tokens,cached_tokens,settled
      FROM agent_model_calls WHERE request_id=#{operation} AND reserved_output IS NOT NULL
      """)
  ModelReservationRow modelReservation(String operation);

  @Select(
      "SELECT COALESCE(SUM(charged_output),0) FROM agent_model_calls WHERE task_id=#{task} AND"
          + " budget_epoch=#{epoch} AND reserved_output IS NOT NULL")
  long outputUsed(String task, int epoch);

  @Select(
      """
      SELECT count(*) FROM agent_model_calls WHERE task_id=#{lease.taskId} AND owner_id=#{lease.ownerId}
          AND delegated_child_id=#{lease.childId} AND reserved_output IS NOT NULL
      """)
  int readerRequests(@Param("lease") RunLease lease);

  @Insert(
      """
      INSERT INTO agent_model_calls(request_id,owner_id,task_id,run_id,budget_epoch,reserved_output,charged_output,delegated_child_id)
      VALUES(#{operation},#{lease.ownerId},#{lease.taskId},#{lease.runId},#{epoch},#{output},#{output},#{lease.childId})
      ON CONFLICT (request_id) DO UPDATE
      SET budget_epoch=EXCLUDED.budget_epoch,
          delegated_child_id=EXCLUDED.delegated_child_id,
          reserved_output=EXCLUDED.reserved_output,
          charged_output=EXCLUDED.charged_output
      WHERE agent_model_calls.owner_id=EXCLUDED.owner_id
        AND agent_model_calls.task_id=EXCLUDED.task_id
        AND agent_model_calls.run_id=EXCLUDED.run_id
        AND agent_model_calls.reserved_output IS NULL
      """)
  int insertModelReservation(
      @Param("lease") RunLease lease,
      @Param("operation") String operation,
      @Param("epoch") int epoch,
      @Param("output") int output);

  @Update(
      "UPDATE agent_model_calls SET"
          + " charged_output=#{output},input_tokens=#{input},cached_tokens=#{cached},settled=true"
          + " WHERE request_id=#{operation} AND owner_id=#{lease.ownerId} AND"
          + " task_id=#{lease.taskId} AND run_id=#{lease.runId} AND delegated_child_id IS NOT"
          + " DISTINCT FROM #{lease.childId} AND reserved_output IS NOT NULL AND NOT settled")
  int settleModel(
      @Param("lease") RunLease lease,
      @Param("operation") String operation,
      @Param("input") int input,
      @Param("output") int output,
      @Param("cached") int cached);

  @Update(
      "UPDATE agent_runs SET model_requests=model_requests+1"
          + RESERVE_RUN
          + "(SELECT"
          + " COALESCE(SUM(pr.model_requests),0) FROM agent_runs pr WHERE"
          + " pr.task_id=agent_runs.task_id AND"
          + " pr.budget_epoch=agent_runs.budget_epoch)<#{maxModelRequests} AND "
          + CURRENT_ACTIVE
          + "<#{maxActiveMillis}")
  int reserveModelRun(
      @Param("run") String run,
      @Param("maxModelRequests") int maxModelRequests,
      @Param("maxActiveMillis") long maxActiveMillis);

  @Insert(
      "INSERT INTO"
          + " agent_tool_calls(id,task_id,owner_id,run_id,goal_revision,call_kind,call_id,tool_name,input_hash,charged)"
          + " VALUES(#{id},#{lease.taskId},#{lease.ownerId},#{lease.runId},#{lease.goalRevision},'tool_attempt',#{call},#{tool},#{hash},#{charged})")
  void insertToolAttempt(
      @Param("lease") RunLease lease,
      @Param("id") String id,
      @Param("call") String call,
      @Param("tool") String tool,
      @Param("hash") String hash,
      @Param("charged") boolean charged);

  @Update(
      "UPDATE agent_runs SET tool_calls=tool_calls+1"
          + RESERVE_RUN
          + "(SELECT"
          + " COALESCE(SUM(pr.tool_calls),0) FROM agent_runs pr WHERE pr.task_id=agent_runs.task_id"
          + " AND pr.budget_epoch=agent_runs.budget_epoch)<#{maxToolCalls} AND "
          + CURRENT_ACTIVE
          + "<#{maxActiveMillis}")
  int reserveToolRun(
      @Param("run") String run,
      @Param("maxToolCalls") int maxToolCalls,
      @Param("maxActiveMillis") long maxActiveMillis);

  @Update("UPDATE agent_tasks SET current_action=#{action},updated_at=now() WHERE id=#{task}")
  void setActivity(String task, String action);

  @Options(useCache = false, flushCache = Options.FlushCachePolicy.TRUE)
  @Select(
      """
      SELECT
        COUNT(*)::integer AS settled_requests,
        COALESCE(SUM(r.input_tokens), 0)::bigint AS input_tokens,
        COALESCE(SUM(COALESCE(r.cached_tokens, 0)), 0)::bigint AS cached_tokens,
        (
          SELECT r2.input_tokens::bigint
          FROM agent_model_calls r2
          JOIN agent_tasks t2 ON t2.id = r2.task_id
          WHERE t2.owner_id = #{owner} AND t2.conversation_id = #{conversation}
            AND r2.reserved_output IS NOT NULL
            AND r2.settled = true AND r2.input_tokens IS NOT NULL AND r2.input_tokens > 0
          ORDER BY (CASE WHEN r2.binding IS NOT NULL THEN r2.created_at END) DESC NULLS LAST,
                   r2.created_at DESC, r2.request_id DESC
          LIMIT 1
        ) AS latest_input_tokens,
        (
          SELECT COALESCE(r2.cached_tokens, 0)::bigint
          FROM agent_model_calls r2
          JOIN agent_tasks t2 ON t2.id = r2.task_id
          WHERE t2.owner_id = #{owner} AND t2.conversation_id = #{conversation}
            AND r2.reserved_output IS NOT NULL
            AND r2.settled = true AND r2.input_tokens IS NOT NULL AND r2.input_tokens > 0
          ORDER BY (CASE WHEN r2.binding IS NOT NULL THEN r2.created_at END) DESC NULLS LAST,
                   r2.created_at DESC, r2.request_id DESC
          LIMIT 1
        ) AS latest_cached_tokens
      FROM agent_model_calls r
      JOIN agent_tasks t ON t.id = r.task_id
      WHERE t.owner_id = #{owner}
        AND t.conversation_id = #{conversation}
        AND r.reserved_output IS NOT NULL
        AND r.settled = true
        AND r.input_tokens IS NOT NULL
        AND r.input_tokens > 0
      """)
  PromptCacheUsageRow promptCacheUsage(
      @Param("owner") String owner, @Param("conversation") String conversation);
}
