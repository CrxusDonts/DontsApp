package com.donts.backend.agent.application.task.cloud;

import com.donts.backend.agent.application.task.cloud.dto.DelegatedTaskDetailView;
import com.donts.backend.agent.application.task.cloud.port.DelegatedInstructions;
import com.donts.backend.agent.application.task.cloud.port.DelegatedTaskStore;
import com.donts.backend.agent.application.task.dto.DelegatedTaskView;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.validation.UuidValidator;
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

  /** 官方 Durable Job 的追加指令入口。 */
  private final DelegatedInstructions instructions;

  /** 只向正在执行的同一分工追加。业务层先校验不可变幂等键和正文范围。 */
  public DelegatedTaskView steer(
      String ownerId, String taskId, String childId, String operationId, String content) {
    if (content == null
        || content.isBlank()
        || content.codePointCount(0, content.length()) > 4096
        || content
            .codePoints()
            .anyMatch(
                c -> c == 0 || c >= Character.MIN_SURROGATE && c <= Character.MAX_SURROGATE)) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    return instructions.steer(
        ownerId,
        UuidValidator.requireCanonical(taskId),
        UuidValidator.requireCanonical(childId),
        UuidValidator.requireCanonical(operationId),
        content);
  }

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
