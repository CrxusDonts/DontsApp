package com.donts.backend.agent.local;

import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.model.dto.ModelTokenUsage;
import com.donts.backend.agent.domain.approval.ApprovalState;
import com.donts.backend.agent.local.Conversation.Effect;
import com.donts.backend.agent.local.Conversation.Input;
import com.donts.backend.agent.local.Conversation.Step;
import com.donts.backend.agent.local.Conversation.Turn;
import com.donts.backend.agent.local.workspace.WorkspaceApproval.CommandReceipt;
import com.donts.backend.common.json.JsonUtils;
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

  /** 不同用途都先选出一组受理号，再按同一组号读取需要的行。 */
  private final String criteria;

  /** WHERE 的占位参数。 */
  private final Object[] parameters;

  /** 最近一页之外只保留仍有工作在运行或等待接续的原任务。 */
  private static final String CURRENT =
      """
      operation_id IN (
        SELECT operation_id FROM (
          SELECT operation_id FROM turns WHERE conversation_id=? ORDER BY ordinal DESC LIMIT ?
        )
        UNION
        SELECT operation_id FROM turns WHERE conversation_id=? AND task_id IN (
          SELECT task_id FROM turns WHERE conversation_id=? AND status IN ('running','awaiting_approval')
          UNION
          SELECT t.task_id FROM children c JOIN turns t USING(conversation_id,operation_id)
          WHERE c.conversation_id=? AND (c.status='running' OR c.wake_id IS NOT NULL)
        )
      )
      """;

  /** 展示步骤以子任务和操作区分。 */
  private final Map<Owner, List<Step>> steps = new HashMap<>();

  /** 每个操作内的审批按首次提出的次序展示。 */
  private final Map<String, List<Effect>> effects = new HashMap<>();

  /** 并发分工按派发顺序恢复。 */
  private final Map<String, List<LocalChildReport>> children = new HashMap<>();

  /** SQL 中的操作号字段。 */
  private static final String OPERATION = "operation_id";

  /** 步骤和审批的工具调用号。 */
  private static final String CALL_ID = "call_id";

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

  private SqliteTimeline(
      Connection db, String conversation, String criteria, Object... parameters) {
    this.db = db;
    this.conversation = conversation;
    this.criteria = criteria;
    this.parameters = parameters;
  }

  static SqliteTimeline single(Connection db, String id, String operation) {
    return new SqliteTimeline(db, id, "operation_id=?", operation);
  }

  static SqliteTimeline current(Connection db, String id) {
    return new SqliteTimeline(db, id, CURRENT, id, Conversation.PAGE_SIZE, id, id, id);
  }

  /** 使用 (conversation_id,ordinal) 既有唯一索引，翻页和中间追加互不影响。 */
  static SqliteTimeline between(Connection db, String id, long after, long before) {
    return new SqliteTimeline(
        db,
        id,
        "operation_id IN (SELECT operation_id FROM turns WHERE conversation_id=? AND ordinal>? AND"
            + " ordinal<?)",
        id,
        after,
        before);
  }

  List<Turn> load() throws SQLException {
    query("SELECT * FROM steps", this::step);
    query(
        "SELECT children.*,turns.task_id FROM children JOIN (SELECT"
            + " conversation_id,operation_id,task_id FROM turns) turns"
            + " USING(conversation_id,operation_id)",
        this::child);
    return exchanges();
  }

  /** 模型只需要问答与脱敏回执，不读取步骤明细和分工投影。 */
  List<Turn> exchanges() throws SQLException {
    query("SELECT * FROM effects", this::effect);
    List<Turn> turns = new ArrayList<>();
    query(
        "SELECT turns.*,tasks.* FROM turns JOIN tasks USING(conversation_id,task_id)",
        row -> turns.add(turn(row)));
    return List.copyOf(turns);
  }

  private void query(String select, Row reader) throws SQLException {
    String sql = select + " WHERE conversation_id=? AND " + criteria + " ORDER BY ordinal";
    try (PreparedStatement statement = db.prepareStatement(sql)) {
      statement.setString(1, conversation);
      for (int i = 0; i < parameters.length; i++) {
        statement.setObject(i + 2, parameters[i]);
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
    Step step =
        new Step(
            row.getString(CALL_ID),
            row.getString("tool"),
            row.getString("path"),
            row.getString(STATUS),
            row.getObject("duration_ms") == null ? null : row.getLong("duration_ms"));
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
            row.getString(CALL_ID),
            row.getString("basis"),
            row.getObject("approved") == null ? null : row.getBoolean("approved"),
            ApprovalState.valueOf(row.getString("state")),
            row.getObject("git_read") == null ? null : row.getBoolean("git_read"),
            row.getString("runtime"),
            command);
    effects.computeIfAbsent(row.getString(OPERATION), ignored -> new ArrayList<>()).add(effect);
  }

  private void child(ResultSet row) throws SQLException {
    String id = row.getString(CHILD);
    String op = row.getString(OPERATION);
    LocalChildReport child =
        LocalChildReport.builder()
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
            .callId(row.getString(CALL_ID))
            .fingerprint(row.getString("fingerprint"))
            .jobId(row.getString("job_id"))
            .wakeId(row.getString("wake_id"))
            .iteration(row.getInt("iteration"))
            .build();
    children.computeIfAbsent(op, ignored -> new ArrayList<>()).add(child);
  }

  static Input input(ResultSet row) throws SQLException {
    return Input.builder()
        .operationId(row.getString(OPERATION))
        .text(row.getString("user_text"))
        .model(model(row))
        .access(row.getString("access"))
        .commandMode(row.getString("command_mode"))
        .mcpFingerprint(row.getString("mcp_fingerprint"))
        .build();
  }

  static LocalModel model(ResultSet row) throws SQLException {
    String profile = row.getString("model_profile_id");
    if (profile == null) {
      return null;
    }
    ModelExecutionOptions options =
        JsonUtils.fromJson(row.getString("model_options"), ModelExecutionOptions.class);
    return new LocalModel(
        profile,
        row.getString("model_version"),
        row.getString("model"),
        row.getString("api_style"),
        options,
        List.of(JsonUtils.fromJson(row.getString("model_effective_efforts"), String[].class)));
  }

  private Turn turn(ResultSet row) throws SQLException {
    String op = row.getString(OPERATION);
    return Turn.builder()
        .ordinal(row.getInt("ordinal"))
        .input(input(row))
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
        .startedAt(row.getObject("started_at") == null ? null : row.getLong("started_at"))
        .finishedAt(row.getObject("finished_at") == null ? null : row.getLong("finished_at"))
        .build();
  }

  private static ModelTokenUsage usage(ResultSet row) throws SQLException {
    return row.getObject("input_tokens") == null
        ? null
        : new ModelTokenUsage(
            row.getInt("input_tokens"), row.getInt("output_tokens"), row.getInt("cached_tokens"));
  }
}
