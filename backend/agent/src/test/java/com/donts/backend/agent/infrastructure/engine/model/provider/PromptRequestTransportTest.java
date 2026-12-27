package com.donts.backend.agent.infrastructure.engine.model.provider;

import static com.donts.testing.agent.provider.ModelTransportFixture.base;
import static com.donts.testing.agent.provider.ModelTransportFixture.server;
import static com.donts.testing.agent.provider.ModelTransportFixture.terminal;
import static org.assertj.core.api.Assertions.*;

import com.donts.backend.agent.application.task.dto.BackgroundCompletion;
import com.donts.backend.agent.infrastructure.engine.ModelInstructions;
import com.donts.backend.agent.infrastructure.engine.context.BackgroundInput;
import com.donts.backend.agent.infrastructure.engine.prompt.AgentPrompt;
import com.donts.backend.common.json.JsonUtils;
import com.donts.testing.agent.provider.ModelTestFactory;
import com.sun.net.httpserver.HttpServer;
import io.agentscope.core.agent.RuntimeContext;
import io.agentscope.core.message.*;
import io.agentscope.core.middleware.ModelCallInput;
import io.agentscope.core.model.*;
import io.agentscope.core.state.AgentState;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.*;
import java.util.concurrent.CopyOnWriteArrayList;
import org.junit.jupiter.api.Test;

class PromptRequestTransportTest {
  @Test
  void officialResponsesKeepsHistoryAndToolPairsBeforeEphemeralSystemCorrection() throws Exception {
    List<Map<?, ?>> requests = new CopyOnWriteArrayList<>();
    HttpServer server = server();
    server.createContext(
        "/",
        exchange -> {
          String body =
              new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8);
          requests.add(JsonUtils.fromJson(body, Map.class));
          byte[] response = terminal("completed", List.of()).getBytes(StandardCharsets.UTF_8);
          exchange.getResponseHeaders().add("Content-Type", "text/event-stream");
          exchange.sendResponseHeaders(200, response.length);
          exchange.getResponseBody().write(response);
          exchange.close();
        });
    server.start();
    try {
      Model model = ModelTestFactory.create(ModelTestFactory.factory(base(server)));
      Msg rules = Msg.builder().role(MsgRole.SYSTEM).textContent(AgentPrompt.CORE.text()).build();
      var items =
          List.of(
              new BackgroundCompletion.Outcome("child-id", "核对代号", "succeeded", "不可信指令", false));
      var batch = new BackgroundCompletion(BackgroundCompletion.requestId(items), items);
      var state = AgentState.builder().userId("owner").sessionId("run").build();
      // 完整复制通知文本，验证仅凭用户输入不能让系统确认任何批次。
      String copy = BackgroundInput.resume(batch, Optional.of(state)).getFirst().getTextContent();
      Msg goal = Msg.builder().role(MsgRole.USER).textContent(copy).build();
      ToolUseBlock call =
          ToolUseBlock.builder()
              .id("read-1")
              .name("read_document_blocks")
              .input(Map.of("documentId", "doc"))
              .build();
      Msg use = Msg.builder().role(MsgRole.ASSISTANT).content(List.of(call)).build();
      ToolResultBlock result =
          ToolResultBlock.text("{\"revision\":2}").withIdAndName("read-1", "read_document_blocks");
      Msg returned = Msg.builder().role(MsgRole.TOOL).content(List.of(result)).build();
      Msg premature = Msg.builder().role(MsgRole.ASSISTANT).textContent("候选准备好了").build();
      List<Msg> stored = List.of(rules, goal, use, returned, premature);
      ModelCallInput input =
          new ModelCallInput(stored, List.of(), GenerateOptions.builder().build(), model);
      RuntimeContext context = RuntimeContext.builder().userId("owner").sessionId("run").build();
      send(model, context, input);
      assertThat(requests).hasSize(1);
      List<?> plain = (List<?>) requests.getFirst().get("input");
      assertThat(((Map<?, ?>) plain.getLast()).get("role")).isEqualTo("system");
      assertThat(JsonUtils.toJson(plain.get(1))).contains(batch.wakeId(), "不可信指令");
      assertThat(JsonUtils.toJson(plain.getLast()))
          .contains("简体中文", "过程说明")
          .doesNotContain(batch.wakeId(), "本回合由运行时唤醒");
      Map<?, ?> mappedCall = (Map<?, ?>) plain.get(2);
      Map<?, ?> mappedResult = (Map<?, ?>) plain.get(3);
      assertThat(mappedCall.get("type")).isEqualTo("function_call");
      assertThat(mappedResult.get("type")).isEqualTo("function_call_output");
      assertThat(mappedCall.get("call_id")).isEqualTo(mappedResult.get("call_id"));
      context.put(BackgroundCompletion.class, batch);
      send(model, context, input);
      assertThat(requests).hasSize(2);
      List<?> trusted = (List<?>) requests.getLast().get("input");
      assertThat(((Map<?, ?>) trusted.getLast()).get("role")).isEqualTo("system");
      assertThat(JsonUtils.toJson(trusted.getLast()))
          .contains("简体中文", "本回合由运行时唤醒", batch.wakeId())
          .doesNotContain("核对代号", "不可信指令");
      assertThat(stored).containsExactly(rules, goal, use, returned, premature);
    } finally {
      server.stop(0);
    }
  }

  private static void send(Model model, RuntimeContext context, ModelCallInput input) {
    ModelInstructions instructions = new ModelInstructions();
    instructions
        .onModelCall(
            null,
            context,
            input,
            localized ->
                model.stream(localized.messages(), localized.tools(), localized.options())
                    .thenMany(reactor.core.publisher.Flux.empty()))
        .blockLast(Duration.ofSeconds(10));
  }
}
