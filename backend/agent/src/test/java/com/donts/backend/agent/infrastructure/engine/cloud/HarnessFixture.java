package com.donts.backend.agent.infrastructure.engine.cloud;

import static org.mockito.Mockito.*;

import com.donts.backend.agent.application.execution.port.ExecutionHistoryStore;
import com.donts.backend.agent.application.model.cloud.ModelProfiles;
import com.donts.backend.agent.application.model.cloud.TaskModelSelections;
import com.donts.backend.agent.application.model.cloud.dto.ConversationModelSelection;
import com.donts.backend.agent.application.model.cloud.dto.ModelSelection;
import com.donts.backend.agent.application.model.cloud.port.TaskModelSelectionStore;
import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.model.dto.ModelView;
import com.donts.backend.agent.application.sandbox.dto.ExecutionInputs;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.ExecutionBudgetRemaining;
import com.donts.backend.agent.application.task.dto.ExecutionPolicySnapshot;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.TaskBudgetStore;
import com.donts.backend.agent.infrastructure.engine.HarnessFactory;
import com.donts.backend.agent.infrastructure.engine.RunBindings;
import com.donts.backend.agent.infrastructure.engine.TaskExecutionMiddleware;
import com.donts.backend.agent.infrastructure.engine.model.AgentModelGate;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.agent.infrastructure.engine.model.provider.AgentModelFactory;
import com.donts.backend.agent.infrastructure.engine.sandbox.SandboxToolBindings;
import com.donts.backend.agent.infrastructure.sandbox.ManagedSandbox;
import com.donts.backend.identity.api.ExecutionIdentity;
import com.donts.testing.agent.provider.ModelTestFactory;
import io.agentscope.core.model.Model;
import io.agentscope.core.state.AgentStateStore;
import io.agentscope.core.tool.ToolCallParam;
import io.agentscope.core.tool.Toolkit;
import io.agentscope.harness.agent.HarnessAgent;
import java.util.List;
import java.util.Optional;
import java.util.Set;
import java.util.function.Consumer;
import reactor.core.scheduler.Schedulers;

/** 使用正式的模型选择、预算绑定与 Harness；仅替换宿主存储和模型供应商。 */
public record HarnessFixture(
    RunLease lease,
    ExecutionPolicySnapshot policy,
    TaskBudgetStore budgets,
    ExecutionHistoryStore history) {
  public SelectedTaskModel selected(Model provider) {
    var factory = ModelTestFactory.mockProvider();
    when(factory.createBound(any(), any())).thenReturn(provider);
    return selected(factory);
  }

  SelectedTaskModel selected(AgentModelFactory factory) {
    var store = mock(TaskModelSelectionStore.class);
    var profiles = mock(ModelProfiles.class);
    var identity = mock(ExecutionIdentity.class);
    var selection = new ModelSelection("personal", policy.modelId(), policy.modelVersion(), 1L, 1);
    when(identity.isActive(
            new ExecutionIdentity.SessionReference(lease.ownerId(), lease.sessionDigest())))
        .thenReturn(true);
    when(store.current(lease.ownerId(), lease.conversationId()))
        .thenReturn(Optional.of(new ConversationModelSelection(1, selection)));
    when(profiles.resolveForDispatch(lease.ownerId(), selection))
        .thenReturn(
            new ModelView(policy.modelId(), "fixture", policy.modelVersion(), true, "responses"));
    when(profiles.optionsForDispatch(lease.ownerId(), selection))
        .thenReturn(policy.initialOptions());
    var requests = new TaskModelSelections(store, profiles, budgets, history, identity);
    var model = new SelectedTaskModel(requests, factory, lease);
    model.setModelGate(new AgentModelGate());
    return model;
  }

  public TaskExecutionMiddleware middleware(CapabilitySnapshot snapshot) {
    return new TaskExecutionMiddleware(
        budgets,
        history,
        lease,
        policy,
        snapshot,
        () -> true,
        Schedulers.immediate(),
        Set.of(),
        null);
  }

  public static HarnessAgent minimal(Model provider, AgentStateStore state) {
    var lease = new RunLease("task", "task", "conversation", "owner", "session", 1, 1, null);
    var policy =
        ExecutionPolicySnapshot.builder()
            .ownerId(lease.ownerId())
            .taskId(lease.taskId())
            .modelId("model")
            .modelVersion("version")
            .initialOptions(ModelExecutionOptions.defaults())
            .build();
    var budgets = mock(TaskBudgetStore.class);
    when(budgets.remaining(lease)).thenReturn(new ExecutionBudgetRemaining(120_000, 8));
    var fixture = new HarnessFixture(lease, policy, budgets, mock(ExecutionHistoryStore.class));
    return fixture.empty(fixture.selected(provider), state);
  }

  public HarnessAgent empty(SelectedTaskModel model, AgentStateStore state) {
    var snapshot =
        CapabilitySnapshot.builder()
            .schemaVersion(CapabilitySnapshot.CURRENT_SCHEMA_VERSION)
            .taskId(lease.taskId())
            .admissionGoalRevision(1)
            .toolNames(Set.of())
            .askToolNames(Set.of())
            .artifactKinds(Set.of())
            .mcpScopes(List.of())
            .executionInputs(new ExecutionInputs(List.of(), "UTC", true, List.of()))
            .build();
    return HarnessFactory.agent(
        model,
        state,
        new Toolkit(),
        middleware(snapshot),
        null,
        null,
        snapshot,
        RunBindings.Host.LOCAL,
        Optional.empty());
  }

  public HarnessAgent cloud(
      Model provider, AgentStateStore state, Toolkit toolkit, CapabilitySnapshot snapshot) {
    return HarnessFactory.agent(
        selected(provider),
        state,
        toolkit,
        middleware(snapshot),
        null,
        null,
        snapshot,
        RunBindings.Host.CLOUD,
        Optional.empty());
  }

  public HarnessAgent sandbox(
      Model provider,
      AgentStateStore state,
      Toolkit toolkit,
      ManagedSandbox sandbox,
      Consumer<ToolCallParam> beforeSandboxIo,
      CapabilitySnapshot snapshot) {
    var config =
        SandboxToolBindings.BindingConfig.builder()
            .beforeSandboxIo(beforeSandboxIo)
            .fatal(sandbox::recordFatal)
            .checkFatal(sandbox::throwIfFailed)
            .frozenSkills(snapshot.skills())
            .build();
    var remote =
        RunBindings.Sandbox.builder()
            .environment(sandbox)
            .workspace(new Toolkit())
            .beforeCheckpoint(() -> {})
            .checkHealthy(sandbox::throwIfFailed)
            .afterBatch(() -> {})
            .bindFiles(files -> SandboxToolBindings.bind(files, config))
            .build();
    return HarnessFactory.agent(
        selected(provider),
        state,
        toolkit,
        middleware(snapshot),
        null,
        null,
        snapshot,
        RunBindings.Host.CLOUD,
        Optional.of(remote));
  }
}
