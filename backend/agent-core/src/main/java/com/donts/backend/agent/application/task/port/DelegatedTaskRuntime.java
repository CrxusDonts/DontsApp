package com.donts.backend.agent.application.task.port;

import com.donts.backend.agent.application.task.dto.DelegatedTaskBatch;
import com.donts.backend.agent.application.task.dto.DelegatedTaskOutcome;
import com.donts.backend.agent.application.task.dto.DelegatedTaskStepView;
import com.donts.backend.agent.application.task.dto.DelegatedTaskView;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.delegation.DelegatedAssignment;
import java.util.List;
import java.util.Optional;

/** 与父运行绑定的子任务准入、轨迹及终态回执。 */
public interface DelegatedTaskRuntime {
  /**
   * 原子登记或幂等重放一批派生子任务。
   *
   * @param lease 当前父运行可信租约
   * @param callId 模型调用标识
   * @param assignments 本次委派的 1～3 项分工
   * @return 按调用顺序排列的子任务回执与新建标记
   */
  DelegatedTaskBatch start(RunLease lease, String callId, List<DelegatedAssignment> assignments);

  /**
   * 记录子任务进入新一轮模型迭代并更新轻量当前活动提示。
   *
   * @param lease 当前父运行可信租约
   * @param childId 派生子任务标识
   * @param iteration 当前已开始的迭代轮次（从 1 开始）
   * @param activity 当前活动提示，可为空
   */
  void recordIteration(RunLease lease, String childId, int iteration, String activity);

  /**
   * 在子任务运行中登记一条新步骤开始执行，并原子递增对应计数与轨迹版本。
   *
   * @param lease 当前父运行可信租约
   * @param childId 派生子任务标识
   * @param kind 步骤类别编码（tool_call 等）
   * @param title 步骤可读标题
   * @param detailSummary 脱敏单行摘要，可为空
   * @param inputJson 脱敏入参 JSON，可为空
   * @param activity 同步更新到子任务摘要的当前活动提示，可为空
   * @return 新创建的步骤视图；若子任务已离开运行态则返回 null
   */
  DelegatedTaskStepView recordStepStart(
      RunLease lease,
      String childId,
      String kind,
      String title,
      String detailSummary,
      String inputJson,
      String activity);

  /**
   * 结束一条运行中的子任务步骤，记录耗时、输出预览与关联材料并推进轨迹版本。
   *
   * @param lease 当前父运行可信租约
   * @param childId 派生子任务标识
   * @param stepId 步骤标识
   * @param status 步骤终态编码（completed、failed 或 cancelled）
   * @param detailSummary 可选覆盖摘要，为空时保留原值
   * @param outputPreview 脱敏输出预览，可为空
   * @param materialId 关联冻结材料 UUID，可为空
   * @param durationMs 步骤耗时（毫秒），可为空
   * @param nextActivity 下一步活动提示，可为空
   */
  void finishStep(
      RunLease lease,
      String childId,
      String stepId,
      String status,
      String detailSummary,
      String outputPreview,
      String materialId,
      Long durationMs,
      String nextActivity);

  /**
   * 在一段完整思考块结束后有界落库单条思考步骤并递增轨迹版本。
   *
   * @param lease 当前父运行可信租约
   * @param childId 派生子任务标识
   * @param title 思考步骤标题
   * @param detailSummary 单行摘要预览，可为空
   * @param thinkingText 有界脱敏的思考正文（上限 4KiB）
   * @param durationMs 思考阶段耗时（毫秒），可为空
   */
  void recordThinkingStep(
      RunLease lease,
      String childId,
      String title,
      String detailSummary,
      String thinkingText,
      Long durationMs);

  /**
   * 在父运行租约内提交子任务完整终态、诊断信息与截断元数据。
   *
   * @param lease 当前父运行可信租约
   * @param id 派生子任务标识
   * @param outcome 结构化终态载荷
   * @return 落库后的最新子任务摘要视图
   */
  DelegatedTaskView finish(RunLease lease, String id, DelegatedTaskOutcome outcome);

  /**
   * 在当前租约范围内读取指定子任务的最新摘要视图（用于单停并发竞争时获取权威状态）。
   *
   * @param lease 当前父运行可信租约
   * @param id 派生子任务标识
   * @return 当前子任务摘要，不存在时为空
   */
  Optional<DelegatedTaskView> findCurrent(RunLease lease, String id);

  /**
   * 查询指定子任务记录的超长结果只读引用标识（供重放回传父模型）。
   *
   * @param lease 当前父运行可信租约
   * @param id 派生子任务标识
   * @return 超长结果引用 UUID，未溢出时为空
   */
  Optional<String> fullResultRef(RunLease lease, String id);

  /** 父任务与子流失联时收束未完成状态。持久化宿主通过现有父租约管理收束。 */
  default void interrupted(RunLease lease, String childId) {}
}
