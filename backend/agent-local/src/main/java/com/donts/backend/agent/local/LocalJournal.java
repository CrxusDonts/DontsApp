package com.donts.backend.agent.local;

import com.donts.backend.agent.local.Conversation.Turn;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Optional;
import java.util.function.Consumer;

/** 同一会话各轮共用的业务记录。主回答、后台进度和主动汇报只能改写自己的部分。 */
final class LocalJournal {
  /** 本机业务库的会话与回执事务。 */
  private final LocalStore store;

  /** 事件和快照共用的有序输出。 */
  private final Consumer<Map<String, Object>> output;

  /** 仅在本会话的应用锁内替换，Durable 数据库调用不能持有此锁。 */
  private Conversation current;

  LocalJournal(LocalStore store, Consumer<Map<String, Object>> output, Conversation initial) {
    this.store = store;
    this.output = output;
    current = initial;
  }

  LocalStore store() {
    return store;
  }

  synchronized Conversation current() {
    return current;
  }

  static Map<String, Object> coldSnapshot(LocalStore store, String id) {
    Conversation saved = store.require(id);
    return view(store, saved, saved.turns().stream().filter(Turn::live).findFirst());
  }

  /** 调用方已锁定当前回合。未刷盘的流可以展示，但不能替换最近的持久化时间。 */
  synchronized void snapshot(
      LocalRun run, Optional<Turn> unbound, Consumer<Map<String, Object>> reply) {
    Conversation visible = run == null ? current : current.update(run.snapshot());
    Map<String, Object> result = view(store, visible, unbound);
    if (run != null) {
      result.put("updatedAt", current.updatedAt());
      run.approvals().visible().ifPresent(details -> result.put("approval", details));
      if (unbound.isEmpty()) {
        String activity = run.execution().activity();
        if (activity != null) {
          result.put("activity", activity);
        }
        String thinking = run.output().thinkingSummary();
        if (!thinking.isEmpty()) {
          result.put("thinkingSummary", thinking);
        }
      }
    }
    reply.accept(result);
  }

  private static Map<String, Object> view(
      LocalStore store, Conversation source, Optional<Turn> unbound) {
    Map<String, Object> result = source.view();
    unbound.ifPresent(turn -> result.putAll(LocalTaskBindings.target(turn)));
    result.put("contextUsage", LocalContext.usage(store, source));
    return result;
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

  synchronized void save(Turn turn, LocalDatabase.Work<Void> mutation) {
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

  /** 只在终态已落盘、宿主已确认收尾后发送。额外的用量估算失败不能吞掉已交付的回执。 */
  void done(Turn result) {
    Map<String, Object> fields = new LinkedHashMap<>();
    result.details(fields);
    if (!LocalFailure.STORAGE.equals(result.code())) {
      try {
        fields.put("contextUsage", LocalContext.usage(store, current()));
      } catch (LocalFailure ignored) {
        // 重连时根据已保存的记录重新计算。
      }
    }
    fields.put("status", result.status());
    fields.put("text", result.answer());
    if (result.code() != null) {
      fields.putAll(LocalFailure.error(result.code()));
    }
    emit("done", result.taskId(), result.operation(), fields);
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
            .children(original.children().stream().map(LocalChildReport::close).toList())
            .build();
    save(dismissed);
    closeChildren(original);
  }

  private void closeChildren(Turn original) {
    for (LocalChildReport item : original.children()) {
      if (item.pending()) {
        emit(
            "child", original.taskId(), original.operation(), Map.of("child", item.close().view()));
      }
    }
  }
}
