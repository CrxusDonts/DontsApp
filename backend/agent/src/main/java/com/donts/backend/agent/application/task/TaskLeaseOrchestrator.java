package com.donts.backend.agent.application.task;

import com.donts.backend.agent.application.capability.port.CapabilityStore;
import com.donts.backend.agent.application.conversation.dto.ConversationContextSnapshot;
import com.donts.backend.agent.application.conversation.dto.ConversationContextUsage;
import com.donts.backend.agent.application.conversation.dto.FrozenConversationContext;
import com.donts.backend.agent.application.conversation.dto.VisibleWorkRef;
import com.donts.backend.agent.application.conversation.port.ConversationContextUsageResolver;
import com.donts.backend.agent.application.conversation.port.ConversationWorkingSetStore;
import com.donts.backend.agent.application.conversation.port.TaskContextFreezer;
import com.donts.backend.agent.application.mcp.port.ExternalActionStore;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.application.task.dto.ClaimedRunCandidate;
import com.donts.backend.agent.application.task.dto.ExecutionPolicySnapshot;
import com.donts.backend.agent.application.task.dto.ExpiredTaskRecoveryItem;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunInputBase;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.dto.TaskCompletedForTitleEvent;
import com.donts.backend.agent.application.task.dto.TaskFinishCommit;
import com.donts.backend.agent.application.task.dto.TaskQueueWakeRequestedEvent;
import com.donts.backend.agent.application.task.dto.TaskRunBinding;
import com.donts.backend.agent.application.task.policy.port.ExecutionPolicyAccess;
import com.donts.backend.agent.application.task.port.TaskStore;
import com.donts.backend.agent.domain.task.model.DeliveryAssessment;
import com.donts.backend.agent.domain.task.model.HistoryWindow;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import java.util.List;
import java.util.Optional;
import lombok.RequiredArgsConstructor;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

/**
 * 框架执行权绑定、运行输入组装、终结事务协调及过期待批提案处理。
 */
@Component
@RequiredArgsConstructor
public class TaskLeaseOrchestrator {
  /** 任务纯持久化端口。 */
  private final TaskStore tasks;

  /** 任务能力快照读取端口。 */
  private final CapabilityStore capabilityStore;

  /** 预算周期执行策略存储端口。 */
  private final ExecutionPolicyAccess executionPolicies;

  /** 任务领取时冻结会话历史与工作集端口。 */
  private final TaskContextFreezer contextFreezer;

  /** 冻结工作集读取端口。 */
  private final ConversationWorkingSetStore workingSets;

  /** 可选注入的外部 MCP 操作入队端口（用于 Bypass 自动入队）。 */
  private final ObjectProvider<ExternalActionStore> externalActions;

  /** 可选注入的实时会话上下文占用解析端口。 */
  private final ObjectProvider<ConversationContextUsageResolver> contextUsageResolver;

  /** 应用事件发布器（队列唤醒与首轮自动标题触发）。 */
  private final ApplicationEventPublisher eventPublisher;

  @Transactional
  public Optional<RunLease> bindRun(TaskRunBinding binding) {
    Optional<ClaimedRunCandidate> claimed = tasks.bindTaskForRun(binding);
    if (claimed.isEmpty()) {
      return Optional.empty();
    }
    ClaimedRunCandidate candidate = claimed.get();
    Optional<FrozenConversationContext> existing =
        workingSets.frozen(candidate.ownerId(), candidate.taskId(), candidate.goalRevision());
    if (existing.isPresent()) {
      return Optional.of(tasks.recordClaimedRun(candidate, existing.get().history()));
    }
    HistoryWindow history =
        contextFreezer != null
            ? contextFreezer.freezeHistory(
                candidate.ownerId(), candidate.conversationId(), candidate.historyCandidates())
            : HistoryWindow.freeze(List.of());
    if (contextFreezer != null) {
      FrozenConversationContext context =
          contextFreezer.freezeForTask(
              candidate.ownerId(),
              candidate.conversationId(),
              candidate.taskId(),
              candidate.goalRevision(),
              history);
      history = context.history();
    }
    return Optional.of(tasks.recordClaimedRun(candidate, history));
  }

  @Transactional(readOnly = true)
  public RunInput loadRunInput(RunLease lease) {
    RunInputBase base = tasks.loadRunInputBase(lease);
    ExecutionPolicySnapshot policy =
        executionPolicies
            .find(lease.ownerId(), lease.taskId(), base.budgetEpoch())
            .orElseThrow(() -> new IllegalStateException("Missing current execution policy"));
    CapabilitySnapshot capabilities =
        capabilityStore
            .find(lease.ownerId(), lease.taskId())
            .orElseThrow(() -> new IllegalStateException("Missing task capability snapshot"));
    Optional<FrozenConversationContext> frozen =
        workingSets.frozen(lease.ownerId(), lease.taskId(), lease.goalRevision());
    HistoryWindow history =
        frozen.map(FrozenConversationContext::history).orElse(HistoryWindow.freeze(List.of()));
    List<VisibleWorkRef> visibleRefs =
        frozen
            .map(FrozenConversationContext::workingSet)
            .map(ConversationContextSnapshot::refs)
            .orElse(List.of());
    return RunInput.builder()
        .lease(lease)
        .goal(base.goal())
        .modelId(base.modelId())
        .modelVersion(base.modelVersion())
        .history(history)
        .visibleRefs(visibleRefs)
        .background(base.background())
        .previousOutput(base.previousOutput())
        .policy(policy)
        .capabilities(capabilities)
        .workflow(base.workflow())
        .deliveryRequirements(base.deliveryRequirements())
        .activatedSkills(base.activatedSkills())
        .build();
  }

  @Transactional
  public void finish(RunLease lease, DeliveryAssessment assessment, String forcedBlocker) {
    TaskFinishCommit commit = tasks.commitRunCompletion(lease, assessment, forcedBlocker);
    if (commit.skipped()) {
      return;
    }
    if (commit.nextStatus() == TaskStatus.WAITING_CONFIRMATION && externalActions != null) {
      ExternalActionStore actionStore = externalActions.getIfAvailable();
      if (actionStore != null) {
        actionStore.enqueueAutoApproved(
            lease.ownerId(), lease.taskId(), commit.nextGoalRevision(), commit.nextSessionDigest());
      }
    }
    ConversationContextUsage contextUsage =
        TerminalContextUsageSupport.isTerminal(commit.nextStatus())
            ? TerminalContextUsageSupport.resolve(
                tasks, contextUsageResolver, lease.ownerId(), lease.conversationId(), commit.view())
            : null;
    tasks.appendTaskTransitionEvent(
        lease.ownerId(),
        lease.taskId(),
        commit.view(),
        commit.eventIntent(),
        commit.blocker(),
        contextUsage);
    if (commit.nextStatus() == TaskStatus.COMPLETED && eventPublisher != null) {
      eventPublisher.publishEvent(
          new TaskCompletedForTitleEvent(
              lease.ownerId(),
              lease.conversationId(),
              lease.taskId(),
              commit.nextGoal(),
              commit.nextAnswer()));
    }
    if (commit.requeue() && eventPublisher != null) {
      eventPublisher.publishEvent(new TaskQueueWakeRequestedEvent());
    }
  }

  @Transactional
  public void expireProposals() {
    List<ExpiredTaskRecoveryItem> items = tasks.expireProposals();
    for (ExpiredTaskRecoveryItem item : items) {
      ConversationContextUsage usage =
          TerminalContextUsageSupport.resolve(
              tasks,
              contextUsageResolver,
              item.ownerId(),
              item.view().conversationId(),
              item.view());
      tasks.appendRecoveryEvent(
          item.ownerId(), item.view().id(), item.view(), item.eventKind(), item.blocker(), usage);
    }
  }
}
