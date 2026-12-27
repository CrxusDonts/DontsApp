package com.donts.backend.agent.interfaces.http.model;

import com.donts.backend.agent.application.model.cloud.port.ModelInference;
import com.donts.backend.agent.application.model.dto.ModelInvocation;
import com.donts.backend.agent.application.model.dto.ModelStreamEvent;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.identity.api.ExecutionIdentity;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.time.Duration;
import lombok.RequiredArgsConstructor;
import org.springframework.http.MediaType;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.servlet.mvc.method.annotation.SseEmitter;
import reactor.core.Disposable;
import reactor.core.Disposables;
import reactor.core.publisher.Flux;
import reactor.core.scheduler.Schedulers;

/** 本机 Runtime 通过当前客户端的认证连接请求一次生成。断开即取消，无事件重放。 */
@RestController
@RequiredArgsConstructor
public class ModelInvocationController {
  /** 不允许客户端提供账号或设备会话标识。 */
  private final ExecutionIdentity identity;

  /** 受账号模型策略约束的单次生成。 */
  private final ModelInference inference;

  @PostMapping(
      value = "/api/v1/agent/model-invocations",
      produces = MediaType.TEXT_EVENT_STREAM_VALUE)
  public SseEmitter invoke(@RequestBody ModelInvocation request, HttpServletResponse response) {
    SessionReference session = identity.capture();
    Flux<ModelStreamEvent> stream = inference.generate(session, request);
    response.setHeader("Cache-Control", "no-store, no-transform");
    response.setHeader("X-Accel-Buffering", "no");
    // 应用内有更严格的账号请求期限、剩余任务预算与排队期限。
    SseEmitter emitter = new SseEmitter(Duration.ofMinutes(11).toMillis());
    Disposable.Swap running = Disposables.swap();
    emitter.onCompletion(running::dispose);
    emitter.onTimeout(running::dispose);
    emitter.onError(ignored -> running.dispose());
    Flux<ModelStreamEvent> heartbeat =
        Flux.interval(Duration.ofSeconds(5))
            .publishOn(Schedulers.boundedElastic())
            .map(
                tick ->
                    identity.isActive(session)
                        ? new ModelStreamEvent("heartbeat", null, null, null)
                        : ModelStreamEvent.error("model_auth"));
    running.update(
        stream
            .mergeWith(heartbeat)
            .takeUntil(event -> "complete".equals(event.type()) || "error".equals(event.type()))
            .publishOn(Schedulers.boundedElastic(), 8)
            .doOnNext(event -> send(emitter, event))
            .subscribe(ignored -> {}, ignored -> emitter.complete(), emitter::complete));
    return emitter;
  }

  private static void send(SseEmitter emitter, ModelStreamEvent event) {
    try {
      if ("heartbeat".equals(event.type())) {
        emitter.send(SseEmitter.event().comment("keepalive"));
      } else {
        emitter.send(SseEmitter.event().data(JsonUtils.toJson(event)));
      }
    } catch (IOException disconnected) {
      throw new IllegalStateException("Model stream disconnected");
    }
  }
}
