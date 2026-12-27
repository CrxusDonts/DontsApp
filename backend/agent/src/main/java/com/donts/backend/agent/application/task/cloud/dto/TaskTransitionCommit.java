package com.donts.backend.agent.application.task.cloud.dto;

import com.donts.backend.agent.domain.task.cloud.model.TaskEventIntent;

/**
 * 任务 CAS 状态迁移持久提交结果（供应用层发布上下文占用事件与队列唤醒）。
 *
 * @param view     提交后的任务公开视图
 * @param intent   需要推送的会话事件意图
 * @param blocker  可选阻塞编码
 * @param requeue  提交后是否需要唤醒队列调度器
 * @param terminal 任务是否进入终态（需要补充实时上下文占用）
 */
public record TaskTransitionCommit(
    TaskView view, TaskEventIntent intent, String blocker, boolean requeue, boolean terminal) {}
