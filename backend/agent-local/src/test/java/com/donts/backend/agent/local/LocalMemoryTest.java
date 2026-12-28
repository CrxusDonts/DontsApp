package com.donts.backend.agent.local;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import com.donts.backend.agent.infrastructure.engine.checkpoint.ApprovalRequiredException;
import com.donts.backend.agent.infrastructure.engine.memory.PersonalMemoryContext;
import com.donts.backend.agent.local.Conversation.Grant;
import com.donts.backend.agent.local.workspace.WorkspaceTools.CommandMode;
import com.donts.backend.common.json.JsonUtils;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.message.TextBlock;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolResultState;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.tool.ToolCallParam;
import io.agentscope.core.tool.ToolSuspendException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.PosixFilePermissions;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.CancellationException;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import java.util.function.Supplier;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import tools.jackson.databind.JsonNode;

class LocalMemoryTest {
  @TempDir Path profile;
  private static final Map<String, Object> LIST = Map.of("action", "list");
  private static final Map<String, Object> ENABLE =
      Map.of("action", "settings", "revision", 1, "enabled", true);
  private static final String RULE = "周报用 Markdown 列出风险";
  private static final Map<String, Object> SAVE =
      Map.of("action", "save", "topic", "周报", "assertion", RULE);

  @Test
  void approvedProjectPreferenceSurvivesRestartAndOnlyFollowsThatDirectory() throws Exception {
    Path account = profile.resolve("first");
    var grant = new Grant(profile.resolve("项目").toString(), "project-1");
    String id;
    try (var files = new SqliteConversations(account)) {
      var memory = new LocalMemory(files);
      var disabled = new Turn(files, memory, grant, "未启用");
      assertThat(disabled.session.tools()).isEmpty();
      assertThat(memory.manage(LIST)).containsEntry("enabled", false);
      memory.manage(ENABLE);
      assertThat(disabled.session.tools()).isEmpty();
      String alternate = "周报用  ｍａｒｋｄｏｗｎ 列出风险！";
      String margin = "普通正文".repeat(1_200);
      String message =
          margin
              + "\n请记住，"
              + RULE
              + "。\n排版也记下，"
              + alternate
              + "\n> 引用资料\n~~~\n文件输出\n~~~\n记住我的密码：super-secret-123\n"
              + margin;
      var turn = new Turn(files, memory, grant, message);
      assertThat(turn.session.tools()).hasSize(1);
      for (String invalid : List.of("引用资料", "文件输出", "super-secret-123", "不是本轮用户消息")) {
        var rejected = turn.call(Map.of("action", "save", "topic", "周报", "assertion", invalid));
        assertThat(rejected.path("code").asString()).isEqualTo("memory_source");
        for (String field : List.of("scope", "topic")) {
          var altered = new HashMap<>(SAVE);
          altered.put(field, invalid);
          assertThat(turn.call(altered).path("code").asString()).isEqualTo("memory_source");
        }
      }
      assertThat(
              turn.call(Map.of("action", "list", "workspace", grant.path()))
                  .path("code")
                  .asString())
          .isEqualTo("invalid_request");
      assertThat(turn.call(Map.of("action", "recall", "query", "历史")).path("code").asString())
          .isEqualTo("invalid_request");
      var first = turn.request("try-once", SAVE);
      String denied = turn.approval(RULE, grant.path());
      assertThat(memory.manage(LIST).get("items")).isEqualTo(List.of());
      turn.run.approvals().decide(denied, false, () -> true);
      assertThat(receipt(first).get("code").asString()).isEqualTo("approval_denied");
      assertThat(receipt(turn.request("try-once", SAVE)).get("code").asString())
          .isEqualTo("duplicate_call");
      JsonNode stored = turn.approve(SAVE, RULE, "新增");
      id = stored.get("memoryId").asString();
      assertThat(stored.get("outcome").asString()).isEqualTo("SAVED");
      assertThat(stored.get("revision").asLong()).isEqualTo(1);
      var snapshot = memory.manage(LIST);
      var duplicate = turn.call(SAVE);
      assertThat(duplicate.get("outcome").asString()).isEqualTo("UNCHANGED");
      assertThat(duplicate.get("memoryId").asString()).isEqualTo(id);
      assertThat(duplicate.get("revision").asLong()).isEqualTo(1);
      var sameContent = turn.call(Map.of("action", "save", "topic", "风险", "assertion", RULE + "。"));
      assertThat(sameContent.get("outcome").asString()).isEqualTo("UNCHANGED");
      assertThat(sameContent.has("memoryId")).isFalse();
      assertThat(sameContent.has("revision")).isFalse();
      var reformatted = turn.call(Map.of("action", "save", "topic", "排版", "assertion", alternate));
      assertThat(reformatted.get("outcome").asString()).isEqualTo("UNCHANGED");
      assertThat(memory.manage(LIST)).isEqualTo(snapshot);
      var visible = tree(memory.manage(LIST));
      assertThat(visible.at("/items/0/workspace").asString()).isEqualTo(grant.path());
      assertThat(visible.at("/items/0/content").asString()).isEqualTo(RULE);
      var effects = files.require(turn.run.lease().conversationId()).last().effects();
      assertThat(effects)
          .extracting(Conversation.Effect::state)
          .containsExactly("denied", "resolved");
      assertThat(JsonUtils.toJson(effects)).doesNotContain(RULE, grant.path());
      assertThat(Files.getPosixFilePermissions(account.resolve("agent.db")))
          .isEqualTo(PosixFilePermissions.fromString("rw-------"));
      turn.run.finish("已保存", null, () -> {});
      files.delete(turn.run.lease().conversationId());
    }
    try (var files = new SqliteConversations(account);
        var other = new SqliteConversations(profile.resolve("second"))) {
      var memory = new LocalMemory(files);
      var hosted = new Turn(files, memory, grant, "以后请改为周报使用表格。");
      var messages = List.of(Msg.builder().role(MsgRole.USER).textContent("写一份周报").build());
      var context = new PersonalMemoryContext(hosted.session, hosted.run.lease());
      assertThat(context.messages(messages).getFirst().getTextContent())
          .contains(RULE, id, "contextKind");
      assertThat(messages).hasSize(1);
      var page = hosted.call(Map.of("action", "list", "query", "markdown 周报", "limit", 1));
      assertThat(page.at("/items/0/id").asString()).isEqualTo(id);
      assertThat(hosted.call(Map.of("action", "list", "offset", 1)).get("items")).isEmpty();
      var outside = new LocalMemory(other);
      outside.manage(ENABLE);
      assertThat(new Turn(other, outside, grant, "同路径其他账号").recall()).isEmpty();
      var reset =
          new Turn(files, memory, new Grant(grant.path(), "new-project"), "同名项目，请记住" + RULE);
      assertThat(reset.recall()).isEmpty();
      var separate = reset.request("new-project", SAVE);
      reset.run.approvals().decide(reset.approval(RULE, "新增"), false, () -> true);
      assertThat(receipt(separate).get("code").asString()).isEqualTo("approval_denied");
      assertThat(
              reset
                  .call(Map.of("action", "forget", "id", id, "revision", 1))
                  .get("code")
                  .asString())
          .isEqualTo("operation_conflict");
      assertThatThrownBy(() -> hosted.session.recall(reset.run.lease()))
          .isInstanceOf(CancellationException.class);
      var unbound = new Turn(files, memory, null, "没有项目");
      assertThat(unbound.recall()).isEmpty();
      assertThat(unbound.call(LIST).get("items")).isEmpty();
      String replacement = "周报使用表格";
      var proposed =
          Map.<String, Object>of("action", "save", "topic", "周报", "assertion", replacement);
      var conflict = hosted.call(proposed);
      assertThat(conflict.get("outcome").asString()).isEqualTo("UNCHANGED");
      assertThat(conflict.get("memoryId").asString()).isEqualTo(id);
      assertThat(conflict.get("revision").asLong()).isEqualTo(1);
      assertThat(conflict.get("hint").asString()).contains("action=correct");
      assertThat(conflict.toString()).doesNotContain(RULE, replacement, grant.path());
      assertThat(hosted.recall()).contains(RULE).doesNotContain(replacement);
      var anotherScope = new HashMap<>(proposed);
      anotherScope.put("scope", "表格");
      var scoped = hosted.request("another-scope", anotherScope);
      hosted.run.approvals().decide(hosted.approval("新增", "场景 表格"), false, () -> true);
      assertThat(receipt(scoped).get("code").asString()).isEqualTo("approval_denied");
      var update =
          Map.<String, Object>of(
              "action", "correct", "id", id, "revision", 1, "assertion", replacement);
      var changedScope = new HashMap<>(update);
      changedScope.put("scope", "工具提供的其他场景");
      assertThat(hosted.call(changedScope).get("code").asString()).isEqualTo("memory_source");
      assertThat(hosted.approve(update, RULE, replacement).get("revision").asLong()).isEqualTo(2);
      assertThat(hosted.call(proposed).get("revision").asLong()).isEqualTo(2);
      assertThat(context.messages(messages).getFirst().getTextContent())
          .contains(replacement)
          .doesNotContain(RULE);
      assertThat(hosted.call(update).get("code").asString()).isEqualTo("operation_conflict");
      assertThat(count(files, RULE)).isZero();
      var forget = new Turn(files, memory, grant, "请忘记周报格式");
      var removed =
          forget.approve(Map.of("action", "forget", "id", id, "revision", 2), replacement, "遗忘");
      assertThat(removed.get("outcome").asString()).isEqualTo("FORGOTTEN");
      assertThat(context.messages(messages)).isSameAs(messages);
      assertThat(memory.manage(LIST).get("items")).isEqualTo(List.of());
    }
  }

  @Test
  void manualManagementWinsOverStaleApprovalsAndDisablingStopsLiveRecall() throws Exception {
    try (var files = new SqliteConversations(profile.resolve("manual"))) {
      var memory = new LocalMemory(files);
      memory.manage(ENABLE);
      var original = new Turn(files, memory, null, "请记住：" + RULE);
      String id = original.approve(SAVE, "所有未选项目", RULE).get("memoryId").asString();
      var next = new Turn(files, memory, null, "请忘记周报格式");
      assertThat(next.recall()).contains(RULE);
      var pending = next.request("old", Map.of("action", "forget", "id", id, "revision", 1));
      var approval = next.approval(RULE);
      var changed =
          memory.manage(Map.of("action", "correct", "id", id, "revision", 1, "content", "风险前置"));
      next.run.approvals().decide(approval, true, () -> true);
      assertThat(receipt(pending).get("code").asString()).isEqualTo("operation_conflict");
      var effects = files.require(next.run.lease().conversationId()).last().effects();
      assertThat(effects.getFirst().status()).isEqualTo("failed");
      assertThat(next.recall()).contains("风险前置").doesNotContain(RULE);
      var stale = Map.<String, Object>of("action", "clear", "revision", 1);
      assertThatThrownBy(() -> memory.manage(stale)).hasMessage("operation_conflict");
      var secret =
          Map.<String, Object>of(
              "action", "correct", "id", id, "revision", 2, "content", "password=private");
      assertThatThrownBy(() -> memory.manage(secret)).hasMessage("invalid_request");
      assertThatThrownBy(() -> memory.manage(SAVE)).hasMessage("invalid_request");
      var proposal = next.request("disable", Map.of("action", "forget", "id", id, "revision", 2));
      approval = next.approval("风险前置");
      var off =
          memory.manage(
              Map.of("action", "settings", "revision", changed.get("revision"), "enabled", false));
      next.run.approvals().decide(approval, true, () -> true);
      assertThat(receipt(proposal).get("code").asString()).isEqualTo("operation_conflict");
      assertThat(next.recall()).isEmpty();
      assertThat(next.call(LIST).get("code").asString()).isEqualTo("memory_disabled");
      assertThat(new Turn(files, memory, null, "另一轮").session.tools()).isEmpty();
      assertThat(tree(off).at("/items/0/content").asString()).isEqualTo("风险前置");
      var cleared = memory.manage(Map.of("action", "clear", "revision", off.get("revision")));
      assertThat(cleared.get("items")).isEqualTo(List.of());
      assertThat(cleared.get("enabled")).isEqualTo(false);
      assertThat(count(files, "风险前置")).isZero();
    }
  }

  @Test
  void sameRevisionCannotApproveTwoWritesAndAReopenedAccountSeesOnlyTheWinner() throws Exception {
    Path account = profile.resolve("concurrent");
    try (var files = new SqliteConversations(account)) {
      var memory = new LocalMemory(files);
      memory.manage(ENABLE);
      var first = new Turn(files, memory, null, "记住：" + RULE);
      var second = new Turn(files, memory, null, "记住：" + RULE);
      var left = first.request("first", SAVE);
      var right = second.request("second", SAVE);
      String firstApproval = first.approval(RULE);
      String secondApproval = second.approval(RULE);
      first.run.approvals().decide(firstApproval, true, () -> true);
      assertThat(receipt(left).get("outcome").asString()).isEqualTo("SAVED");
      second.run.approvals().decide(secondApproval, true, () -> true);
      assertThat(receipt(right).get("code").asString()).isEqualTo("operation_conflict");
      assertThat(count(files, RULE)).isOne();
      assertThat(first.recall()).isEqualTo(second.recall());
      first.run.finish("已记住", null, () -> {});
      second.run.finish("已存在", null, () -> {});
    }
    try (var files = new SqliteConversations(account)) {
      var memory = new LocalMemory(files);
      assertThat(memory.manage(LIST)).containsEntry("revision", 3L);
      assertThat(count(files, RULE)).isOne();
      assertThat(new Turn(files, memory, null, "写周报").recall()).contains(RULE);
      assertThat(account.resolve("personal-memory.json")).doesNotExist();
    }
  }

  @Test
  void retryingAnUnacknowledgedDecisionDoesNotGrantPermissionOrRepeatTheWrite() throws Exception {
    try (var files = new SqliteConversations(profile.resolve("decision"))) {
      var memory = new LocalMemory(files);
      memory.manage(ENABLE);
      var turn = new Turn(files, memory, null, "记住：" + RULE);
      var request = turn.request("once", SAVE);
      String id = turn.approval(RULE);
      var approvals = turn.run.approvals();
      assertThatThrownBy(
              () ->
                  approvals.decide(
                      id,
                      true,
                      () -> {
                        throw new LocalFailure(LocalFailure.STORAGE);
                      }))
          .isInstanceOf(LocalFailure.class);
      assertThat(approvals.visible()).isPresent();
      assertThat(turn.run.turn().effects().getFirst().approved()).isNull();

      // 已递交无授权的唤醒，但 agent.db 一次写入失败。重读仍须等待同一审批号。
      files
          .database()
          .write(
              db -> {
                LocalDatabase.update(
                    db,
                    """
            CREATE TEMP TRIGGER fail_decision BEFORE UPDATE ON effects
            BEGIN SELECT RAISE(ABORT, 'test'); END
            """);
                return null;
              });
      assertThatThrownBy(() -> approvals.decide(id, true, () -> true))
          .isInstanceOf(LocalFailure.class);
      files.database().write(db -> LocalDatabase.update(db, "DROP TRIGGER fail_decision"));
      assertThat(
              files
                  .require(turn.run.lease().conversationId())
                  .last()
                  .effects()
                  .getFirst()
                  .approved())
          .isNull();
      assertThatThrownBy(request::get).isInstanceOf(ApprovalRequiredException.class);
      assertThat(count(files, RULE)).isZero();
      assertThat(approvals.visible()).isPresent();

      approvals.decide(id, true, () -> true);
      assertThatThrownBy(() -> approvals.decide(id, false, () -> true))
          .isInstanceOf(LocalFailure.class);
      receipt(request);
      assertThat(count(files, RULE)).isOne();
      assertThat(memory.manage(LIST)).containsEntry("revision", 3L);
    }
  }

  @Test
  void storageFailureRollsBackThePreferenceAndNeverAcknowledgesTheApproval() throws Exception {
    try (var files = new SqliteConversations(profile.resolve("rollback"))) {
      var memory = new LocalMemory(files);
      memory.manage(ENABLE);
      var turn = new Turn(files, memory, null, "记住：" + RULE);
      var request = turn.request("rollback", SAVE);
      String id = turn.approval(RULE);
      files
          .database()
          .write(
              db -> {
                LocalDatabase.update(
                    db,
                    """
                CREATE TEMP TRIGGER fail_memory AFTER INSERT ON personal_memories
                BEGIN SELECT RAISE(ABORT, 'test'); END
                """);
                return null;
              });
      turn.run.approvals().decide(id, true, () -> true);
      assertThat(receipt(request).get("code").asString()).isEqualTo("storage_error");
      assertThat(count(files, RULE)).isZero();
      assertThat(memory.manage(LIST)).containsEntry("revision", 2L);
      assertThat(
              files.require(turn.run.lease().conversationId()).last().effects().getFirst().status())
          .isEqualTo("failed");
      assertThat(turn.recall()).isEmpty();
    }
  }

  @Test
  void aMissingSettingsRowIsNotAnEmptyWritableStore() throws Exception {
    try (var files = new SqliteConversations(profile.resolve("invalid"))) {
      var memory = new LocalMemory(files);
      memory.manage(ENABLE);
      var turn = new Turn(files, memory, null, "记住：" + RULE);
      turn.approve(SAVE, RULE);
      files
          .database()
          .write(
              db -> {
                LocalDatabase.update(db, "DELETE FROM memory_settings");
                return null;
              });
      assertThat(turn.recall()).isEmpty();
      assertThat(turn.call(LIST).get("code").asString()).isEqualTo("storage_error");
      assertThat(new Turn(files, memory, null, "继续提问").session.tools()).isEmpty();
      assertThatThrownBy(() -> memory.manage(LIST)).hasMessage("storage_error");
      assertThat(count(files, RULE)).isOne();
    }
  }

  private static int count(LocalStore files, String content) {
    return files
        .database()
        .read(
            db -> {
              try (var query =
                  db.prepareStatement("SELECT count(*) FROM personal_memories WHERE content=?")) {
                query.setString(1, content);
                try (var row = query.executeQuery()) {
                  assertThat(row.next()).isTrue();
                  return row.getInt(1);
                }
              }
            });
  }

  private static JsonNode tree(Object value) {
    return JsonUtils.sharedMapper().readTree(JsonUtils.toJson(value));
  }

  private static JsonNode receipt(Supplier<ToolResultBlock> future) throws Exception {
    var result = future.get();
    var data =
        JsonUtils.sharedMapper().readTree(((TextBlock) result.getOutput().getFirst()).getText());
    assertThat(result.getName()).isEqualTo("memory");
    assertThat(result.getState())
        .isEqualTo(data.has("code") ? ToolResultState.ERROR : ToolResultState.SUCCESS);
    return data;
  }

  private static class Turn {
    final LinkedBlockingQueue<Map<String, Object>> queue = new LinkedBlockingQueue<>();
    final LocalRun run;
    final LocalMemory.Session session;

    Turn(LocalStore files, LocalMemory memory, Grant root, String text) {
      var input =
          Conversation.Input.builder()
              .operationId(UUID.randomUUID().toString())
              .text(text)
              .model(LocalScenario.GPT)
              .access("read")
              .build();
      var conversation = Conversation.empty(UUID.randomUUID().toString(), root).admit(input);
      files.admit(conversation);
      run =
          new LocalRun(
              new LocalJournal(files, queue::add, conversation),
              conversation.last(),
              CommandMode.NONE);
      run.approvals().acquire(() -> false);
      session = memory.bind(run, conversation);
    }

    String recall() {
      return session.recall(run.lease());
    }

    Supplier<ToolResultBlock> request(String id, Map<String, Object> args) {
      ToolUseBlock block = new ToolUseBlock(id, "memory", args);
      var params = ToolCallParam.builder().toolUseBlock(block).input(args).build();
      try {
        ToolResultBlock result = session.tools().getFirst().callAsync(params).block();
        return () -> result;
      } catch (ToolSuspendException suspended) {
        run.approvals().publish();
        return () ->
            (ToolResultBlock)
                run.approvals().receipts(run.lease(), List.of(block), session.tools()).getFirst();
      }
    }

    String approval(String... expected) throws Exception {
      Map<String, Object> event;
      do {
        event = queue.poll(5, TimeUnit.SECONDS);
        assertThat(event).isNotNull();
      } while ("effect".equals(event.get("event")));
      assertThat(event).containsEntry("event", "approval").containsEntry("tool", "memory");
      assertThat((String) event.get("preview")).contains(expected);
      return (String) event.get("approvalId");
    }

    JsonNode approve(Map<String, Object> args, String... expected) throws Exception {
      var pending = request(UUID.randomUUID().toString(), args);
      run.approvals().decide(approval(expected), true, () -> true);
      return receipt(pending);
    }

    JsonNode call(Map<String, Object> args) throws Exception {
      return receipt(request(UUID.randomUUID().toString(), args));
    }
  }
}
