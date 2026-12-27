package com.donts.backend.agent.infrastructure.persistence.task;

import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.identity.api.ExecutionIdentity;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import java.time.Instant;
import lombok.Builder;

/**
 * 从原分工、父任务和历史运行联查的后台执行归属。只有相同的设备、目标和预算周期才允许继续工作。
 *
 * @param ownerId 原任务账号
 * @param conversationId 原任务会话
 * @param taskId 原任务
 * @param childId 业务分工
 * @param runId 创建分工的运行，可能已结束
 * @param fencing 创建运行的隔离令牌
 * @param goalRevision 原目标修订
 * @param sessionDigest 原始设备会话摘要
 * @param budgetEpoch 原预算周期
 * @param parentWakeId 原任务当前正在进行或已结束的接续，首轮为空
 * @param eligible 父任务未撤销，修订、预算与设备尚未变化
 * @param status 分工状态
 * @param dispatchId 业务交接批次
 * @param jobId AgentScope 的执行标识
 * @param traceParent 可选 W3C 父跟踪上下文
 * @param deadline 原预算冻结的分工截止时刻，恢复时不重置
 */
@Builder
public record BackgroundJobRow(
    String ownerId,
    String conversationId,
    String taskId,
    String childId,
    String runId,
    long fencing,
    long goalRevision,
    String sessionDigest,
    int budgetEpoch,
    String parentWakeId,
    boolean eligible,
    String status,
    String dispatchId,
    String jobId,
    String traceParent,
    Instant deadline) {

  /** 仅此分工可用的只读租约，不能作为旧主运行写入。 */
  public RunLease lease() {
    return RunLease.builder()
        .ownerId(ownerId)
        .conversationId(conversationId)
        .taskId(taskId)
        .runId(runId)
        .sessionDigest(sessionDigest)
        .fencing(fencing)
        .goalRevision(goalRevision)
        .childId(childId)
        .build();
  }

  /** 只有仍在运行的只读分工可以领取模型和工具。 */
  public boolean active(ExecutionIdentity identity) {
    return TaskStatus.RUNNING.getCode().equals(status) && authorized(identity);
  }

  /** 已完成时仅允许重取原指令回执，不能再启动模型。 */
  public boolean acceptsSteerReceipt(ExecutionIdentity identity) {
    return (TaskStatus.RUNNING.getCode().equals(status)
            || DelegatedTaskSupport.SUCCEEDED.equals(status))
        && authorized(identity);
  }

  private boolean authorized(ExecutionIdentity identity) {
    return eligible && identity.isActive(new SessionReference(ownerId, sessionDigest));
  }

  @Override
  public String toString() {
    return "BackgroundJobRow[childId=" + childId + ", status=" + status + "]";
  }

  /** 防止自动生成的调试输出泄露设备摘要。 */
  public static class BackgroundJobRowBuilder {
    @Override
    public String toString() {
      return "BackgroundJobRowBuilder[redacted]";
    }
  }
}
