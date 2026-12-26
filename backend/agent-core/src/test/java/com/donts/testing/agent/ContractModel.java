package com.donts.testing.agent;

import com.donts.backend.common.json.JsonUtils;
import io.agentscope.core.message.ContentBlock;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.TextBlock;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.model.ChatResponse;
import io.agentscope.core.model.ChatUsage;
import io.agentscope.core.model.GenerateOptions;
import io.agentscope.core.model.Model;
import io.agentscope.core.model.ToolSchema;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Sinks;

/** 仅替代模型网络。记录真正进入模型的上下文和调用次数，写操作仍走各端已授权的生产工具。 */
public final class ContractModel implements Model {
  public static final String SUMMARY = "交接决定：采用青藤方案 Q17，下一轮核验编号。";
  private final String model;
  private final String writer;
  private final List<String> prompts = new ArrayList<>();
  private final List<String> transcripts = new ArrayList<>();
  private String answer;
  private String pendingWrite;
  private final Sinks.One<Void> release = Sinks.one();
  private boolean delegate;
  private boolean assigned;

  public synchronized void delegate() {
    delegate = true;
    answer = "已交给后台核实";
  }

  public void release() {
    release.tryEmitEmpty();
  }

  public ContractModel(String model, String writer) {
    this.model = model;
    this.writer = writer;
  }

  public synchronized void reply(String value) {
    answer = value;
    pendingWrite = null;
  }

  public synchronized void write(String content) {
    pendingWrite = content;
    answer = "已保存";
  }

  public synchronized List<String> prompts() {
    return List.copyOf(prompts);
  }

  public synchronized List<String> transcripts() {
    return List.copyOf(transcripts);
  }

  @Override
  public String getModelName() {
    return model;
  }

  @Override
  public synchronized Flux<ChatResponse> stream(
      List<Msg> messages, List<ToolSchema> tools, GenerateOptions options) {
    String prompt = JsonUtils.toJson(messages);
    ContentBlock block;
    boolean worker = false;
    if (tools == null || tools.isEmpty()) {
      transcripts.add(prompt);
      block = TextBlock.builder().text(SUMMARY).build();
    } else {
      prompts.add(prompt);
      if (delegate) {
        delegate = false;
        assigned = true;
        block = tool("delegate_tasks", Map.of("assignments", List.of(Map.of("goal", "核对蓝本编号"))));
      } else if (assigned
          && tools.stream().noneMatch(tool -> tool.getName().equals("delegate_tasks"))) {
        worker = true;
        block = TextBlock.builder().text("蓝本编号 GW-907").build();
      } else if (pendingWrite == null) {
        block = TextBlock.builder().text(answer).build();
      } else if (tools.stream().noneMatch(tool -> writer.equals(tool.getName()))) {
        block = tool("tool_search", Map.of("query", writer));
      } else {
        var arguments =
            "write_file".equals(writer)
                ? Map.of("path", pendingWrite + ".txt", "content", pendingWrite)
                : Map.of("title", pendingWrite, "markdown", pendingWrite);
        block = tool(writer, arguments);
        pendingWrite = null;
      }
    }
    var usage = ChatUsage.builder().inputTokens(10).outputTokens(5).cachedTokens(0).build();
    var response =
        ChatResponse.builder()
            .content(List.of(block))
            .usage(usage)
            .finishReason(block instanceof ToolUseBlock ? "tool_calls" : "stop")
            .build();
    return worker ? release.asMono().thenMany(Flux.just(response)) : Flux.just(response);
  }

  private static ToolUseBlock tool(String name, Map<String, ?> arguments) {
    return ToolUseBlock.builder()
        .id(UUID.randomUUID().toString())
        .name(name)
        .input(Map.copyOf(arguments))
        .content(JsonUtils.toJson(arguments))
        .build();
  }
}
