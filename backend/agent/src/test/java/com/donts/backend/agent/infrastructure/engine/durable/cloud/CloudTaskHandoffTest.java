package com.donts.backend.agent.infrastructure.engine.durable.cloud;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.infrastructure.persistence.task.TaskHandoffRow;
import com.donts.backend.agent.infrastructure.persistence.task.TaskMapper;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.SessionSpec;
import io.agentscope.durable.DurableTypes.ThreadKey;
import io.agentscope.durable.SessionBackend;
import java.util.ArrayList;
import java.util.List;
import org.junit.jupiter.api.Test;

class CloudTaskHandoffTest {
  @Test
  void aFullPageOfBrokenSessionsDoesNotBlockOtherAccountsOrReorderOneConversation() {
    TaskMapper tasks = mock(TaskMapper.class);
    SessionBackend backend = mock(SessionBackend.class);
    List<TaskHandoffRow> bad = new ArrayList<>();
    for (int index = 0; index < TaskMapper.HANDOFF_PAGE_SIZE; index++) {
      String id = "a-%03d".formatted(index);
      bad.add(row("broken", id, id));
    }
    TaskHandoffRow first = row("blocked", "b", "first");
    TaskHandoffRow second = row("blocked", "b", "second");
    TaskHandoffRow other = row("another", "c", "third");
    when(tasks.pendingHandoffs("")).thenReturn(bad);
    when(tasks.pendingHandoffs(bad.getLast().conversationId()))
        .thenReturn(List.of(first, second, other));
    when(backend.create(any()))
        .thenAnswer(
            invocation -> {
              SessionSpec session = invocation.getArgument(0);
              if (!session.key().namespace().equals("another")) {
                throw new IllegalStateException("unavailable");
              }
              return null;
            });

    new CloudTaskHandoff(tasks, backend).flush();

    verify(tasks).acknowledgeHandoff(other);
    verify(tasks, never()).acknowledgeHandoff(first);
    verify(tasks, never()).acknowledgeHandoff(second);
    verify(backend)
        .create(new SessionSpec(new SessionKey("blocked", "b"), CloudTaskHandoff.BINDING, null));
    verify(backend)
        .submit(eq(new ThreadKey(new SessionKey("another", "c"), "main")), eq("third:1"), any());
  }

  private static TaskHandoffRow row(String owner, String chat, String id) {
    return TaskHandoffRow.builder()
        .id(id)
        .ownerId(owner)
        .conversationId(chat)
        .budgetEpoch(1)
        .goalRevision(1)
        .status("queued")
        .build();
  }
}
