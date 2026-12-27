package com.donts.backend.agent.application.task.cloud;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.ArgumentMatchers.isNull;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.capability.cloud.port.CapabilityStore;
import com.donts.backend.agent.application.conversation.cloud.port.ConversationStore;
import com.donts.backend.agent.application.model.cloud.port.SessionModelAdmission;
import com.donts.backend.agent.application.task.cloud.dto.QueueAction;
import com.donts.backend.agent.application.task.cloud.dto.TaskView;
import com.donts.backend.agent.application.task.cloud.policy.port.ExecutionPolicyAccess;
import com.donts.backend.agent.application.task.cloud.port.TaskStore;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.agent.infrastructure.persistence.approval.ApprovalMapper;
import com.donts.backend.agent.infrastructure.persistence.conversation.ConversationEvents;
import com.donts.backend.agent.infrastructure.persistence.conversation.ConversationMapper;
import com.donts.backend.agent.infrastructure.persistence.task.MybatisTaskStore;
import com.donts.backend.agent.infrastructure.persistence.task.TaskMapper;
import com.donts.backend.agent.infrastructure.persistence.task.TaskRow;
import com.donts.backend.agent.infrastructure.persistence.task.TaskStreamMapper;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import java.lang.reflect.Constructor;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.ObjectProvider;

/** 验证排队任务撤回（nullable {@code targetGoalRevision}）在编排层与持久化层之间不触发拆箱空指针。 */
class TaskControlOrchestratorQueueActionTest {
  @Test
  void withdrawPassesNullTargetGoalRevisionWithoutUnboxingNpe() throws Exception {
    String ownerId = "owner-1";
    String convId = UUID.randomUUID().toString();
    String taskId = UUID.randomUUID().toString();
    String opId = UUID.randomUUID().toString();
    SessionReference session = new SessionReference(ownerId, "digest-1");

    TaskMapper taskMapper = mock(TaskMapper.class);
    ConversationMapper conversationMapper = mock(ConversationMapper.class);
    ApprovalMapper approvalMapper = mock(ApprovalMapper.class);
    ConversationEvents events = mock(ConversationEvents.class);

    TaskRow source = new TaskRow();
    source.setId(taskId);
    source.setConversationId(convId);
    source.setOwnerId(ownerId);
    source.setGoal("排队补充需求");
    source.setGoalRevision(1L);
    source.setFence(0L);
    source.setSessionDigest("digest-1");
    source.setStatus(TaskStatus.QUEUED.getCode());

    TaskRow cancelled = new TaskRow();
    cancelled.setId(taskId);
    cancelled.setConversationId(convId);
    cancelled.setOwnerId(ownerId);
    cancelled.setGoal("排队补充需求");
    cancelled.setGoalRevision(1L);
    cancelled.setFence(0L);
    cancelled.setStatus(TaskStatus.CANCELLED.getCode());

    when(taskMapper.task(ownerId, taskId)).thenReturn(source, source, cancelled, cancelled);
    when(conversationMapper.lockConversation(ownerId, convId)).thenReturn(convId);
    when(taskMapper.markQueueDisposition(ownerId, taskId, 1L, "removed")).thenReturn(1);
    when(taskMapper.casUpdateTask(
            eq(taskId),
            eq(ownerId),
            eq(1L),
            eq(0L),
            eq("排队补充需求"),
            eq(1L),
            eq("cancelled"),
            eq(0L),
            eq("digest-1"),
            anyInt(),
            isNull(),
            isNull(),
            eq(true)))
        .thenReturn(1);

    Class<?> controlRepoClass =
        Class.forName(
            "com.donts.backend.agent.infrastructure.persistence.task.TaskControlRepository");
    Constructor<?> controlCtor =
        controlRepoClass.getDeclaredConstructor(
            TaskMapper.class,
            ConversationMapper.class,
            TaskStreamMapper.class,
            ConversationEvents.class,
            ApprovalMapper.class,
            com.donts.backend.agent.application.task.cloud.port.TaskViewHydrator.class,
            Class.forName(
                "com.donts.backend.agent.infrastructure.persistence.task.TaskDeliveryStore"));
    controlCtor.setAccessible(true);
    Object controlRepo =
        controlCtor.newInstance(
            taskMapper,
            conversationMapper,
            mock(TaskStreamMapper.class),
            events,
            approvalMapper,
            null,
            null);

    Constructor<MybatisTaskStore> storeCtor =
        MybatisTaskStore.class.getDeclaredConstructor(
            TaskMapper.class,
            ApprovalMapper.class,
            com.donts.backend.agent.application.task.cloud.port.TaskViewHydrator.class,
            Class.forName(
                "com.donts.backend.agent.infrastructure.persistence.task.TaskAdmissionRepository"),
            controlRepoClass,
            Class.forName(
                "com.donts.backend.agent.infrastructure.persistence.task.TaskLeaseCoordinator"),
            Class.forName(
                "com.donts.backend.agent.infrastructure.persistence.task.TaskDeliveryStore"));
    storeCtor.setAccessible(true);
    TaskStore taskStore =
        storeCtor.newInstance(taskMapper, approvalMapper, null, null, controlRepo, null, null);

    @SuppressWarnings("unchecked")
    ObjectProvider<
            com.donts.backend.agent.application.conversation.cloud.port
                .ConversationContextUsageResolver>
        usageResolver = mock(ObjectProvider.class);

    TaskControlOrchestrator orchestrator =
        new TaskControlOrchestrator(
            taskStore,
            mock(ConversationStore.class),
            mock(CapabilityStore.class),
            mock(ExecutionPolicyAccess.class),
            mock(SessionModelAdmission.class),
            usageResolver,
            null);

    QueueAction withdraw = new QueueAction(opId, 1L, "withdraw", null, null);
    TaskView result = orchestrator.queueAction(session, taskId, withdraw);

    assertThat(result.status()).isEqualTo(TaskStatus.CANCELLED.getCode());
    verify(taskMapper).insertQueueAction(taskId, opId, "queue_withdraw", 1L, null, null);
  }
}
