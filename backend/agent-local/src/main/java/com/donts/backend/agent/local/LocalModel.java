package com.donts.backend.agent.local;

import com.donts.backend.agent.application.model.ModelOutputLimitPolicy;
import com.donts.backend.agent.application.model.ModelReasoningEffortPolicy;
import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.common.validation.UuidValidator;
import java.util.List;

/**
 * 受理时冻结账号目录中的公开模型信息。服务端按当前登录身份重新校验版本并决定实际调用参数。
 *
 * @param profileId 账号模型标识
 * @param version 目录中不可变的配置版本
 * @param modelName 模型名称，供上下文窗口计算和展示
 * @param apiStyle 模型协议，供运行时保留正确的推理上下文
 * @param options 本轮生效的输出上限、超时、思考强度与上下文窗口
 * @param effectiveSupportedEfforts 账号档案公开的可选思考档位，摘要只在这些档位内降档
 */
record LocalModel(
    String profileId,
    String version,
    String modelName,
    String apiStyle,
    ModelExecutionOptions options,
    List<String> effectiveSupportedEfforts) {
  LocalModel {
    UuidValidator.requireCanonicalLowercase(profileId);
    UuidValidator.requireCanonicalLowercase(version);
    effectiveSupportedEfforts =
        ModelReasoningEffortPolicy.canonicalizeEfforts(effectiveSupportedEfforts);
    if (modelName == null
        || modelName.isBlank()
        || modelName.length() > 200
        || modelName.codePoints().anyMatch(Character::isISOControl)
        || (!ModelReasoningEffortPolicy.API_STYLE_RESPONSES.equals(apiStyle)
            && !ModelReasoningEffortPolicy.API_STYLE_GEMINI.equals(apiStyle))
        || options == null
        || !effectiveSupportedEfforts.stream()
            .allMatch(ModelReasoningEffortPolicy::isCanonicalEffort)
        || (options.reasoningEffort() != null
            && !ModelReasoningEffortPolicy.isCanonicalEffort(options.reasoningEffort()))) {
      throw new LocalFailure(LocalFailure.INVALID);
    }
  }

  /** 仅首次接纳时解析默认上限。恢复和读取历史始终沿用当初冻结的实际值。 */
  LocalModel forAdmission() {
    ModelExecutionOptions effective =
        ModelOutputLimitPolicy.resolveEffectiveOptions(modelName, options);
    return effective == options
        ? this
        : new LocalModel(
            profileId, version, modelName, apiStyle, effective, effectiveSupportedEfforts);
  }
}
