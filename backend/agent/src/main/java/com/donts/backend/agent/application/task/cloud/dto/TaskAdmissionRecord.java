package com.donts.backend.agent.application.task.cloud.dto;

import java.util.List;
import lombok.Builder;

/**
 * 已持久化任务准入快照记录（供应用层 {@code TaskAdmissionOrchestrator} 核对幂等指纹）。
 *
 * @param view                      任务公开视图
 * @param originalGoal              首次准入时的原始目标文本
 * @param expectedSelectionRevision 预期会话模型选择修订号
 * @param expectedApprovalMode      预期审批模式编码
 * @param workflowDigest            工作流输入摘要
 * @param contextIds                有序上下文来源标识列表
 */
@Builder
public record TaskAdmissionRecord(
    TaskView view,
    String originalGoal,
    Long expectedSelectionRevision,
    String expectedApprovalMode,
    String workflowDigest,
    List<String> contextIds) {
  public TaskAdmissionRecord {
    contextIds = contextIds == null ? List.of() : List.copyOf(contextIds);
  }
}
