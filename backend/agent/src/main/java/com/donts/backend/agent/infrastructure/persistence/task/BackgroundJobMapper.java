package com.donts.backend.agent.infrastructure.persistence.task;

import java.util.List;
import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Param;
import org.apache.ibatis.annotations.Select;
import org.apache.ibatis.annotations.Update;

/** 仅承载业务与框架间的交接凭据。租约、命令去重和调度由 AgentScope 保存。 */
@Mapper
public interface BackgroundJobMapper {
  /** 每页处理的待交接行数。逐页推进，失败的交接不会挡住其他会话。 */
  int PAGE_SIZE = 48;

  /** 按原预算期冻结的请求超时限制分工总时长。执行与计量共用同一绝对截止时间。 */
  String DEADLINE =
      """
      d.started_at + interval '1 second' * LEAST(600, GREATEST(300, 2 *
        (t.attributes->'executionPolicies'->(r.budget_epoch::text)
          ->'initialOptions'->>'requestTimeoutSeconds')::integer))
      """;

  /** 通过创建子任务的运行锁定预算周期，不要求父运行仍在执行。 */
  String BINDING =
      """
      SELECT d.owner_id,t.conversation_id,d.parent_task_id AS task_id,d.id AS child_id,d.run_id,
             r.fencing,d.goal_revision,d.dispatch_session_digest AS session_digest,r.budget_epoch,
             t.wake_id AS parent_wake_id,
             (t.goal_revision=d.goal_revision AND t.budget_epoch=r.budget_epoch
               AND t.session_digest=d.dispatch_session_digest AND t.superseded_by_task_id IS NULL
               AND t.attributes->'executionPolicies'->(r.budget_epoch::text)
                   ->'initialOptions'->>'requestTimeoutSeconds' IS NOT NULL
               AND
      """
          + TaskWakeMapper.ELIGIBLE_PARENT
          + ") AS eligible, d.status,d.dispatch_id,d.durable_job_id AS job_id,d.trace_parent,"
          + DEADLINE
          + """
                 AS deadline
          FROM agent_delegated_tasks d
          JOIN agent_tasks t ON t.owner_id=d.owner_id AND t.id=d.parent_task_id
          JOIN agent_runs r ON r.id=d.run_id AND r.task_id=d.parent_task_id
          WHERE d.dispatch_id IS NOT NULL
          """;

  @Select(BINDING + " AND d.owner_id=#{owner} AND d.parent_task_id=#{task} AND d.id=#{child}")
  BackgroundJobRow owned(
      @Param("owner") String owner, @Param("task") String task, @Param("child") String child);

  @Select(
      """
      SELECT EXISTS(SELECT 1 FROM agent_tasks
        WHERE owner_id=#{owner} AND id=#{task} AND conversation_id=#{conversation})
      """)
  boolean owns(
      @Param("owner") String owner,
      @Param("conversation") String conversation,
      @Param("task") String task);

  /** 父任务可能在官方受理回执返回前受阻。首次绑定时补交停止请求，重放不重新打开已完成的停止。 */
  @Update(
      """
      UPDATE agent_delegated_tasks d SET durable_job_id=#{job},
        cancel_pending=d.cancel_pending OR (d.durable_job_id IS NULL AND d.status='cancelled')
      FROM agent_tasks t
      WHERE d.owner_id=#{owner} AND d.parent_task_id=#{task} AND d.id=#{child}
        AND d.dispatch_id IS NOT NULL AND (d.durable_job_id IS NULL OR d.durable_job_id=#{job})
        AND t.owner_id=d.owner_id AND t.id=d.parent_task_id AND t.conversation_id=#{conversation}
      """)
  int accept(
      @Param("owner") String owner,
      @Param("conversation") String conversation,
      @Param("task") String task,
      @Param("child") String child,
      @Param("job") String job);

  @Select(
      BINDING
          + """
           AND d.status='running' AND d.durable_job_id IS NULL AND d.dispatch_id>#{after}
           ORDER BY d.dispatch_id,d.id LIMIT
          """
          + PAGE_SIZE)
  List<BackgroundJobRow> pending(String after);

  /** 仅在宿主重启或读取回执提交失败时检查仍未完成的官方分工。 */
  @Select(
      BINDING
          + """
           AND d.status='running' AND d.durable_job_id IS NOT NULL AND d.id>#{after}
           ORDER BY d.id LIMIT
          """
          + PAGE_SIZE)
  List<BackgroundJobRow> confirmed(String after);

  @Select(
      DelegatedTaskMapper.COLUMNS
          + """
           WHERE owner_id=#{owner} AND parent_task_id=#{task} AND dispatch_id=#{batch}
           ORDER BY ordinal
          """)
  List<DelegatedTaskRow> batch(
      @Param("owner") String owner, @Param("task") String task, @Param("batch") String batch);

  @Select(BINDING + " AND d.cancel_pending AND d.id=#{child}")
  BackgroundJobRow stopping(String child);

  @Select(
      "SELECT id FROM agent_delegated_tasks WHERE cancel_pending AND id>#{after} ORDER BY id LIMIT "
          + PAGE_SIZE)
  List<String> pendingStops(String after);

  @Update(
      "UPDATE agent_delegated_tasks SET cancel_pending=false WHERE id=#{child} AND"
          + " durable_job_id=#{job}")
  void stopped(@Param("child") String child, @Param("job") String job);
}
