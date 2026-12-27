package com.donts.backend.agent.local;

import com.donts.backend.agent.application.execution.dto.IncompleteModelOutputException;
import com.donts.backend.agent.application.model.dto.*;
import com.donts.backend.agent.infrastructure.engine.model.ContextWindowOverflowException;
import com.donts.backend.agent.infrastructure.engine.model.ModelExchange;
import com.donts.backend.agent.infrastructure.engine.model.ModelRequestObservation;
import com.donts.backend.agent.infrastructure.engine.model.RuntimeModelFactory;
import com.donts.backend.common.json.JsonUtils;
import io.agentscope.core.message.Msg;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.model.GenerateOptions;
import io.agentscope.core.model.Model;
import io.agentscope.core.model.ToolSchema;
import java.io.IOException;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.function.Consumer;
import lombok.RequiredArgsConstructor;
import reactor.core.publisher.Flux;
import reactor.core.publisher.FluxSink;
import reactor.core.scheduler.Schedulers;

/** 复用客户端已认证的 HTTP 连接。助手只交换模型输入和响应，从不持有登录令牌或供应商密钥。 */
@RequiredArgsConstructor
final class LocalModelChannel implements AutoCloseable {
  /** 并行推理响应的关联字段。 */
  private static final String CALL_ID = "callId";

  /** 所有模型流和控制消息共享同一有序的私有管道。 */
  private final Consumer<Map<String, Object>> output;

  /** 每次订阅使用新编号，主任务、后台工作和摘要可以并发。 */
  private final Map<String, FluxSink<ModelStreamEvent>> active = new ConcurrentHashMap<>();

  RuntimeModelFactory factory(LocalModel selected) {
    return new RuntimeModelFactory() {
      @Override
      public Model createBound(ModelRequestBinding binding, ModelRequestObservation observer) {
        if (!selected.profileId().equals(binding.model().id()) || !binding.dispatchAllowed()) {
          throw new LocalFailure(LocalFailure.AUTH);
        }
        return model(binding.model().version(), binding.options(), observer);
      }

      @Override
      public Model create(String ownerId, String version, ModelExecutionOptions options) {
        return model(version, options, null);
      }

      private Model model(
          String version, ModelExecutionOptions policy, ModelRequestObservation observer) {
        if (!selected.version().equals(version)) {
          throw new LocalFailure("model_changed");
        }
        return new Model() {
          @Override
          public String getModelName() {
            return selected.modelName();
          }

          @Override
          public Flux<ChatResponse> stream(
              List<Msg> history, List<ToolSchema> tools, GenerateOptions options) {
            ModelInvocation request =
                ModelExchange.request(
                    selected.profileId(), version, policy, history, tools, options);
            return invoke(request, selected.apiStyle(), observer);
          }
        };
      }
    };
  }

  private Flux<ChatResponse> invoke(
      ModelInvocation request, String style, ModelRequestObservation observer) {
    return Flux.<ModelStreamEvent>create(
            sink -> {
              String id = UUID.randomUUID().toString();
              active.put(id, sink);
              sink.onDispose(
                  () -> {
                    if (active.remove(id, sink)) {
                      output.accept(Map.of("event", "modelCancel", CALL_ID, id));
                    }
                  });
              if (!sink.isCancelled()) {
                output.accept(Map.of("event", "modelRequest", CALL_ID, id, "request", request));
              }
            })
        // 控制管道永远不等待审批、SQL 或工具完成。
        .publishOn(Schedulers.boundedElastic())
        .handle(
            (event, sink) -> {
              if ("chunk".equals(event.type())) {
                sink.next(ModelExchange.response(event.chunk(), style));
                return;
              }
              if (observer != null) {
                observer.acceptReceipt(event.usage());
              }
              if ("complete".equals(event.type())) {
                sink.complete();
              } else {
                sink.error(error(event.failure()));
              }
            });
  }

  /** 只接受仍在订阅的流。终态、取消和断线均移除引用，迟到的响应不会串到新任务。 */
  void receive(Map<String, Object> params) {
    if (!(params.get(CALL_ID) instanceof String id)) {
      return;
    }
    FluxSink<ModelStreamEvent> sink = active.get(id);
    if (sink == null) {
      return;
    }
    try {
      ModelStreamEvent event =
          JsonUtils.fromJson((String) params.get("data"), ModelStreamEvent.class);
      if ("chunk".equals(event.type()) && event.chunk() != null) {
        sink.next(event);
      } else if (active.remove(id, sink)) {
        sink.next(event);
        sink.complete();
      }
    } catch (RuntimeException invalid) {
      active.remove(id, sink);
      sink.error(new LocalFailure(LocalFailure.MODEL));
    }
  }

  private static Throwable error(ModelStreamEvent.Failure failure) {
    if (failure == null || failure.code() == null) {
      return new LocalFailure(LocalFailure.MODEL);
    }
    return switch (failure.code()) {
      case "context_overflow" -> new ContextWindowOverflowException("provider_overflow");
      case "incomplete" ->
          new IncompleteModelOutputException(
              failure.reason(), Boolean.TRUE.equals(failure.toolOutput()));
      case "transient" -> new IOException("Model transport interrupted");
      case "model_auth", "model_changed" -> new LocalFailure(failure.code());
      default -> new LocalFailure(LocalFailure.MODEL);
    };
  }

  @Override
  public void close() {
    active.forEach(
        (id, sink) -> {
          if (active.remove(id, sink)) {
            sink.error(new LocalFailure(LocalFailure.MODEL));
          }
        });
  }
}
