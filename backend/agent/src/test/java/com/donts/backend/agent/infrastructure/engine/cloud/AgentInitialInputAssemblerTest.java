package com.donts.backend.agent.infrastructure.engine.cloud;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.execution.dto.ExecutionItem;
import com.donts.backend.agent.application.execution.dto.ExecutionItemKind;
import com.donts.backend.agent.application.execution.dto.ExecutionItemPage;
import com.donts.backend.agent.application.execution.dto.ExecutionItemStatus;
import com.donts.backend.agent.application.execution.port.ExecutionHistoryStore;
import com.donts.backend.agent.application.material.port.TaskMaterialStore;
import com.donts.backend.agent.application.sandbox.dto.ExecutionInputs;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.infrastructure.engine.context.cloud.OutputInputMessages;
import com.donts.backend.agent.infrastructure.engine.trace.ExecutionMessages;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

class AgentInitialInputAssemblerTest {
  @ParameterizedTest
  @ValueSource(booleans = {false, true})
  void appendsTruncationSummaryOnlyForTheInterruptedGoalRevision(boolean first) {
    RunLease lease =
        RunLease.builder()
            .ownerId("owner")
            .conversationId("conv")
            .taskId("task-resume")
            .runId("run-2")
            .goalRevision(3L)
            .fencing(2L)
            .build();
    ExecutionHistoryStore history = mock(ExecutionHistoryStore.class);
    String truncationNote = "[输出上限截断] 上次生成在 `dontsapp-timeline` 代码块内达到单次输出上限被中断。";
    ExecutionItem matching =
        ExecutionItem.builder()
            .taskId(lease.taskId())
            .callId(ExecutionMessages.maxTokensCallPrefix(3L) + "abc")
            .kind(ExecutionItemKind.MESSAGE.getCode())
            .status(ExecutionItemStatus.INTERRUPTED.getCode())
            .preview(truncationNote)
            .build();
    when(history.executionItems("owner", "task-resume", null))
        .thenReturn(new ExecutionItemPage(List.of(matching), null));

    var assembler =
        new AgentInitialInputAssembler(
            mock(OutputInputMessages.class), mock(TaskMaterialStore.class), history);
    List<Msg> resumed = new ArrayList<>();
    assembler.append(runInput(lease), resumed, first, null);
    assertThat(resumed).hasSize(1);
    assertThat(resumed.getFirst().getRole()).isEqualTo(MsgRole.USER);
    assertThat(resumed.getFirst().getTextContent()).isEqualTo(truncationNote);

    List<Msg> changed = new ArrayList<>();
    assembler.append(runInput(lease.toBuilder().goalRevision(4L).build()), changed, first, null);
    assertThat(changed).isEmpty();
  }

  private static RunInput runInput(RunLease lease) {
    CapabilitySnapshot snapshot =
        CapabilitySnapshot.builder()
            .schemaVersion(CapabilitySnapshot.CURRENT_SCHEMA_VERSION)
            .taskId(lease.taskId())
            .admissionGoalRevision(lease.goalRevision())
            .toolNames(Set.of())
            .askToolNames(Set.of())
            .artifactKinds(Set.of())
            .mcpScopes(List.of())
            .sandboxEnabled(true)
            .executionInputs(ExecutionInputs.empty())
            .build();
    return RunInput.builder().lease(lease).capabilities(snapshot).build();
  }
}
