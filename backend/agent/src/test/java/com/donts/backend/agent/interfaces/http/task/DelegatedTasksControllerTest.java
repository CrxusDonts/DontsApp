package com.donts.backend.agent.interfaces.http.task;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.task.cloud.DelegatedTaskService;
import com.donts.backend.agent.application.task.cloud.dto.DelegatedTaskDetailView;
import com.donts.backend.agent.application.task.cloud.port.DelegatedInstructions;
import com.donts.backend.agent.application.task.cloud.port.DelegatedTaskStore;
import com.donts.backend.agent.application.task.dto.DelegatedTaskView;
import com.donts.backend.agent.interfaces.http.task.dto.SteerDelegatedTaskRequest;
import com.donts.backend.common.dto.ApiResponse;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.identity.api.ExecutionIdentity;
import java.util.List;
import org.junit.jupiter.api.Test;

class DelegatedTasksControllerTest {
  private static final String OWNER = "00000000-0000-4000-8000-000000000001";
  private static final String TASK = "00000000-0000-4000-8000-000000000002";
  private static final String CHILD = "00000000-0000-4000-8000-000000000003";

  @Test
  void detailAndCancelReturnApiResponseWithTrustedOwner() {
    DelegatedTaskStore store = mock(DelegatedTaskStore.class);
    ExecutionIdentity identity = mock(ExecutionIdentity.class);
    when(identity.capture())
        .thenReturn(new ExecutionIdentity.SessionReference(OWNER, "session-digest"));
    DelegatedTaskView view =
        DelegatedTaskView.builder()
            .id(CHILD)
            .goal("核对细节")
            .role("协议对照")
            .status("cancelled")
            .maxIterations(12)
            .build();
    DelegatedTaskDetailView detail =
        DelegatedTaskDetailView.builder()
            .task(view)
            .context("传入上下文")
            .fullOutput("完整结果")
            .steps(List.of())
            .materials(List.of())
            .build();
    when(store.detail(OWNER, TASK, CHILD, 3)).thenReturn(detail);
    when(store.cancel(OWNER, TASK, CHILD)).thenReturn(view);

    DelegatedTasksController controller =
        new DelegatedTasksController(
            new DelegatedTaskService(store, mock(DelegatedInstructions.class)), identity);

    ApiResponse<DelegatedTaskDetailView> detailBody = controller.detail(TASK, CHILD, 3);
    assertThat(detailBody.code()).isEqualTo("success");
    assertThat(detailBody.data()).isEqualTo(detail);

    ApiResponse<DelegatedTaskView> cancelBody = controller.cancel(TASK, CHILD);
    assertThat(cancelBody.code()).isEqualTo("success");
    assertThat(cancelBody.data()).isEqualTo(view);
  }

  @Test
  void steerUsesAuthenticatedOwnerAndOperationKeyAndPreservesFullUserText() {
    DelegatedInstructions instructions = mock(DelegatedInstructions.class);
    DelegatedTaskService service =
        new DelegatedTaskService(mock(DelegatedTaskStore.class), instructions);
    ExecutionIdentity identity = mock(ExecutionIdentity.class);
    when(identity.capture()).thenReturn(new ExecutionIdentity.SessionReference(OWNER, "digest"));
    DelegatedTasksController controller = new DelegatedTasksController(service, identity);
    String operation = "00000000-0000-4000-8000-000000000004";
    String content = "补充 📖";
    DelegatedTaskView current =
        DelegatedTaskView.builder().id(CHILD).status("running").goal("核对出处").build();
    when(instructions.steer(OWNER, TASK, CHILD, operation, content)).thenReturn(current);
    SteerDelegatedTaskRequest request =
        JsonUtils.fromJson(
            """
            {"operationId":"00000000-0000-4000-8000-000000000004","content":"补充 📖"}
            """,
            SteerDelegatedTaskRequest.class);
    ApiResponse<DelegatedTaskView> response = controller.steer(TASK, CHILD, request);
    assertThat(response.code()).isEqualTo("success");
    assertThat(response.data()).isEqualTo(current);
    assertThat(JsonUtils.toJson(response))
        .contains("\"status\":\"running\"")
        .doesNotContain("digest", content);
  }

  @Test
  void steerRejectsBlankInvalidOrOversizedContentBeforeReadingJob() {
    DelegatedInstructions instructions = mock(DelegatedInstructions.class);
    DelegatedTaskService service =
        new DelegatedTaskService(mock(DelegatedTaskStore.class), instructions);
    for (String invalid : List.of("", "   ", "a" + (char) 0, "📖".repeat(4097))) {
      assertThatThrownBy(() -> service.steer(OWNER, TASK, CHILD, OWNER, invalid))
          .isInstanceOf(BusinessException.class);
    }
    assertThatThrownBy(() -> service.steer(OWNER, TASK, CHILD, "not-uuid", "补充"))
        .isInstanceOf(BusinessException.class);
    verifyNoInteractions(instructions);
  }
}
