package com.donts.backend.agent.infrastructure.engine.cloud;

import static com.donts.testing.agent.provider.ModelTransportFixture.endpoint;
import static com.donts.testing.agent.provider.ModelTransportFixture.server;
import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.*;

import com.donts.backend.agent.application.approval.dto.OperationReceipt;
import com.donts.backend.agent.application.approval.dto.ProposalResolution;
import com.donts.backend.agent.application.approval.port.ApprovalStore;
import com.donts.backend.agent.application.model.dto.ModelConfiguration;
import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.model.dto.ModelRequestBinding;
import com.donts.backend.agent.application.model.dto.ModelView;
import com.donts.backend.agent.application.model.port.TaskModelRequestPort;
import com.donts.backend.agent.application.task.dto.ExecutionBudgetRemaining;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.infrastructure.engine.approval.ApprovalResumption;
import com.donts.backend.agent.infrastructure.engine.model.AgentModelGate;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.common.json.JsonUtils;
import com.donts.testing.agent.provider.ModelTestFactory;
import io.agentscope.core.message.AssistantMessage;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.message.ToolCallState;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.model.GenerateOptions;
import io.agentscope.core.state.AgentState;
import io.agentscope.core.state.InMemoryAgentStateStore;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;

class ApprovedDocumentTransportTest {
  @Test
  void approvedDocumentReceiptReachesOfficialResponsesWithOriginalCallId() throws Exception {
    var request = new AtomicReference<Map>();
    var server = server();
    server.createContext(
        "/responses",
        exchange -> {
          request.set(
              JsonUtils.fromJson(
                  new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8),
                  Map.class));
          var response =
              Map.of(
                  "id",
                  "r",
                  "created_at",
                  1,
                  "model",
                  "model-a",
                  "output",
                  List.of(),
                  "status",
                  "completed");
          byte[] body =
              ("data: "
                      + JsonUtils.toJson(Map.of("type", "response.completed", "response", response))
                      + "\n\ndata: [DONE]\n\n")
                  .getBytes(StandardCharsets.UTF_8);
          exchange.getResponseHeaders().add("Content-Type", "text/event-stream");
          exchange.sendResponseHeaders(200, body.length);
          exchange.getResponseBody().write(body);
          exchange.close();
        });
    server.start();
    try {
      var call =
          ToolUseBlock.builder()
              .id("call-receipt")
              .name("apply_document_candidate")
              .input(Map.of("candidateRef", "ref"))
              .content("{}")
              .state(ToolCallState.SUBMITTED)
              .build();
      var state =
          AgentState.builder()
              .userId("owner")
              .sessionId("run")
              .context(List.of(new AssistantMessage("DontsApp", call)))
              .build();
      var stateStore = new InMemoryAgentStateStore();
      stateStore.save("owner", "run", "agent_state", state);
      var lease = RunLease.builder().ownerId("owner").runId("run").goalRevision(1).build();
      var receipt =
          OperationReceipt.builder()
              .action("document_create")
              .targetId("document-real-INJECTION_MARKER")
              .operationId("operation-real")
              .revision(7)
              .resultHash("hash-real")
              .changedBlockIds(List.of())
              .build();
      var approvals = mock(ApprovalStore.class);
      when(approvals.resolutions(lease, List.of("call-receipt")))
          .thenReturn(
              List.of(
                  ProposalResolution.builder()
                      .proposalId("proposal")
                      .callId("call-receipt")
                      .goalRevision(1L)
                      .status("applied")
                      .receipt(receipt)
                      .build()));
      var returned =
          InitialInputFixture.resume(
              new ApprovalResumption(approvals, null), lease, stateStore, List.of());
      var config =
          ModelConfiguration.builder()
              .apiStyle("responses")
              .id("v")
              .ownerId("owner")
              .modelName("model-a")
              .baseUrl(endpoint(server))
              .enabled(true)
              .credential("cipher")
              .build();
      var factory = ModelTestFactory.factory(config, "synthetic");
      var selections = mock(TaskModelRequestPort.class);
      var binding =
          ModelRequestBinding.builder()
              .remaining(new ExecutionBudgetRemaining(600000, 100))
              .ownerId("owner")
              .requestId("r")
              .model(new ModelView("a", "A", "v", true, "responses"))
              .options(ModelExecutionOptions.defaults())
              .dispatchAllowed(true)
              .build();
      when(selections.beginRequest(any(), anyString(), eq(false))).thenReturn(binding);
      var model = new SelectedTaskModel(selections, factory, lease);
      model.setModelGate(new AgentModelGate());
      var assistant = Msg.builder().role(MsgRole.ASSISTANT).content(call).build();
      model.stream(
              List.of(assistant, returned.getFirst()), List.of(), GenerateOptions.builder().build())
          .collectList()
          .block(Duration.ofSeconds(10));
      var input = (List<Map>) request.get().get("input");
      var result =
          input.stream()
              .filter(item -> "function_call_output".equals(item.get("type")))
              .findFirst()
              .orElseThrow();
      assertThat(result).containsEntry("call_id", "call-receipt");
      assertThat(String.valueOf(result.get("output")))
          .contains("document-real-INJECTION_MARKER", "operation-real", "hash-real", "7");
      var payload = JsonUtils.fromJson(String.valueOf(result.get("output")), Map.class);
      assertThat(payload).containsEntry("status", "applied");
      assertThat(payload).containsKey("receipt");
    } finally {
      server.stop(0);
    }
  }
}
