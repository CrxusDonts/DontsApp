package com.donts.backend.agent.application.task.cloud.dto;

import com.donts.backend.agent.domain.task.cloud.model.TaskEventIntent;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import lombok.Builder;

/**
 * 任务执行结束提交核心数据库变更后的结果（供应用层协同外部动作入队、事件追加、标题生成与队列唤醒）。
 *
 * @param skipped           租约已失活时为 true，应用层应直接跳过后续副作用
 * @param view              更新后的任务公开视图
 * @param nextStatus        更新后的任务状态
 * @param nextGoalRevision  更新后的目标修订号
 * @param nextGoal          更新后的目标正文
 * @param nextAnswer        更新后的最终答复
 * @param nextSessionDigest 更新后的设备会话摘要
 * @param eventIntent       过渡事件意图
 * @param blocker           可选阻塞编码
 * @param requeue           是否需要唤醒队列继续调度
 */
@Builder
public record TaskFinishCommit(
    boolean skipped,
    TaskView view,
    TaskStatus nextStatus,
    long nextGoalRevision,
    String nextGoal,
    String nextAnswer,
    String nextSessionDigest,
    TaskEventIntent eventIntent,
    String blocker,
    boolean requeue) {}
