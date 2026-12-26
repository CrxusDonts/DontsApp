package com.donts.backend.agent.application.model.port;

import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.model.dto.ModelProfileView;
import com.donts.backend.agent.application.model.dto.ModelRequestBinding;
import com.donts.backend.agent.application.model.dto.ModelTokenUsage;
import com.donts.backend.agent.application.task.dto.RunLease;
import java.util.Optional;

/**
 * 任务执行引擎与模型选择器之间的请求绑定、私有上下文隔离与用量结算应用端口。
 */
public interface TaskModelRequestPort {
  /**
   * 判断当前会话选中的模型是否显式声明支持图片输入。
   *
   * @param lease 当前运行租约
   * @return 支持图片输入返回 {@code true}
   */
  boolean supportsVision(RunLease lease);

  /**
   * 只读查询当前会话选定模型的最新配置视图（模型名与上下文窗口选项）。
   *
   * @param lease 当前运行租约
   * @return 生效模型配置视图，缺失时为空
   */
  Optional<ModelProfileView> currentProfile(RunLease lease);

  /**
   * 只读查询当前运行在派发时刻生效的模型参数覆盖选项。
   *
   * @param lease 当前运行租约
   * @return 模型执行选项，未选择模型或租约无效时为空
   */
  Optional<ModelExecutionOptions> currentEffectiveOptions(RunLease lease);

  /**
   * 在事务内固定主模型请求绑定与预算预留。
   *
   * @param lease 当前运行租约
   * @param requestId 幂等模型请求标识
   * @param hasImages 本次请求上下文是否包含图像或二进制块
   * @return 模型请求绑定结果
   */
  ModelRequestBinding beginRequest(RunLease lease, String requestId, boolean hasImages);

  /**
   * 绑定派生/子模型请求并沿用父预算，不改写父模型在途投影。
   *
   * @param lease 当前运行租约
   * @param requestId 幂等模型请求标识
   * @return 模型请求绑定结果
   */
  ModelRequestBinding beginDelegatedRequest(RunLease lease, String requestId);

  /**
   * 请求完成、失败或取消时清除仍匹配该请求的在途投影。
   *
   * @param lease 当前运行租约
   * @param requestId 模型请求标识
   */
  void endRequest(RunLease lease, String requestId);

  /**
   * 按可信且完整的模型用量结算主模型请求。
   *
   * @param lease 当前运行租约
   * @param requestId 模型请求标识
   * @param usage 模型用量统计
   */
  void settle(RunLease lease, String requestId, ModelTokenUsage usage);

  /**
   * 结算子任务或压缩等派生模型调用的真实用量。
   *
   * @param lease 当前运行租约
   * @param requestId 模型请求标识
   * @param usage 模型用量统计
   */
  void settleDelegated(RunLease lease, String requestId, ModelTokenUsage usage);

  /**
   * 判断私有推理块或提供方响应标识是否可证明来自当前不可变模型版本。
   *
   * @param lease 当前运行租约
   * @param binding 当前模型请求绑定
   * @param kind 上下文类别
   * @param value 上下文原始值
   * @return 校验通过返回 {@code true}
   */
  boolean allowsPrivateContext(
      RunLease lease, ModelRequestBinding binding, String kind, Object value);

  /**
   * 在租约有效时登记私有上下文来源的不可逆摘要指纹。
   *
   * @param lease 当前运行租约
   * @param binding 当前模型请求绑定
   * @param kind 上下文类别
   * @param value 上下文原始值
   */
  void rememberPrivateContext(
      RunLease lease, ModelRequestBinding binding, String kind, Object value);
}
