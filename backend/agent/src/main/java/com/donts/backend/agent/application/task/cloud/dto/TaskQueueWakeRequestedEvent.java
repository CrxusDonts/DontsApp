package com.donts.backend.agent.application.task.cloud.dto;

/**
 * 事务提交后请求唤醒本进程任务调度器检查排队任务的领域事件。
 */
public record TaskQueueWakeRequestedEvent() {}
