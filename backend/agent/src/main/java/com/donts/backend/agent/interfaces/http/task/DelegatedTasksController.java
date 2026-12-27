package com.donts.backend.agent.interfaces.http.task;

import com.donts.backend.agent.application.task.cloud.DelegatedTaskService;
import com.donts.backend.agent.application.task.cloud.dto.DelegatedTaskDetailView;
import com.donts.backend.agent.application.task.dto.DelegatedTaskView;
import com.donts.backend.agent.interfaces.http.task.dto.SteerDelegatedTaskRequest;
import com.donts.backend.common.dto.ApiResponse;
import com.donts.backend.identity.api.ExecutionIdentity;
import lombok.RequiredArgsConstructor;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

/**
 * 派生子任务按需详情拉取与运行中单停的公开 HTTP 入口；所有操作按可信会话身份校验账号归属。
 */
@RestController
@RequestMapping("/api/v1/agent/tasks/{id}/delegated")
@RequiredArgsConstructor
public class DelegatedTasksController {
  /** 派生子任务详情查询与单停应用服务。 */
  private final DelegatedTaskService delegatedTasks;

  /**
   * 当前设备的可信身份入口，不采信客户端或模型声明。
   */
  private final ExecutionIdentity identity;

  /** 向原分工追加用户指令。已停止或已结束的任务不再创建新回合。 */
  @PostMapping("/{childId}/steer")
  public ApiResponse<DelegatedTaskView> steer(
      @PathVariable String id,
      @PathVariable String childId,
      @RequestBody SteerDelegatedTaskRequest request) {
    String ownerId = identity.capture().ownerId();
    return ApiResponse.success(
        delegatedTasks.steer(ownerId, id, childId, request.operationId(), request.content()));
  }

  /**
   * 按需读取本人指定子任务的传入背景、增量轨迹步骤、关联冻结材料与完整产出正文。
   *
   * @param id 父任务标识
   * @param childId 派生子任务 UUID 标识
   * @param afterStep 仅返回 stepNo 大于该值的增量步骤，默认 0 返回全部
   * @return 包含详情与增量步骤的统一响应
   */
  @GetMapping("/{childId}")
  public ApiResponse<DelegatedTaskDetailView> detail(
      @PathVariable String id,
      @PathVariable String childId,
      @RequestParam(defaultValue = "0") int afterStep) {
    String ownerId = identity.capture().ownerId();
    DelegatedTaskDetailView detail = delegatedTasks.detail(ownerId, id, childId, afterStep);
    return ApiResponse.success(detail);
  }

  /**
   * 单独停止正在运行的指定子任务；若已处于终态则幂等返回当前子任务摘要。
   *
   * @param id 父任务标识
   * @param childId 派生子任务 UUID 标识
   * @return 停止后或已终态的子任务轻量摘要
   */
  @PostMapping("/{childId}/cancel")
  public ApiResponse<DelegatedTaskView> cancel(
      @PathVariable String id, @PathVariable String childId) {
    String ownerId = identity.capture().ownerId();
    DelegatedTaskView view = delegatedTasks.cancel(ownerId, id, childId);
    return ApiResponse.success(view);
  }
}
