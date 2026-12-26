package com.donts.backend.desktop;

import com.donts.backend.agent.application.model.dto.ModelTokenUsage;
import com.donts.backend.agent.domain.approval.ApprovalState;
import com.donts.backend.desktop.Conversation.Effect;
import com.donts.backend.desktop.Conversation.Input;
import com.donts.backend.desktop.Conversation.Step;
import com.donts.backend.desktop.Conversation.Turn;
import com.donts.backend.desktop.workspace.WorkspaceApproval.CommandReceipt;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** 仅在打开详情时装配一段会话。启动恢复使用同一投影按操作号精确查询，正文、步骤和回执分表读取。 */
final class SqliteTimeline {
  /** 当前读取事务。 */
  private final Connection db;

  /** 账号内的一段对话。 */
  private final String conversation;

  /** 恢复时指定操作号，包含同一任务的不同续跑。 */
  private final String operation;

  /** 展示步骤以子任务和操作区分。 */
  private final Map<Owner, List<Step>> steps = new HashMap<>();

  /** 每个操作内的审批按首次提出的次序展示。 */
  private final Map<String, List<Effect>> effects = new HashMap<>();

  /** 并发分工按派发顺序恢复。 */
  private final Map<String, List<DesktopChildReport>> children = new HashMap<>();

  /** SQL 中的操作号字段。 */
  private static final String OPERATION = "operation_id";

  /** SQL 中的子任务号字段。 */
  private static final String CHILD = "child_id";

  /** SQL 中的状态字段。 */
  private static final String STATUS = "status";

  /** @param operation 操作号
   * @param child 子任务标识，主任务使用空字符串
   */
  private record Owner(String operation, String child) {}

  /** 处理读取事务内的一行，不在游标之外持有 JDBC 资源。 */
  @FunctionalInterface
  private interface Row {
    void read(ResultSet row) throws SQLException;
  }

  SqliteTimeline(Connection db, String conversation, String operation) {
    this.db = db;
    this.conversation = conversation;
    this.operation = operation;
  }

  List<Turn> load() throws SQLException {
    query("SELECT * FROM steps", this::step);
    query("SELECT * FROM effects", this::effect);
    query(
        "SELECT children.*,turns.task_id FROM children JOIN (SELECT conversation_id,operation_id,task_id FROM turns) turns USING(conversation_id,operation_id)",
        this::child);
    List<Turn> turns = new ArrayList<>();
    query(
        "SELECT turns.*,tasks.* FROM turns JOIN tasks USING(conversation_id,task_id)",
        row -> turns.add(turn(row)));
    return List.copyOf(turns);
  }

  private void query(String select, Row reader) throws SQLException {
    String where =
        operation == null
            ? " WHERE conversation_id=?"
            : " WHERE conversation_id=? AND operation_id=?";
    try (PreparedStatement statement = db.prepareStatement(select + where + " ORDER BY ordinal")) {
      statement.setString(1, conversation);
      if (operation != null) {
        statement.setString(2, operation);
      }
      try (ResultSet rows = statement.executeQuery()) {
        while (rows.next()) {
          reader.read(rows);
        }
      }
    }
  }

  private void step(ResultSet row) throws SQLException {
    Owner owner = new Owner(row.getString(OPERATION), row.getString(CHILD));
    Step step = new Step(row.getString("tool"), row.getString("path"), row.getString(STATUS));
    steps.computeIfAbsent(owner, ignored -> new ArrayList<>()).add(step);
  }

  private void effect(ResultSet row) throws SQLException {
    String error = row.getString("command_code");
    Integer exit = (Integer) row.getObject("exit_code");
    CommandReceipt command = error == null && exit == null ? null : new CommandReceipt(exit, error);
    Effect effect =
        new Effect(
            row.getString("id"),
            row.getString("tool"),
            row.getString("path"),
            row.getString("digest"),
            ApprovalState.valueOf(row.getString("state")),
            row.getObject("git_read") == null ? null : row.getBoolean("git_read"),
            row.getString("runtime"),
            command);
    effects.computeIfAbsent(row.getString(OPERATION), ignored -> new ArrayList<>()).add(effect);
  }

  private void child(ResultSet row) throws SQLException {
    String id = row.getString(CHILD);
    String op = row.getString(OPERATION);
    DesktopChildReport child =
        DesktopChildReport.builder()
            .taskId(row.getString("task_id"))
            .childId(id)
            .ordinal(row.getInt("ordinal"))
            .title(row.getString("title"))
            .status(row.getString(STATUS))
            .requests(row.getInt("requests"))
            .settled(row.getInt("settled"))
            .usage(usage(row))
            .steps(steps.getOrDefault(new Owner(op, id), List.of()))
            .errorCode(row.getString("error_code"))
            .callId(row.getString("call_id"))
            .fingerprint(row.getString("fingerprint"))
            .jobId(row.getString("job_id"))
            .wakeId(row.getString("wake_id"))
            .iteration(row.getInt("iteration"))
            .build();
    children.computeIfAbsent(op, ignored -> new ArrayList<>()).add(child);
  }

  private Turn turn(ResultSet row) throws SQLException {
    String op = row.getString(OPERATION);
    Input input =
        new Input(
            op,
            row.getString("user_text"),
            row.getString("provider"),
            row.getString("model"),
            row.getString("access"),
            row.getString("command_mode"),
            row.getString("mcp_fingerprint"));
    return Turn.builder()
        .input(input)
        .taskId(row.getString("task_id"))
        .status(row.getString(STATUS))
        .answer(row.getString("answer"))
        .code(row.getString("code"))
        .steps(steps.getOrDefault(new Owner(op, ""), List.of()))
        .effects(effects.getOrDefault(op, List.of()))
        .children(children.getOrDefault(op, List.of()))
        .requests(row.getInt("requests"))
        .settled(row.getInt("settled"))
        .usage(usage(row))
        .deadlineMillis(row.getLong("deadline_millis"))
        .toolCount(row.getInt("tool_count"))
        .wakeFrom(row.getString("wake_from"))
        .build();
  }

  private static ModelTokenUsage usage(ResultSet row) throws SQLException {
    return row.getObject("input_tokens") == null
        ? null
        : new ModelTokenUsage(
            row.getInt("input_tokens"), row.getInt("output_tokens"), row.getInt("cached_tokens"));
  }
}
