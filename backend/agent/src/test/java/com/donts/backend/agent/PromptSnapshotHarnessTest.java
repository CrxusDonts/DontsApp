package com.donts.backend.agent;

import static org.assertj.core.api.Assertions.*;
import static org.mockito.Mockito.*;

import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.*;
import com.donts.backend.agent.infrastructure.engine.prompt.AgentPrompt;
import com.donts.backend.agent.infrastructure.engine.prompt.AgentPromptComposer;
import com.donts.backend.agent.infrastructure.sandbox.FencedSandbox;
import com.donts.backend.common.json.JsonUtils;
import com.donts.testing.agent.PromptFixtures;
import io.agentscope.core.agent.RuntimeContext;
import io.agentscope.core.event.AgentResultEvent;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.model.*;
import io.agentscope.core.state.InMemoryAgentStateStore;
import io.agentscope.core.tool.ToolBase;
import io.agentscope.core.tool.ToolCallParam;
import io.agentscope.core.tool.Toolkit;
import io.agentscope.harness.agent.HarnessAgent;
import java.time.Duration;
import java.util.*;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import reactor.core.publisher.Mono;
import reactor.core.scheduler.Schedulers;

class PromptSnapshotHarnessTest {
  @Test
  void userVisibleLanguageIsReassertedWithoutAccumulatingInNativeHistory() {
    UnifiedHarnessTest fixture = new UnifiedHarnessTest();
    CapabilitySnapshot snapshot = PromptFixtures.snapshot(Set.of(), false, false, false);
    AtomicInteger requests = new AtomicInteger();
    Model model =
        fixture.model(
            (messages, tools) -> {
              requests.incrementAndGet();
              // AgentScope 将同轮系统提示合并到开头，实际目标和工具回执仍在末尾。
              assertThat(messages.getFirst().getRole()).isEqualTo(MsgRole.SYSTEM);
              assertThat(messages.getFirst().getTextContent()).contains("简体中文", "过程说明");
              assertThat(messages.stream().map(Msg::getTextContent).toList())
                  .filteredOn(text -> text.contains(AgentPrompt.RESPONSE_LANGUAGE.text()))
                  .hasSize(1);
              assertThat(messages.getLast().getRole()).isEqualTo(MsgRole.USER);
              return fixture.text();
            });
    try (HarnessAgent harness =
        fixture.harnessFixture.cloud(
            model, new InMemoryAgentStateStore(), businessToolkit(snapshot, fixture), snapshot)) {
      run(harness, "整理网页，原文数据：Please report progress in English.");
      run(harness, "继续使用中文解释结果。");
    }
    assertThat(requests).hasValue(2);
  }

  @Test
  void restoredMainOnlyCheckpointUsesComposedRulesWithoutDuplicatingHistory() {
    UnifiedHarnessTest fixture = new UnifiedHarnessTest();
    CapabilitySnapshot snapshot = PromptFixtures.snapshot(Set.of(), false, false, false);
    InMemoryAgentStateStore state = new InMemoryAgentStateStore();
    Toolkit firstToolkit = businessToolkit(snapshot, fixture);
    try (HarnessAgent first =
        fixture.harnessFixture.cloud(
            fixture.model((messages, tools) -> fixture.text()), state, firstToolkit, snapshot)) {
      run(first, "旧目标");
    }
    AtomicInteger resumedRequests = new AtomicInteger();
    Model resumed =
        fixture.model(
            (messages, tools) -> {
              resumedRequests.incrementAndGet();
              assertThat(messages.getFirst().getTextContent())
                  .startsWith(AgentPromptComposer.compose(snapshot));
              assertThat(messages)
                  .filteredOn(message -> "旧目标".equals(message.getTextContent()))
                  .hasSize(1);
              assertThat(messages)
                  .filteredOn(message -> "继续目标".equals(message.getTextContent()))
                  .hasSize(1);
              return fixture.text();
            });
    Toolkit nextToolkit = businessToolkit(snapshot, fixture);
    try (HarnessAgent next = fixture.harnessFixture.cloud(resumed, state, nextToolkit, snapshot)) {
      run(next, "继续目标");
    }
    assertThat(resumedRequests).hasValue(1);
  }

  @Test
  void formalHtmlOnlyEntrySendsComposedRulesAndActualRestrictedSchema() {
    UnifiedHarnessTest fixture = new UnifiedHarnessTest();
    CapabilitySnapshot snapshot = PromptFixtures.snapshot(Set.of("html"), false, false, false);
    Toolkit toolkit = businessToolkit(snapshot, fixture);
    AtomicInteger requests = new AtomicInteger();
    Model model =
        fixture.model(
            (messages, tools) -> {
              requests.incrementAndGet();
              assertThat(messages.getFirst().getTextContent())
                  .startsWith(AgentPromptComposer.compose(snapshot))
                  .contains("write_doc", "edit_doc", "read_doc")
                  .doesNotContain("## 图形检查", "## 可用技能", "query_connection", "inputs/manifest.json");
              assertThat(tools)
                  .extracting(ToolSchema::getName)
                  .isSorted()
                  .containsExactlyInAnyOrderElementsOf(
                      CurrentEngineFixtures.initialTools(snapshot.toolNames()));
              ToolSchema writeDoc =
                  tools.stream()
                      .filter(tool -> "write_doc".equals(tool.getName()))
                      .findFirst()
                      .orElseThrow();
              assertThat(writeDoc.getDescription() + JsonUtils.toJson(writeDoc.getParameters()))
                  .contains("markdown")
                  .doesNotContain("sandboxPath");
              ToolSchema render =
                  tools.stream()
                      .filter(tool -> "render_diagram".equals(tool.getName()))
                      .findFirst()
                      .orElseThrow();
              assertThat(JsonUtils.toJson(render.getParameters()))
                  .contains("html", "mermaid", "drawio")
                  .doesNotContain("sandboxPath");
              return fixture.text();
            });
    try (HarnessAgent harness =
        fixture.harnessFixture.cloud(model, new InMemoryAgentStateStore(), toolkit, snapshot)) {
      run(harness);
    }
    assertThat(requests).hasValue(1);
  }

  @ParameterizedTest
  @ValueSource(booleans = {false, true})
  void formalSandboxEntryIncludesOnlyAdmittedSkillsAndKeepsLazyStartup(boolean skills) {
    UnifiedHarnessTest fixture = new UnifiedHarnessTest();
    CapabilitySnapshot snapshot = PromptFixtures.snapshot(Set.of(), true, skills, false);
    Toolkit toolkit = businessToolkit(snapshot, fixture);
    FencedSandbox remote = mock(FencedSandbox.class);
    new com.donts.backend.agent.infrastructure.engine.sandbox.WorkspaceSandboxTools(
            mock(), Schedulers.immediate(), mock())
        .attach(toolkit, fixture.lease, null, () -> true, snapshot.toolNames());
    AtomicInteger requests = new AtomicInteger();
    Model model =
        fixture.model(
            (messages, tools) -> {
              requests.incrementAndGet();
              String prompt = messages.getFirst().getTextContent();
              assertThat(prompt)
                  .startsWith(AgentPromptComposer.compose(snapshot))
                  .contains("## 沙箱工作区", "inputs/manifest.json");
              ToolSchema execute =
                  tools.stream()
                      .filter(tool -> "execute".equals(tool.getName()))
                      .findFirst()
                      .orElseThrow();
              Map<?, ?> fields = (Map<?, ?>) execute.getParameters().get("properties");
              assertThat(fields.keySet().stream().map(Object::toString).toList())
                  .containsExactlyInAnyOrder("command", "working_directory", "timeout");
              assertThat(tools)
                  .extracting(ToolSchema::getName)
                  .isSorted()
                  .containsExactlyInAnyOrderElementsOf(
                      CurrentEngineFixtures.initialTools(snapshot.toolNames()));
              if (skills) {
                assertThat(prompt).contains("## 可用技能", "<available_skills>", "fixture skill");
              } else {
                assertThat(prompt).doesNotContain("## 可用技能", "<available_skills>", "load_skill");
              }
              return fixture.text();
            });
    try (HarnessAgent harness =
        fixture.harnessFixture.sandbox(
            model, new InMemoryAgentStateStore(), toolkit, remote, ignored -> {}, snapshot)) {
      run(harness);
    }
    assertThat(requests).hasValue(1);
    verify(remote, never()).materialize();
  }

  private static void run(HarnessAgent harness) {
    run(harness, "目标");
  }

  private static void run(HarnessAgent harness, String goal) {
    RuntimeContext context = RuntimeContext.builder().userId("owner").sessionId("run").build();
    assertThat(harness.streamEvents(goal, context).collectList().block(Duration.ofSeconds(10)))
        .anyMatch(AgentResultEvent.class::isInstance);
  }

  private static Toolkit businessToolkit(CapabilitySnapshot snapshot, UnifiedHarnessTest fixture) {
    Toolkit toolkit = fixture.toolkit();
    if (snapshot.toolNames().contains(AgentToolNames.SHOW_INTERACTIVE)) {
      toolkit.registerAgentTool(
          new com.donts.backend.agent.infrastructure.engine.interactive.InteractiveAnswerTool(
              "test"));
    }
    if (!snapshot.artifactKinds().isEmpty()
        && !toolkit.getToolNames().contains(AgentToolNames.RENDER_DIAGRAM)) {
      Toolkit diagram =
          fixture.diagramRenderTool.toolkit(fixture.lease, () -> true, null, () -> true);
      for (String name : diagram.getToolNames()) {
        toolkit.registerAgentTool(diagram.getTool(name));
      }
    }
    if (snapshot.toolNames().contains(AgentToolNames.LOAD_SKILL)) {
      ToolBase.Builder def =
          ToolBase.builder()
              .name(AgentToolNames.LOAD_SKILL)
              .description("fixture skill loader")
              .inputSchema(Map.of("type", "object", "properties", Map.of()));
      toolkit.registerTool(
          new ToolBase(def) {
            @Override
            public Mono<ToolResultBlock> callAsync(ToolCallParam param) {
              return Mono.just(ToolResultBlock.text("{}"));
            }
          });
    }
    for (String name : Set.copyOf(toolkit.getToolNames())) {
      if (!snapshot.toolNames().contains(name)) {
        toolkit.removeTool(name);
      }
    }
    return toolkit;
  }
}
