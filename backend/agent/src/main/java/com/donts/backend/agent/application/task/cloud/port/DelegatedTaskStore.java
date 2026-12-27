package com.donts.backend.agent.application.task.cloud.port;

import com.donts.backend.agent.application.task.cloud.dto.DelegatedTaskDetailView;
import com.donts.backend.agent.application.task.dto.DelegatedTaskOutcome;
import com.donts.backend.agent.application.task.dto.DelegatedTaskView;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.DelegatedTaskRuntime;

/**
 * 父任务租约内的派生子任务准入、轨迹落库、终态提交、按需详情读取与单停取消存储端口。
 */
public interface DelegatedTaskStore extends DelegatedTaskRuntime {
  /**
   * 记录一条异常或取消步骤并推进轨迹版本。
   *
   * @param lease 当前父运行可信租约
   * @param childId 派生子任务标识
   * @param status 步骤状态编码（failed 或 cancelled）
   * @param title 异常步骤标题
   * @param detailSummary 面向用户的中文原因说明
   * @param diagnostic 脱敏技术诊断行，可为空
   */
  void recordErrorStep(
      RunLease lease,
      String childId,
      String status,
      String title,
      String detailSummary,
      String diagnostic);

  /**
   * 仅传状态与摘要的便捷终态提交入口。
   *
   * @param lease 当前父运行可信租约
   * @param id 派生子任务标识
   * @param status 终态编码
   * @param summary 有界摘要，可为空
   * @return 落库后的最新子任务摘要视图
   */
  default DelegatedTaskView finish(RunLease lease, String id, String status, String summary) {
    DelegatedTaskOutcome outcome =
        DelegatedTaskOutcome.builder().status(status).summary(summary).build();
    return finish(lease, id, outcome);
  }

  /**
   * 按可信账号归属按需读取指定子任务的背景、完整正文、增量轨迹与关联材料。
   *
   * @param ownerId 可信账号标识
   * @param taskId 父任务标识
   * @param childId 派生子任务标识
   * @param afterStep 仅返回 stepNo 大于该值的增量步骤（必须大于等于 0）
   * @return 完整详情视图
   */
  DelegatedTaskDetailView detail(String ownerId, String taskId, String childId, int afterStep);

  /**
   * 按可信账号归属单独停止运行中的指定子任务；已终态时幂等返回当前视图。
   *
   * @param ownerId 可信账号标识
   * @param taskId 父任务标识
   * @param childId 派生子任务标识
   * @return 停止后或已终态的子任务摘要视图
   */
  DelegatedTaskView cancel(String ownerId, String taskId, String childId);
}
