package com.donts.backend.agent.application.model.cloud.port;

import com.donts.backend.agent.application.model.dto.ModelInvocation;
import com.donts.backend.agent.application.model.dto.ModelStreamEvent;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import reactor.core.publisher.Flux;

/** 一次无状态模型生成，不创建服务端对话或运行工具。 */
public interface ModelInference {
  Flux<ModelStreamEvent> generate(SessionReference session, ModelInvocation request);
}
