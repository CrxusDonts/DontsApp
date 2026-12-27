package com.donts.backend.agent.application.task.cloud;

import com.donts.backend.agent.application.conversation.cloud.port.ConversationContextUsageResolver;
import com.donts.backend.agent.application.conversation.dto.ConversationContextUsage;
import com.donts.backend.agent.application.task.cloud.dto.TaskView;
import com.donts.backend.agent.application.task.cloud.port.TaskStore;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import java.util.ArrayList;
import java.util.List;
import org.springframework.beans.factory.ObjectProvider;

/** 任务终态或替换入队时计算最新会话实时上下文占用的共享应用协作者。 */
final class TerminalContextUsageSupport {
  private TerminalContextUsageSupport() {}

  static boolean isTerminal(TaskStatus status) {
    return status == TaskStatus.COMPLETED
        || status == TaskStatus.BLOCKED
        || status == TaskStatus.CANCELLED;
  }

  static ConversationContextUsage resolve(
      TaskStore tasks,
      ObjectProvider<ConversationContextUsageResolver> resolverProvider,
      String ownerId,
      String conversationId,
      TaskView view) {
    ConversationContextUsageResolver resolver =
        resolverProvider == null ? null : resolverProvider.getIfAvailable();
    return resolve(tasks, resolver, ownerId, conversationId, view);
  }

  static ConversationContextUsage resolve(
      TaskStore tasks,
      ConversationContextUsageResolver resolver,
      String ownerId,
      String conversationId,
      TaskView view) {
    if (resolver == null || ownerId == null || conversationId == null || view == null) {
      return null;
    }
    List<TaskView> existing = tasks.findContextUsageTasks(ownerId, conversationId);
    List<TaskView> merged = new ArrayList<>(existing.size() + 1);
    boolean replaced = false;
    for (TaskView item : existing) {
      if (item == null) {
        continue;
      }
      if (view.id().equals(item.id())) {
        merged.add(view);
        replaced = true;
      } else {
        merged.add(item);
      }
    }
    if (!replaced) {
      merged.add(view);
    }
    return resolver.resolve(ownerId, conversationId, List.copyOf(merged), null, null);
  }
}
