package com.donts.backend.agent.infrastructure.engine.model.provider;

import com.donts.backend.agent.application.model.dto.ModelRequestBinding;
import com.donts.backend.agent.application.model.dto.ModelTokenUsage;
import com.donts.backend.agent.infrastructure.engine.model.ModelProtocol;
import com.donts.backend.agent.infrastructure.engine.model.ModelRequestObservation;
import com.donts.backend.agent.infrastructure.engine.model.TaskModelStreamGuard;
import io.agentscope.core.message.Msg;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.model.GenerateOptions;
import io.agentscope.core.model.Model;
import io.agentscope.core.model.ToolSchema;
import io.agentscope.extensions.model.gemini.GeminiChatModel;
import io.agentscope.extensions.model.openaiofficial.OpenAIResponsesChatModel;
import java.util.List;
import java.util.function.Consumer;
import reactor.core.publisher.Flux;
import reactor.core.scheduler.Schedulers;

/** 云端任务与本机发起的生成共用同一套供应商派发、取消、计量与终态校验。 */
public enum ProviderStreams implements ModelProtocol {
  /** 没有会话状态，每次请求创建独立的观测对象。 */
  INSTANCE;

  @Override
  public ModelRequestObservation observe(
      ModelRequestBinding binding, Consumer<ModelTokenUsage> settle) {
    return new ProviderRequestObservation(binding, settle);
  }

  @Override
  public String apiStyle(Model model) {
    return switch (model) {
      case GeminiChatModel ignored -> "gemini";
      case OpenAIResponsesChatModel ignored -> "responses";
      default -> null;
    };
  }

  @Override
  public Flux<ChatResponse> stream(
      Model model,
      List<Msg> messages,
      List<ToolSchema> tools,
      GenerateOptions options,
      ModelRequestObservation observation) {
    Flux<ChatResponse> provider =
        Flux.defer(
            () -> {
              if (model instanceof GeminiChatModel) {
                GeminiVisualFormatter.Request request =
                    GeminiVisualFormatter.prepare(messages, options);
                return model.stream(request.messages(), tools, request.options());
              }
              return model.stream(messages, tools, options);
            });
    if (model instanceof OpenAIResponsesChatModel) {
      // SDK 的 close 会等待 readLine 的锁，只将传输层取消移出控制线程。
      provider = provider.cancelOn(Schedulers.boundedElastic());
    }
    provider =
        provider.doOnNext(observation::acceptResponse).onErrorMap(ProviderFailures::normalize);
    if (apiStyle(model) != null) {
      return TaskModelStreamGuard.requireProviderTerminal(
          provider, model instanceof GeminiChatModel);
    }
    return provider;
  }

  @Override
  public Flux<ChatResponse> summarize(Model model, List<Msg> messages) {
    return ModelProtocol.super.summarize(model, messages).onErrorMap(ProviderFailures::normalize);
  }
}
