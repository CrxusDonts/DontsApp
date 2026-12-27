package com.donts.backend.agent.local;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

import com.donts.backend.agent.infrastructure.engine.model.AgentModelFactory;
import com.donts.backend.common.json.JsonUtils;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.message.TextBlock;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.model.ChatUsage;
import io.agentscope.core.model.Model;
import java.io.ByteArrayOutputStream;
import java.io.PipedInputStream;
import java.io.PipedOutputStream;
import java.io.PrintStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.BasicFileAttributes;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.FutureTask;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.io.TempDir;
import reactor.core.publisher.Flux;
import tools.jackson.databind.JsonNode;

/** 本地会话协议验收，只在供应商网络处替换响应。 */
abstract class LocalScenario {
  @TempDir Path temp;
  Path project;
  String identity;
  Path profile;
  final String id = UUID.randomUUID().toString();
  final Model model = mock(Model.class);
  final AgentModelFactory factory = mock(AgentModelFactory.class);
  static final String MODEL_NAME = "gpt-6.2-sol";
  static final String SECRET = "model-secret-synthetic-example";

  @BeforeEach
  void setUp() throws Exception {
    project = Files.createDirectory(temp.resolve("project"));
    identity = Files.readAttributes(project, BasicFileAttributes.class).fileKey().toString();
    profile = temp.resolve("profile");
    when(model.getModelName()).thenReturn(MODEL_NAME);
    when(factory.createBound(any(), any())).thenReturn(model);
  }

  static boolean continuation(List<Msg> messages) {
    return messages.stream()
        .filter(message -> message.getRole() == MsgRole.SYSTEM)
        .map(Msg::getTextContent)
        .anyMatch(text -> text.contains("本回合由运行时唤醒"));
  }

  Map<String, Object> ref() {
    return Map.of("conversationId", id);
  }

  Map<String, Object> decision(String approval, boolean allow) {
    return Map.of("conversationId", id, "approvalId", approval, "approved", allow);
  }

  Map<String, Object> send(String text, String access) {
    return Map.of(
        "conversationId",
        id,
        "operationId",
        UUID.randomUUID().toString(),
        "text",
        text,
        "workspace",
        project.toString(),
        "workspaceIdentity",
        identity,
        "provider",
        "openai",
        "model",
        MODEL_NAME,
        "apiKey",
        SECRET,
        "access",
        access);
  }

  Flux<ChatResponse> call(String name, Map<String, Object> input) {
    ToolUseBlock block =
        ToolUseBlock.builder()
            .id(UUID.randomUUID().toString())
            .name(name)
            .input(input)
            .content(JsonUtils.toJson(input))
            .build();
    return response(block, "tool_calls");
  }

  Flux<ChatResponse> answer(String value) {
    return response(TextBlock.builder().text(value).build(), "stop");
  }

  Flux<ChatResponse> response(io.agentscope.core.message.ContentBlock content, String finish) {
    ChatUsage usage = ChatUsage.builder().inputTokens(10).outputTokens(5).cachedTokens(0).build();
    ChatResponse value =
        ChatResponse.builder().content(List.of(content)).usage(usage).finishReason(finish).build();
    return Flux.just(value);
  }

  final class Client implements AutoCloseable {
    final List<JsonNode> frames = new ArrayList<>();
    final BlockingQueue<String> responses = new LinkedBlockingQueue<>();
    final PipedOutputStream output = new PipedOutputStream();
    final FutureTask<Void> process;
    int cursor;
    int sequence;

    Client(Path data) throws Exception {
      this(data, false);
    }

    Client(Path data, boolean app) throws Exception {
      PipedInputStream input = new PipedInputStream(output);
      var protocol =
          new PrintStream(
              new ByteArrayOutputStream() {
                @Override
                public synchronized void flush() {
                  if (size() != 0) {
                    responses.add(toString(StandardCharsets.UTF_8));
                    reset();
                  }
                }
              });
      process =
          new FutureTask<>(
              () -> {
                LocalMain.serve(data, input, protocol, new LocalEngine(access -> factory), app);
                return null;
              });
      Thread.startVirtualThread(process);
      assertThat(ok("hello", Map.of()).get("version").asInt()).isEqualTo(5);
    }

    JsonNode get() throws Exception {
      return ok("get", ref());
    }

    JsonNode ok(String method, Map<String, Object> params) throws Exception {
      JsonNode result = request(method, params);
      assertThat(result.has("error")).as(result.toString()).isFalse();
      return result.get("result");
    }

    void error(String method, Map<String, Object> params, String expected) throws Exception {
      assertThat(request(method, params).at("/error/code").asString()).isEqualTo(expected);
    }

    JsonNode request(String method, Map<String, Object> params) throws Exception {
      if ((method.equals("decide") || method.equals("cancel"))
          && !params.containsKey("operationId")) {
        JsonNode owner =
            frames.reversed().stream()
                .filter(frame -> frame.has("operationId") && frame.has("taskId"))
                .findFirst()
                .orElseThrow();
        params = new HashMap<>(params);
        params.put("taskId", owner.get("taskId").asString());
        params.put("operationId", owner.get("operationId").asString());
      }
      String token = Integer.toString(++sequence);
      byte[] body =
          (JsonUtils.toJson(Map.of("id", token, "method", method, "params", params)) + "\n")
              .getBytes(StandardCharsets.UTF_8);
      output.write(body);
      output.flush();
      JsonNode frame;
      do {
        frame = next();
      } while (!frame.has("id"));
      assertThat(frame.get("id").asString()).isEqualTo(token);
      return frame;
    }

    JsonNode event(String event) throws Exception {
      while (true) {
        if (cursor == frames.size()) {
          next();
        }
        JsonNode frame = frames.get(cursor++);
        if (frame.has("event")) {
          if (event.equals(frame.get("event").asString())) {
            return frame;
          }
          assertThat(frame.get("event").asString()).as(frame.toString()).isNotEqualTo("done");
        }
      }
    }

    JsonNode next() throws Exception {
      String raw = responses.poll(12, TimeUnit.SECONDS);
      assertThat(raw).isNotNull().doesNotContain(SECRET);
      JsonNode frame = JsonUtils.sharedMapper().readTree(raw);
      frames.add(frame);
      return frame;
    }

    public void close() throws Exception {
      output.close();
      process.get(6, TimeUnit.SECONDS);
    }
  }
}
