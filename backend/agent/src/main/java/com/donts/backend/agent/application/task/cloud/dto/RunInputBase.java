package com.donts.backend.agent.application.task.cloud.dto;

import com.donts.backend.agent.application.task.dto.BackgroundCompletion;
import com.donts.backend.agent.application.task.dto.DocumentWorkflowSource;
import com.donts.backend.agent.domain.task.model.DeliveryRequirement;
import java.util.List;
import java.util.Set;
import lombok.Builder;

/**
 * 任务表、流输出与交付表提供的运行基础数据（由应用层组合策略、能力快照与冻结工作集）。
 *
 * @param goal                 当前生效目标文本
 * @param modelId              模型标识
 * @param modelVersion         模型版本
 * @param budgetEpoch          当前预算周期
 * @param workflow             可选工作流来源
 * @param activatedSkills      已持久激活的技能列表
 * @param background 本次受理的后台分工结果，普通回合为空
 * @param previousOutput       同修订前序流文本
 * @param deliveryRequirements 当前修订已声明的交付要求
 */
@Builder
public record RunInputBase(
    String goal,
    String modelId,
    String modelVersion,
    int budgetEpoch,
    DocumentWorkflowSource workflow,
    Set<String> activatedSkills,
    BackgroundCompletion background,
    String previousOutput,
    List<DeliveryRequirement> deliveryRequirements) {
  public RunInputBase {
    activatedSkills = activatedSkills == null ? Set.of() : Set.copyOf(activatedSkills);
    deliveryRequirements =
        deliveryRequirements == null ? List.of() : List.copyOf(deliveryRequirements);
  }
}
