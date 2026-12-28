package com.donts.backend.agent.local;

import com.donts.backend.agent.domain.approval.ApprovalState;
import com.donts.backend.agent.local.Conversation.Turn;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** 将本机业务投影编码为私有 IPC 视图，不含凭据、命令正文或敏感原文。 */
final class LocalConversationView {
  /** 本机协议中的taskId。 */
  private static final String TASK_ID = "taskId";

  /** 本机协议中的status。 */
  private static final String STATUS = "status";

  private LocalConversationView() {}

  static Map<String, Object> message(Turn turn, boolean user) {
    Map<String, Object> out = new LinkedHashMap<>();
    out.put("role", user ? "user" : "assistant");
    out.put("text", user ? turn.input().text() : turn.answer());
    out.put(Conversation.OPERATION, turn.input().operationId());
    out.put(TASK_ID, turn.taskId());
    out.put(STATUS, turn.status());
    if (!user) {
      if (turn.code() != null) {
        out.put("code", turn.code());
      }
      details(turn, out);
    }
    return out;
  }

  static void details(Turn turn, Map<String, Object> out) {
    if (turn.waking()) {
      out.put("waking", true);
    }
    if (turn.input().model() != null) {
      out.put("model", turn.input().model());
    }
    out.put("access", turn.input().access());
    if (turn.input().commandMode() != null) {
      out.put(Conversation.COMMAND_MODE, turn.input().commandMode());
    }
    out.put("requests", turn.requests());
    out.put("settled", turn.settled());
    out.put("usage", turn.usage());
    out.put("steps", turn.steps());
    out.put(TASK_ID, turn.taskId());
    out.put("children", turn.children().stream().map(LocalChildReport::view).toList());
    out.put("effects", turn.effects());
    if (turn.startedAt() != null) {
      out.put("startedAt", turn.startedAt());
      out.put("activeMillis", turn.activeMillis());
    }
    if (turn.finishedAt() != null) {
      out.put("finishedAt", turn.finishedAt());
    }
  }

  static Map<String, Object> summary(
      String id, String title, long updatedAt, String workspace, LocalModel selection) {
    Map<String, Object> result = new LinkedHashMap<>();
    result.put("id", id);
    result.put("title", title);
    result.put("updatedAt", updatedAt);
    result.put("workspace", workspace);
    if (selection != null) {
      result.put("model", selection);
    }
    return result;
  }

  static Map<String, Object> page(List<Turn> page) {
    Map<String, Object> result = new LinkedHashMap<>();
    List<Map<String, Object>> messages = new ArrayList<>();
    for (Turn turn : page) {
      if (!turn.waking()) {
        messages.add(message(turn, true));
      }
      if (turn.waking() || !turn.active() || !turn.answer().isEmpty()) {
        messages.add(message(turn, false));
      }
    }
    result.put("messages", messages);
    result.put(
        Conversation.BEFORE,
        !page.isEmpty() && page.getFirst().ordinal() > 1 ? page.getFirst().operation() : null);
    return result;
  }

  private static Map<String, Object> activeChild(Turn turn, LocalChildReport report) {
    Map<String, Object> data = report.view();
    data.put(Conversation.OPERATION, turn.operation());
    return data;
  }

  static Map<String, Object> view(Conversation conversation) {
    List<Turn> turns = conversation.turns();
    Map<String, Object> result =
        summary(
            conversation.id(),
            conversation.title(),
            conversation.updatedAt(),
            conversation.workspace(),
            conversation.selection());
    if (conversation.root() != null) {
      result.put(Conversation.WORKSPACE_IDENTITY, conversation.root().identity());
    }
    result.putAll(
        page(turns.subList(Math.max(0, turns.size() - Conversation.PAGE_SIZE), turns.size())));
    Turn last = conversation.last();
    result.put(
        STATUS,
        switch (last.status()) {
          case Conversation.RUNNING, Conversation.INTERRUPTED, Conversation.UNKNOWN ->
              last.status();
          // 决定已落盘，恢复信号可能还未发出。此时不应再次提示用户决定。
          case Conversation.AWAITING ->
              last.effects().stream()
                      .anyMatch(e -> e.approval() == ApprovalState.PENDING && e.approved() == null)
                  ? Conversation.AWAITING
                  : Conversation.RUNNING;
          default -> "idle";
        });
    result.put(
        "children",
        turns.stream()
            .flatMap(
                turn ->
                    turn.children().stream()
                        .filter(LocalChildReport::pending)
                        .map(child -> activeChild(turn, child)))
            .toList());
    if (last.active()) {
      result.put(TASK_ID, last.taskId());
      result.put(Conversation.OPERATION, last.operation());
      result.put("waking", last.waking());
      result.put("steps", last.steps());
      result.put("effects", last.effects());
      result.put("access", last.input().access());
      if (last.startedAt() != null) {
        result.put("startedAt", last.startedAt());
        result.put("activeMillis", last.activeMillis());
      }
      // 首段模型正文可能尚未发出。恢复审批时仍要能独立核对受理时冻结的命令模式。
      if (last.input().commandMode() != null) {
        result.put(Conversation.COMMAND_MODE, last.input().commandMode());
      }
    }
    return result;
  }
}
