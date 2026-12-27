package com.donts.backend.agent.infrastructure.engine.model;

import com.donts.backend.agent.application.model.dto.ModelRequestBinding;
import com.donts.backend.agent.application.model.dto.ModelTokenUsage;
import io.agentscope.core.message.Msg;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.model.GenerateOptions;
import io.agentscope.core.model.Model;
import io.agentscope.core.model.ToolSchema;
import java.util.List;
import java.util.function.Consumer;
import reactor.core.publisher.Flux;

/** 宿主可按协议补充传输、终态校验和计量。普通 AgentScope 模型直接使用自身的流。 */
public interface ModelProtocol {
  /** 适用于已在远端完成协议校验的模型，以及没有私有传输协议的嵌入式模型。 */
  ModelProtocol STANDARD = new ModelProtocol() {};

  default ModelRequestObservation observe(
      ModelRequestBinding binding, Consumer<ModelTokenUsage> settle) {
    return new ModelRequestObservation(binding, settle);
  }

  /** 仅识别需要供应商专用终态校验和计量的底层模型。 */
  default String apiStyle(Model model) {
    return null;
  }

  default Flux<ChatResponse> stream(
      Model model,
      List<Msg> messages,
      List<ToolSchema> tools,
      GenerateOptions options,
      ModelRequestObservation observation) {
    return Flux.defer(() -> model.stream(messages, tools, options))
        .doOnNext(observation::acceptResponse);
  }

  /** 明确压缩历史使用独立的模型请求，不关联主回合的计量。 */
  default Flux<ChatResponse> summarize(Model model, List<Msg> messages) {
    return Flux.defer(() -> model.stream(messages, List.of(), null));
  }
}
