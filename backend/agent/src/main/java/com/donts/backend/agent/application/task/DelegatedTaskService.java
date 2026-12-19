package com.donts.backend.agent.application.task;

import com.donts.backend.agent.application.task.dto.DelegatedTaskDetailView;
import com.donts.backend.agent.application.task.dto.DelegatedTaskView;
import com.donts.backend.agent.application.task.port.DelegatedTaskStore;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;

/**
 * 派生子任务详情读取与运行中单停应用服务，隔离接口层与持久化存储端口。
 */
@Service
@RequiredArgsConstructor
public class DelegatedTaskService {
  /** 派生子任务持久化端口。 */
  private final DelegatedTaskStore delegatedTasks;

  /**
   * 按需读取指定派生子任务的背景、增量步骤、材料与产出正文。
   *
   * @param ownerId 可信账号标识
   * @param taskId 父任务标识
   * @param childId 派生子任务标识
   * @param afterStep 仅返回大于该步号的增量步骤
   * @return 子任务详情视图
   */
  public DelegatedTaskDetailView detail(
      String ownerId, String taskId, String childId, int afterStep) {
    return delegatedTasks.detail(ownerId, taskId, childId, afterStep);
  }

  /**
   * 单独停止正在运行的指定派生子任务。
   *
   * @param ownerId 可信账号标识
   * @param taskId 父任务标识
   * @param childId 派生子任务标识
   * @return 最新子任务摘要
   */
  public DelegatedTaskView cancel(String ownerId, String taskId, String childId) {
    return delegatedTasks.cancel(ownerId, taskId, childId);
  }
}
