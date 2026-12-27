package com.donts.backend.agent.infrastructure.engine;

import com.donts.backend.agent.application.task.dto.BackgroundCompletion;
import com.donts.backend.agent.infrastructure.engine.prompt.AgentPrompt;
import io.agentscope.core.agent.Agent;
import io.agentscope.core.agent.RuntimeContext;
import io.agentscope.core.event.AgentEvent;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.middleware.MiddlewareBase;
import io.agentscope.core.middleware.ModelCallInput;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.function.Function;
import reactor.core.publisher.Flux;

/** 每次模型请求的临时系统指令。只由运行时上下文决定，不写入会话历史和检查点。 */
public final class ModelInstructions implements MiddlewareBase {
  @Override
  public int order() {
    return -100;
  }

  @Override
  public Flux<AgentEvent> onModelCall(
      Agent agent,
      RuntimeContext context,
      ModelCallInput input,
      Function<ModelCallInput, Flux<AgentEvent>> next) {
    List<Msg> messages = new ArrayList<>(input.messages());
    String instruction = AgentPrompt.RESPONSE_LANGUAGE.text();
    BackgroundCompletion batch = context.get(BackgroundCompletion.class);
    if (batch != null) {
      // 这里只放系统分配的批次号。任务内容和 Worker 输出始终留在数据消息里。
      instruction +=
          "\n\n" + AgentPrompt.BACKGROUND_CONTINUATION.render(Map.of("batch", batch.wakeId()));
    }
    Msg directive = Msg.builder().role(MsgRole.SYSTEM).textContent(instruction).build();
    messages.add(directive);
    ModelCallInput revised =
        new ModelCallInput(messages, input.tools(), input.options(), input.model());
    return next.apply(revised);
  }
}
