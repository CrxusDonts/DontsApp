package com.donts.backend.agent.application.model.cloud;

import com.donts.backend.agent.application.model.dto.ModelInvocation;
import com.donts.backend.agent.application.model.dto.ModelStreamEvent;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import reactor.core.publisher.Flux;

/** 本机运行时调用账号模型的应用入口。单次无状态生成，不创建服务端对话或运行工具。 */
public interface ModelInference {
  Flux<ModelStreamEvent> generate(SessionReference session, ModelInvocation request);
}
