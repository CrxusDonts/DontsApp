package com.donts.backend.agent.infrastructure.persistence.task;

import com.donts.backend.agent.application.task.cloud.dto.TaskRunBinding;
import com.donts.backend.agent.application.task.dto.BackgroundCompletion.Outcome;
import java.util.List;
import org.apache.ibatis.annotations.Insert;
import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Select;
import org.apache.ibatis.annotations.Update;

/** 业务归属与已交接分工的证据。唤醒受理、排队与重试由 Durable 负责。 */
@Mapper
public interface TaskWakeMapper {
  /** 仅同一授权周期内可自行继续的父任务允许分工继续执行和唤醒。 */
  String ELIGIBLE_PARENT = "t.status IN ('queued','running','waiting_confirmation','completed')";

  /** 归属当前任务和预算周期的分工。 */
  String SAME_BUDGET =
      """
      FROM agent_delegated_tasks d
      JOIN agent_tasks t ON t.id=d.parent_task_id AND t.owner_id=d.owner_id
      JOIN agent_runs r ON r.id=d.run_id AND r.task_id=t.id AND r.budget_epoch=t.budget_epoch
      WHERE t.owner_id=#{owner} AND t.id=#{task} AND d.dispatch_id IS NOT NULL
        AND t.superseded_by_task_id IS NULL AND
      """
          + ELIGIBLE_PARENT;

  /** 取消和唤醒共用同一组授权、目标和预算条件。 */
  String CURRENT_WORK =
      SAME_BUDGET
          + " AND t.goal_revision=d.goal_revision AND t.session_digest=d.dispatch_session_digest";

  /** 空 wakeId 查询尚未接续的分工；指定标识仅重读上次原子接纳的结果。 */
  @Select(
      "SELECT d.id AS child_id,d.goal,d.status,d.summary,d.truncated "
          + CURRENT_WORK
          + " AND d.wake_id IS NOT DISTINCT FROM CAST(#{wake} AS varchar) ORDER BY d.ordinal")
  List<Outcome> outcomes(String owner, String task, String wake);

  /** 用户在接续中明确修改目标后，同一框架回合仍需继续，上一修订的证据应当失效。 */
  @Select(
      "SELECT EXISTS(SELECT 1 "
          + SAME_BUDGET
          + " AND d.wake_id=#{wake} AND t.goal_revision=#{revision} AND d.goal_revision<t.goal_revision)")
  boolean revised(String owner, String task, String wake, long revision);

  /** 无用户输入，沿用原答复完成时间和原任务归属。 */
  @Insert(
      """
      INSERT INTO agent_conversation_messages
          (id,conversation_id,owner_id,role,kind,content,linked_task_id,created_at)
      SELECT #{wakeId},t.conversation_id,t.owner_id,'assistant','background_reply',t.answer,t.id,
          COALESCE((SELECT MAX(r.updated_at) FROM agent_runs r
                    WHERE r.task_id=t.id AND r.fencing=t.fence),t.updated_at)
      FROM agent_tasks t WHERE t.id=#{taskId} AND t.owner_id=#{ownerId}
        AND t.conversation_id=#{conversationId} AND t.status='completed' AND t.answer IS NOT NULL
        AND t.answer<>''
      """)
  void archive(TaskRunBinding binding);

  @Update(
      """
      <script>
      UPDATE agent_delegated_tasks SET wake_id=#{binding.wakeId}
      WHERE owner_id=#{binding.ownerId} AND parent_task_id=#{binding.taskId}
        AND goal_revision=#{binding.wakeGoalRevision} AND wake_id IS NULL AND status!='running'
        AND id IN <foreach collection="items" item="item" open="(" separator="," close=")">#{item.childId}</foreach>
      </script>
      """)
  int consume(TaskRunBinding binding, List<Outcome> items);
}
