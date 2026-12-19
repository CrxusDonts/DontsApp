package com.donts.backend.agent.interfaces.http.task;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.task.DelegatedTaskService;
import com.donts.backend.agent.application.task.dto.DelegatedTaskDetailView;
import com.donts.backend.agent.application.task.dto.DelegatedTaskView;
import com.donts.backend.agent.application.task.port.DelegatedTaskStore;
import com.donts.backend.common.dto.ApiResponse;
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
        new DelegatedTasksController(new DelegatedTaskService(store), identity);

    ApiResponse<DelegatedTaskDetailView> detailBody = controller.detail(TASK, CHILD, 3);
    assertThat(detailBody.code()).isEqualTo("success");
    assertThat(detailBody.data()).isEqualTo(detail);

    ApiResponse<DelegatedTaskView> cancelBody = controller.cancel(TASK, CHILD);
    assertThat(cancelBody.code()).isEqualTo("success");
    assertThat(cancelBody.data()).isEqualTo(view);
  }
}
