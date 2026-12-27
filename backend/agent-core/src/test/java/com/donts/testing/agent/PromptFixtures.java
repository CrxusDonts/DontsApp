package com.donts.testing.agent;

import com.donts.backend.agent.application.capability.TaskToolCatalog;
import com.donts.backend.agent.application.mcp.dto.McpScope;
import com.donts.backend.agent.application.sandbox.dto.ExecutionInputs;
import com.donts.backend.agent.application.skill.dto.FrozenSkill;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import java.util.*;

/** 按核心工具目录构造业务快照，不依赖具体宿主或联网服务。 */
public final class PromptFixtures {
  private PromptFixtures() {}

  public static CapabilitySnapshot snapshot(
      Set<String> kinds, boolean sandbox, boolean skills, boolean external) {
    Set<String> names = new HashSet<>(TaskToolCatalog.NON_SANDBOX_TOOLS);
    names.remove(AgentToolNames.MEMORY);
    names.remove(AgentToolNames.DELEGATE_TASKS);
    names.remove(AgentToolNames.MANAGE_SCHEDULE);
    if (kinds.isEmpty()) {
      names.remove(AgentToolNames.RENDER_DIAGRAM);
    }
    if (!external) {
      names.removeAll(AgentToolNames.WEB_NAMES);
      names.removeAll(AgentToolNames.MCP_NAMES);
    }
    if (!skills) {
      names.remove(AgentToolNames.LOAD_SKILL);
    }
    if (sandbox) {
      names.addAll(AgentToolNames.SANDBOX_NAMES);
    }
    Set<String> asks = new HashSet<>(names);
    asks.retainAll(AgentToolNames.WRITES);
    FrozenSkill skill =
        FrozenSkill.builder()
            .id("skill")
            .name("fixture")
            .description("fixture skill")
            .builtin(false)
            .revision(1L)
            .hasFiles(false)
            .pinned(false)
            .build();
    return CapabilitySnapshot.builder()
        .schemaVersion(CapabilitySnapshot.CURRENT_SCHEMA_VERSION)
        .taskId("task")
        .admissionGoalRevision(1)
        .toolNames(names)
        .askToolNames(asks)
        .artifactKinds(kinds)
        .mcpScopes(external ? List.of(org.mockito.Mockito.mock(McpScope.class)) : List.of())
        .skills(skills ? List.of(skill) : List.of())
        .sandboxEnabled(sandbox)
        .executionInputs(ExecutionInputs.empty())
        .build();
  }
}
