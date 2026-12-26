package com.donts.backend.desktop;

import com.donts.backend.desktop.Conversation.Report;
import com.donts.backend.desktop.Conversation.Turn;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Consumer;

/** 同一会话各轮共用的业务记录。主回答、后台进度和主动汇报只能改写自己的部分。 */
final class DesktopJournal {
  /** JSON 读模型的原子持久化边界。 */
  private final DesktopStore files;

  /** 事件和快照共用的有序输出。 */
  private final Consumer<Map<String, Object>> output;

  /** 仅在本会话的应用锁内替换，Durable 数据库调用不能持有此锁。 */
  private Conversation current;

  DesktopJournal(DesktopStore files, Consumer<Map<String, Object>> output, Conversation initial) {
    this.files = files;
    this.output = output;
    current = initial;
  }

  synchronized Conversation current() {
    return current;
  }

  synchronized Conversation admit(Conversation.Input input) {
    Conversation next = current.admit(input);
    files.admit(next);
    current = next;
    return next;
  }

  synchronized void save(Turn turn) {
    // 后台汇报可能恰好在本次主回答的流式快照前写入。
    Turn latest = current.turn(turn.taskId());
    Conversation next = current.update(turn.toBuilder().reports(latest.reports()).build());
    files.save(next);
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

  synchronized boolean reported(String id) {
    return current.turns().stream()
        .flatMap(t -> t.reports().stream())
        .anyMatch(r -> id.equals(r.operationId()));
  }

  synchronized void report(Report report) {
    if (reported(report.operationId())) {
      return;
    }
    Turn last = current.last();
    List<Report> messages = new ArrayList<>(last.reports());
    messages.add(report);
    Conversation next = current.update(last.toBuilder().reports(messages).build());
    files.save(next);
    current = next;
    emit("report", report.taskId(), report.operationId(), report.message());
  }
}
