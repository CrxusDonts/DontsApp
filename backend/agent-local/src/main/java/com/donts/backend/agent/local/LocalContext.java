package com.donts.backend.agent.local;

import com.donts.backend.agent.application.conversation.ConversationContextBudget;
import com.donts.backend.agent.application.conversation.dto.ConversationContextUsage;
import com.donts.backend.agent.domain.task.model.HistoryWindow;
import com.donts.backend.agent.local.Conversation.Turn;
import java.util.List;

/** 计量下轮可见的有界历史和当前在途内容。累计用量包含重试与后台模型，不能作为本轮输入。 */
final class LocalContext {
  private LocalContext() {}

  static ConversationContextUsage usage(LocalStore store, Conversation current) {
    if (current.turns().isEmpty()) {
      return ConversationContextBudget.builder().build().usage(HistoryWindow.freeze(List.of()));
    }
    Turn last = current.last();
    LocalModel model = last.active() ? last.input().model() : current.selection();
    int activeTokens =
        last.active()
            ? ConversationContextBudget.estimateTokens(last.input().text())
                + ConversationContextBudget.estimateTokens(last.answer())
            : 0;
    return store
        .database()
        .read(
            db -> {
              long cutoff =
                  last.active()
                      ? SqliteHistory.originalOrdinal(db, current.id(), last.operation())
                      : (long) last.ordinal() + 1;
              SqliteSummaries.Summary summary = SqliteSummaries.before(db, current.id(), cutoff);
              HistoryWindow history = SqliteHistory.before(db, current.id(), cutoff, summary);
              return ConversationContextBudget.builder()
                  .modelName(model == null ? null : model.modelName())
                  .options(model == null ? null : model.options())
                  .estimatedCurrent(activeTokens)
                  .hasActiveTask(current.turns().stream().anyMatch(Turn::live))
                  .lastCompaction(summary == null ? null : summary.metrics())
                  .build()
                  .usage(history);
            });
  }
}
