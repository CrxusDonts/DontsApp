package com.donts.backend.desktop;

import com.donts.backend.desktop.Conversation.Turn;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.function.Consumer;

/** 同一会话各轮共用的业务记录。主回答、后台进度和主动汇报只能改写自己的部分。 */
final class DesktopJournal {
  /** 本机业务库的会话与回执事务。 */
  private final DesktopStore store;

  /** 事件和快照共用的有序输出。 */
  private final Consumer<Map<String, Object>> output;

  /** 仅在本会话的应用锁内替换，Durable 数据库调用不能持有此锁。 */
  private Conversation current;

  DesktopJournal(DesktopStore store, Consumer<Map<String, Object>> output, Conversation initial) {
    this.store = store;
    this.output = output;
    current = initial;
  }

  DesktopStore store() {
    return store;
  }

  synchronized Conversation current() {
    return current;
  }

  synchronized Conversation admit(Conversation.Input input) {
    Conversation next = current.admit(input);
    if (current.turns().isEmpty()) {
      store.admit(next);
    } else {
      store.save(current, next, null, null);
    }
    current = next.workingSet();
    return current;
  }

  void save(Turn turn) {
    save(turn, null);
  }

  synchronized void save(Turn turn, DesktopDatabase.Work<Void> mutation) {
    Conversation next = current.update(turn);
    store.save(current, next, turn, mutation);
    current = next;
  }

  synchronized void emit(String event, String taskId, String operationId, Map<String, ?> fields) {
    Map<String, Object> payload = new LinkedHashMap<>(fields);
    payload.put("event", event);
    payload.put("conversationId", current.id());
    payload.put("taskId", taskId);
    payload.put("operationId", operationId);
    output.accept(payload);
  }

  synchronized Turn wake(Turn original) {
    Conversation next = current.wake(original);
    store.save(current, next, next.operation(original.operation()), null);
    current = next.workingSet();
    Turn resumed = next.last();
    Map<String, Object> fields = new LinkedHashMap<>();
    resumed.details(fields);
    emit("wake", resumed.taskId(), resumed.operation(), fields);
    closeChildren(original);
    return resumed;
  }

  synchronized void dismiss(Turn original) {
    Turn dismissed =
        original.toBuilder()
            .children(original.children().stream().map(DesktopChildReport::close).toList())
            .build();
    save(dismissed);
    closeChildren(original);
  }

  private void closeChildren(Turn original) {
    for (DesktopChildReport item : original.children()) {
      if (item.pending()) {
        emit(
            "child", original.taskId(), original.operation(), Map.of("child", item.close().view()));
      }
    }
  }
}
