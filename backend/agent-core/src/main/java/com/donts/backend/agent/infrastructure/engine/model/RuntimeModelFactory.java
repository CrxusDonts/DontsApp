package com.donts.backend.agent.infrastructure.engine.model;

import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.model.dto.ModelRequestBinding;
import io.agentscope.core.model.Model;
import java.util.Optional;

/** 宿主提供的模型调用入口。Runtime 只接触已选模型、请求限制和用量回执。 */
public interface RuntimeModelFactory {
  /** 使用官方 SDK 的宿主提供专用协议，其他宿主沿用标准模型流。 */
  default Optional<ModelProtocol> providerProtocol() {
    return Optional.empty();
  }

  Model createBound(ModelRequestBinding binding, ModelRequestObservation observation);

  Model create(String ownerId, String version, ModelExecutionOptions options);
}
