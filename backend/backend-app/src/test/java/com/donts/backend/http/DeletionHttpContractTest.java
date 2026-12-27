package com.donts.backend.http;

import static org.mockito.Mockito.doNothing;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.donts.backend.agent.application.conversation.cloud.ConversationCompactionService;
import com.donts.backend.agent.application.conversation.cloud.ConversationMessageService;
import com.donts.backend.agent.application.task.cloud.AgentService;
import com.donts.backend.agent.interfaces.http.conversation.AgentController;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.configuration.BackendConfiguration;
import com.donts.backend.identity.api.CurrentActor;
import com.donts.backend.identity.api.IdentityApi;
import com.donts.backend.knowledge.application.trash.TrashService;
import com.donts.backend.knowledge.interfaces.http.trash.TrashController;
import org.junit.jupiter.api.Test;
import org.springframework.http.converter.json.JacksonJsonHttpMessageConverter;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

class DeletionHttpContractTest {
  private final TrashService trash = mock(TrashService.class);
  private final CurrentActor actor = mock(CurrentActor.class);
  private final AgentService agent = mock(AgentService.class);
  private final ConversationMessageService messages = mock(ConversationMessageService.class);
  private final ConversationCompactionService compactions =
      mock(ConversationCompactionService.class);

  private final MockMvc mvc =
      MockMvcBuilders.standaloneSetup(
              new TrashController(trash, actor), new AgentController(agent, messages, compactions))
          .setMessageConverters(new JacksonJsonHttpMessageConverter(JsonUtils.sharedMapper()))
          .setControllerAdvice(new ApiErrors(), new RequestBodyLimit())
          .addInterceptors(BackendConfiguration.apiInterceptor(actor, mock(IdentityApi.class)))
          .build();

  @Test
  void trashDeleteReturns200Or404ThroughApiErrors() throws Exception {
    when(actor.requireUserId()).thenReturn("alice");
    doNothing().when(trash).deletePermanently("alice", "doc-trashed");
    doThrow(new BusinessException(ErrorCode.NOT_FOUND))
        .when(trash)
        .deletePermanently("alice", "doc-active");

    mvc.perform(delete("/api/v1/trash/doc-trashed"))
        .andExpect(status().isOk())
        .andExpect(header().string("Cache-Control", "no-store"))
        .andExpect(jsonPath("$.code").value("success"))
        .andExpect(jsonPath("$.data").doesNotExist());
    verify(trash).deletePermanently("alice", "doc-trashed");

    mvc.perform(delete("/api/v1/trash/doc-active"))
        .andExpect(status().isNotFound())
        .andExpect(jsonPath("$.code").value("not_found"));
  }

  @Test
  void conversationDeleteReturns200Or404Or409ConversationBusy() throws Exception {
    doNothing().when(agent).deleteConversation("conv-idle");
    doThrow(new BusinessException(ErrorCode.NOT_FOUND)).when(agent).deleteConversation("conv-none");
    doThrow(new BusinessException(ErrorCode.AGENT_CONVERSATION_BUSY))
        .when(agent)
        .deleteConversation("conv-busy");

    mvc.perform(delete("/api/v1/agent/conversations/conv-idle"))
        .andExpect(status().isOk())
        .andExpect(header().string("Cache-Control", "no-store"))
        .andExpect(jsonPath("$.code").value("success"))
        .andExpect(jsonPath("$.data").doesNotExist());

    mvc.perform(delete("/api/v1/agent/conversations/conv-none"))
        .andExpect(status().isNotFound())
        .andExpect(jsonPath("$.code").value("not_found"));

    mvc.perform(delete("/api/v1/agent/conversations/conv-busy"))
        .andExpect(status().isConflict())
        .andExpect(jsonPath("$.code").value("conversation_busy"))
        .andExpect(jsonPath("$.data").doesNotExist());
  }
}
