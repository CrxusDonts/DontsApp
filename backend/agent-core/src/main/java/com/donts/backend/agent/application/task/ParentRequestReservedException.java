package com.donts.backend.agent.application.task;

/**
 * 最后一次请求或完整输出额度已保留给父任务。子任务应停止，自动摘要可降级跳过。
 * 不能抛出整个父任务的预算耗尽异常，否则压缩中间件会连同父回答一起终止。
 */
public final class ParentRequestReservedException extends IllegalStateException {}
