package com.donts.backend.integration;

import static org.assertj.core.api.Assertions.*;
import static org.mockito.AdditionalAnswers.delegatesTo;
import static org.mockito.Mockito.*;

import com.donts.backend.agent.application.conversation.cloud.ConversationCoordinator;
import com.donts.backend.agent.application.sandbox.cloud.SandboxCommands;
import com.donts.backend.agent.application.sandbox.cloud.SandboxRunArchives;
import com.donts.backend.agent.application.sandbox.cloud.SandboxRuns;
import com.donts.backend.agent.application.sandbox.cloud.WorkspaceCheckpoints;
import com.donts.backend.agent.application.sandbox.cloud.dto.SandboxFailure;
import com.donts.backend.agent.application.sandbox.cloud.dto.SandboxFailureCode;
import com.donts.backend.agent.application.sandbox.cloud.port.SandboxAvailability;
import com.donts.backend.agent.application.sandbox.cloud.port.SandboxControl;
import com.donts.backend.agent.application.sandbox.cloud.port.SandboxStore;
import com.donts.backend.agent.application.sandbox.dto.ExecutionInputs;
import com.donts.backend.agent.application.task.cloud.TaskCoordinator;
import com.donts.backend.agent.application.task.cloud.dto.EnqueueTaskCommand;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.port.TaskFence;
import com.donts.backend.agent.infrastructure.engine.sandbox.SandboxExecution;
import com.donts.backend.agent.infrastructure.sandbox.*;
import com.donts.backend.agent.infrastructure.sandbox.e2b.*;
import com.donts.backend.agent.infrastructure.sandbox.workspace.*;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.identity.api.*;
import java.time.*;
import java.util.*;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.*;

@SpringBootTest(
    webEnvironment = SpringBootTest.WebEnvironment.NONE,
    properties = {"backend.agent.worker-enabled=false", "backend.asset.enabled=true"})
@EnabledIfEnvironmentVariable(named = "TEST_REAL_E2B", matches = "true")
class SandboxRecoveryE2bTest extends ManualTaskRuns {
  @org.springframework.beans.factory.annotation.Autowired
  com.donts.backend.agent.application.model.cloud.ModelProviders modelProviders;

  @Autowired TaskCoordinator tasks;
  @Autowired ConversationCoordinator conversations;
  @Autowired com.donts.backend.agent.application.model.cloud.ModelProfiles profiles;
  @Autowired com.donts.backend.agent.application.serviceconfig.ToolServiceSettings serviceSettings;
  @Autowired TaskFence fence;
  @Autowired SandboxStore store;
  @Autowired IdentityApi identity;
  @Autowired ExecutionIdentity executionIdentity;
  @Autowired SandboxAvailability availability;
  @Autowired E2bControlClient realControl;
  @Autowired E2bRuntime runtime;
  @Autowired SandboxStateVault vault;
  @Autowired SandboxCommands commands;
  @Autowired WorkspaceCheckpoints checkpoints;
  @Autowired WorkspaceFiles files;
  @Autowired SandboxSkillProjector skillProjector;
  @Autowired SandboxRunArchives archives;
  @Autowired Clock clock;
  @Autowired JdbcTemplate jdbc;

  @DynamicPropertySource
  static void environment(DynamicPropertyRegistry registry) {
    SandboxDatabase.configure(registry);
  }

  @Test
  void controlledRenewalFailureRestoresOriginalBytesInNewRealInstance() throws Exception {
    String owner =
        identity
            .initialize(
                "sandbox-recovery-"
                    + UUID.randomUUID().toString().substring(0, 8)
                    + "@example.test",
                "isolated-sandbox-password")
            .id();
    PersonalModelFixture.select(modelProviders, profiles, owner);
    var session = SandboxDatabase.liveSession(owner);
    var service =
        com.donts.backend.agent.application.serviceconfig.dto.ToolServiceSettingsCommand.builder()
            .operationId(UUID.randomUUID().toString())
            .baseRevision(0)
            .enabled(true)
            .apiKey(Objects.requireNonNull(System.getenv("TEST_E2B_API_KEY")))
            .templateId(Objects.requireNonNull(System.getenv("TEST_E2B_TEMPLATE_ID")))
            .build();
    serviceSettings.save(session, "e2b", service);
    String conversation =
        conversations.createConversation(session, UUID.randomUUID().toString(), null, null).id();
    var task =
        tasks.enqueue(
            EnqueueTaskCommand.builder()
                .session(session)
                .conversationId(conversation)
                .operationId(UUID.randomUUID().toString())
                .goal("恢复沙箱")
                .build());
    var lease = claimRun().orElseThrow();
    SandboxControl control = mock(SandboxControl.class, delegatesTo(realControl));
    doThrow(new SandboxFailure(SandboxFailureCode.SANDBOX_VERIFICATION_UNAVAILABLE))
        .when(control)
        .renew(anyString(), anyString(), anyString(), anyInt());
    var runs = new SandboxRuns(fence, store, executionIdentity, availability, control, clock);
    var bridge = new E2bSessionBridge(runtime, runs, store, vault, commands);
    var execution =
        new SandboxExecution(
            bridge,
            files,
            checkpoints,
            runs,
            skillProjector,
            archives,
            null,
            null,
            null,
            null,
            null,
            null,
            null);
    var snapshot =
        CapabilitySnapshot.builder()
            .schemaVersion(CapabilitySnapshot.CURRENT_SCHEMA_VERSION)
            .taskId(task.id())
            .admissionGoalRevision(1)
            .toolNames(Set.of())
            .askToolNames(Set.of())
            .artifactKinds(Set.of())
            .mcpScopes(List.of())
            .skills(List.of())
            .executionInputs(ExecutionInputs.empty())
            .build();
    var demand = execution.demand(lease, snapshot, Set.of());
    String originalId = null;
    String replacementId = null;
    try {
      byte[] content =
          "renewal-recovery-original".getBytes(java.nio.charset.StandardCharsets.UTF_8);
      demand.uploadFile("main.py", content);
      var old = demand.current().orElseThrow();
      originalId = old.getRun().id();
      Instant near = Instant.now().plusSeconds(30);
      jdbc.update(
          "UPDATE agent_sandbox_runs SET deadline=?,payload=jsonb_set(payload,'{deadline}',?::jsonb) WHERE id=?",
          java.sql.Timestamp.from(near),
          JsonUtils.toJson(near),
          originalId);
      assertThatThrownBy(
              () -> old.sandbox().checkRenewal(() -> runs.renewIfNeeded(lease, old.getRun().id())))
          .isInstanceOf(SandboxFailure.class);
      demand.throwIfFailed();
      var replacement = demand.current().orElseThrow();
      replacementId = replacement.getRun().id();
      assertThat(replacementId).isNotEqualTo(originalId);
      assertThat(demand.downloadFile("main.py")).isEqualTo(content);
      assertThat(runs.require(owner, originalId).status()).isEqualTo("closed");
      verify(control).renew(anyString(), anyString(), anyString(), anyInt());
    } finally {
      demand.close();
    }
    assertThat(runs.require(owner, replacementId).status()).isEqualTo("closed");
  }
}
