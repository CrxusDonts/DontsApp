package com.donts.backend.agent;

import static org.assertj.core.api.Assertions.*;
import static org.mockito.Mockito.mock;

import com.donts.backend.agent.application.capability.TaskToolCatalog;
import com.donts.backend.agent.application.memory.port.PersonalMemoryStore;
import com.donts.backend.agent.application.sandbox.dto.ExecutionInputs;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.HarnessFactory;
import com.donts.backend.agent.infrastructure.engine.RunBindings.Host;
import com.donts.backend.agent.infrastructure.engine.RunToolRegistry;
import com.donts.backend.agent.infrastructure.engine.TaskExecutionMiddleware;
import io.agentscope.core.agent.RuntimeContext;
import io.agentscope.core.event.AgentResultEvent;
import io.agentscope.core.model.Model;
import io.agentscope.core.state.InMemoryAgentStateStore;
import io.agentscope.core.tool.ToolBase;
import io.agentscope.core.tool.Toolkit;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.Set;
import org.junit.jupiter.api.Test;
import reactor.core.scheduler.Schedulers;

class DesktopHarnessTest {
  private static final String READ = AgentToolNames.READ_FILE;

  @Test
  void questionAndReadOnlyWorkspaceUseExactAdmittedTools() {
    for (Set<String> names : List.of(Set.<String>of(), Set.of(READ))) {
      var snapshot = local(names);
      var fixture = new UnifiedHarnessTest();
      var registry = new RunToolRegistry(snapshot);
      if (!names.isEmpty()) {
        registry.add(read());
      }
      var execution =
          new TaskExecutionMiddleware(
              fixture.budgets,
              fixture.history,
              fixture.lease,
              fixture.policy,
              snapshot,
              () -> true,
              Schedulers.immediate(),
              mock(PersonalMemoryStore.class),
              Set.of(),
              null);
      var model =
          fixture.model(
              (messages, tools) -> {
                assertThat(tools)
                    .extracting(tool -> tool.getName())
                    .containsExactlyInAnyOrderElementsOf(names);
                assertThat(messages.getFirst().getTextContent())
                    .contains("本机")
                    .doesNotContain("dontsapp-ref:");
                return fixture.text();
              });
      try (var agent =
          HarnessFactory.agent(
              model,
              new InMemoryAgentStateStore(),
              registry.toolkit(),
              execution,
              null,
              null,
              snapshot,
              Host.LOCAL,
              java.util.Optional.empty())) {
        assertThat(agent.getToolkit().getToolNames()).isEqualTo(names);
        var context = RuntimeContext.builder().userId("owner").sessionId("run").build();
        assertThat(agent.streamEvents("总结", context).collectList().block(Duration.ofSeconds(10)))
            .anyMatch(AgentResultEvent.class::isInstance);
      }
      assertThatThrownBy(() -> TaskToolCatalog.expected(snapshot))
          .isInstanceOf(IllegalStateException.class);
    }
  }

  @Test
  void onlyTheTrustedHostSelectsTheCatalogAndDuplicateToolsNeverOverride() {
    var snapshot = local(Set.of(READ));
    var registry = new RunToolRegistry(snapshot);
    registry.add(read());
    assertThatThrownBy(() -> registry.add(read())).isInstanceOf(IllegalStateException.class);
    assertThatThrownBy(() -> new RunToolRegistry(local(Set.of())).add(read()))
        .isInstanceOf(IllegalStateException.class);
    assertThatThrownBy(() -> TaskToolCatalog.desktop(local(Set.of(AgentToolNames.READ_DOC))))
        .isInstanceOf(IllegalStateException.class);
    assertThatThrownBy(
            () ->
                HarnessFactory.agent(
                    mock(Model.class),
                    new InMemoryAgentStateStore(),
                    new Toolkit(),
                    mock(TaskExecutionMiddleware.class),
                    null,
                    null,
                    snapshot,
                    Host.LOCAL,
                    java.util.Optional.empty()))
        .isInstanceOf(IllegalStateException.class);
  }

  @Test
  void restrictingCloudSandboxDoesNotRetainHostFileAccess() {
    var original = PromptFixtures.snapshot(Set.of(), true, false, false);
    assertThat(original.toolNames()).contains(READ);
    var restricted = original.restrictToReadOnly();
    assertThat(TaskToolCatalog.expected(restricted))
        .doesNotContainAnyElementsOf(AgentToolNames.SANDBOX_NAMES);
  }

  private ToolBase read() {
    return new ToolBase(
        ToolBase.builder()
            .name(READ)
            .description("read file")
            .inputSchema(Map.of("type", "object"))
            .readOnly(true)) {};
  }

  private CapabilitySnapshot local(Set<String> names) {
    return CapabilitySnapshot.builder()
        .schemaVersion(CapabilitySnapshot.CURRENT_SCHEMA_VERSION)
        .taskId("task")
        .admissionGoalRevision(1)
        .toolNames(names)
        .askToolNames(Set.of())
        .artifactKinds(Set.of())
        .mcpScopes(List.of())
        .executionInputs(new ExecutionInputs(List.of(), null, true, List.of()))
        .build();
  }
}
