package com.donts.backend.agent.infrastructure.engine;

import static org.assertj.core.api.Assertions.assertThat;

import com.donts.backend.agent.application.sandbox.dto.ExecutionInputs;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import io.agentscope.core.permission.PermissionContextState;
import java.util.List;
import java.util.Set;
import org.junit.jupiter.api.Test;

class HarnessPermissionsTest {
  @Test
  void harnessAllowsOnlyFrozenToolsAndLeavesBusinessApprovalToTheHost() {
    Set<String> tools =
        Set.of(
            AgentToolNames.READ_DOC,
            AgentToolNames.WRITE_DOC,
            AgentToolNames.EDIT_DOC,
            AgentToolNames.CAPTURE,
            AgentToolNames.MCP_CALL,
            AgentToolNames.ASK_USER);
    CapabilitySnapshot snapshot =
        CapabilitySnapshot.builder()
            .schemaVersion(CapabilitySnapshot.CURRENT_SCHEMA_VERSION)
            .taskId("task-1")
            .admissionGoalRevision(1)
            .toolNames(tools)
            .askToolNames(AgentToolNames.approvalsFor(tools))
            .artifactKinds(Set.of())
            .mcpScopes(List.of())
            .skills(List.of())
            .sandboxEnabled(false)
            .executionInputs(ExecutionInputs.empty())
            .build();

    PermissionContextState permissions = HarnessFactory.permissions(snapshot);
    assertThat(permissions.getAskRules()).isEmpty();
    assertThat(permissions.getDenyRules()).isEmpty();
    assertThat(permissions.getAllowRules().keySet()).containsExactlyInAnyOrderElementsOf(tools);
    for (String name : tools) {
      assertThat(permissions.getAllowRules().get(name)).isNotEmpty();
    }
  }
}
