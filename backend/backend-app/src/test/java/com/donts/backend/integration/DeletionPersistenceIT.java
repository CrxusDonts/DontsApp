package com.donts.backend.integration;

import static org.assertj.core.api.Assertions.assertThat;

import java.net.http.HttpResponse;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.testcontainers.junit.jupiter.Testcontainers;
import tools.jackson.databind.JsonNode;

@Testcontainers
class DeletionPersistenceIT extends BackendTestSupport {

  @Test
  void permanentTrashDeletePurgesOnlyTargetTrashedDocumentAndSharesInPostgres() throws Exception {
    String alice = login("alice@example.test");
    String bob = login("bob@example.test");

    String tagId =
        responseData(request("POST", "/api/v1/tags", alice, Map.of("name", "TrashPurgeTag")))
            .get("id")
            .asString();

    JsonNode activeDoc =
        responseData(request("POST", "/api/v1/documents", alice, input("保留文档", "应当保留", null)));
    String activeId = activeDoc.get("id").asString();
    assertThat(
            request(
                    "PUT",
                    "/api/v1/documents/" + activeId + "/tags",
                    alice,
                    Map.of("tagIds", List.of(tagId)))
                .statusCode())
        .isEqualTo(200);
    assertThat(
            request(
                    "PUT",
                    "/api/v1/shares/documents/" + activeId,
                    alice,
                    Map.of("enabled", true, "expirationPolicy", "never", "baseRevision", 0))
                .statusCode())
        .isEqualTo(200);

    JsonNode doomedDoc =
        responseData(request("POST", "/api/v1/documents", alice, input("待彻底删除", "即将清理", null)));
    String doomedId = doomedDoc.get("id").asString();
    long doomedRevision = doomedDoc.get("revision").asLong();
    assertThat(
            request(
                    "PUT",
                    "/api/v1/documents/" + doomedId + "/tags",
                    alice,
                    Map.of("tagIds", List.of(tagId)))
                .statusCode())
        .isEqualTo(200);
    assertThat(
            request(
                    "PUT",
                    "/api/v1/shares/documents/" + doomedId,
                    alice,
                    Map.of("enabled", true, "expirationPolicy", "never", "baseRevision", 0))
                .statusCode())
        .isEqualTo(200);

    // 活动文档、不存在文档不允许通过回收站永久删除
    assertThat(request("DELETE", "/api/v1/trash/" + doomedId, alice, null).statusCode())
        .isEqualTo(404);
    assertThat(request("DELETE", "/api/v1/trash/" + UUID.randomUUID(), alice, null).statusCode())
        .isEqualTo(404);

    HttpResponse<String> trashed =
        request(
            "POST",
            "/api/v1/documents/" + doomedId + "/trash",
            alice,
            Map.of("baseRevision", doomedRevision));
    assertThat(trashed.statusCode()).isEqualTo(200);

    // 跨账号无权永久删除
    assertThat(request("DELETE", "/api/v1/trash/" + doomedId, bob, null).statusCode())
        .isEqualTo(404);

    HttpResponse<String> purged = request("DELETE", "/api/v1/trash/" + doomedId, alice, null);
    assertThat(purged.statusCode()).isEqualTo(200);
    assertThat(purged.headers().firstValue("Cache-Control")).contains("no-store");
    assertThat(responseData(purged).isNull()).isTrue();

    // 再次永久删除返回 404
    assertThat(request("DELETE", "/api/v1/trash/" + doomedId, alice, null).statusCode())
        .isEqualTo(404);

    // 验证目标文档及其版本、标签关联、导航节点、分享链接已清空，活动文档完好
    assertThat(countByColumn("knowledge_documents", "id", doomedId)).isZero();
    assertThat(countByColumn("knowledge_document_versions", "document_id", doomedId)).isZero();
    assertThat(countByColumn("knowledge_document_tags", "document_id", doomedId)).isZero();
    assertThat(countByColumn("knowledge_document_navigation", "document_id", doomedId)).isZero();
    assertThat(countByColumn("document_shares", "document_id", doomedId)).isZero();

    assertThat(countByColumn("knowledge_documents", "id", activeId)).isEqualTo(1L);
    assertThat(countVersions(activeId)).isGreaterThanOrEqualTo(1L);
    assertThat(countByColumn("knowledge_document_tags", "document_id", activeId)).isEqualTo(1L);
    assertThat(countByColumn("document_shares", "document_id", activeId)).isEqualTo(1L);
  }

  @Test
  void agentConversationDeleteCascadesOrNullsMemoryAndRejectsBusyConversation() throws Exception {
    String alice = login("alice@example.test");
    String bob = login("bob@example.test");

    HttpResponse<String> createIdle =
        request(
            "POST",
            "/api/v1/agent/conversations",
            alice,
            Map.of("operationId", UUID.randomUUID().toString()));
    assertThat(createIdle.statusCode()).isEqualTo(201);
    String idleConversationId = responseData(createIdle).get("id").asString();
    String ownerId =
        scalarString("SELECT owner_id FROM agent_conversations WHERE id = ?", idleConversationId);

    String idleTaskId = UUID.randomUUID().toString();
    String idleMessageId = UUID.randomUUID().toString();
    String idleEventId = UUID.randomUUID().toString();
    String memoryId = UUID.randomUUID().toString();
    seedConversationRows(
        ownerId, idleConversationId, idleTaskId, "completed", idleMessageId, idleEventId, memoryId);

    assertThat(
            request("DELETE", "/api/v1/agent/conversations/" + idleConversationId, bob, null)
                .statusCode())
        .isEqualTo(404);
    assertThat(
            request("DELETE", "/api/v1/agent/conversations/" + UUID.randomUUID(), alice, null)
                .statusCode())
        .isEqualTo(404);

    HttpResponse<String> deleted =
        request("DELETE", "/api/v1/agent/conversations/" + idleConversationId, alice, null);
    assertThat(deleted.statusCode()).isEqualTo(200);
    assertThat(deleted.headers().firstValue("Cache-Control")).contains("no-store");
    assertThat(responseData(deleted).isNull()).isTrue();

    assertThat(
            request("DELETE", "/api/v1/agent/conversations/" + idleConversationId, alice, null)
                .statusCode())
        .isEqualTo(404);

    assertThat(countByColumn("agent_conversations", "id", idleConversationId)).isZero();
    assertThat(countByColumn("agent_tasks", "conversation_id", idleConversationId)).isZero();
    assertThat(countByColumn("agent_conversation_messages", "conversation_id", idleConversationId))
        .isZero();
    assertThat(countByColumn("agent_events", "conversation_id", idleConversationId)).isZero();

    // 长期记忆保留但来源引用已置空
    try (Connection connection = database();
        PreparedStatement query =
            connection.prepareStatement(
                "SELECT source_conversation_id, source_task_id, source_message_id "
                    + "FROM agent_memories WHERE id = ?")) {
      query.setString(1, memoryId);
      try (ResultSet result = query.executeQuery()) {
        assertThat(result.next()).isTrue();
        assertThat(result.getString(1)).isNull();
        assertThat(result.getString(2)).isNull();
        assertThat(result.getString(3)).isNull();
      }
    }

    // 运行中任务返回 409 conversation_busy 且不删除任何会话数据
    HttpResponse<String> createBusy =
        request(
            "POST",
            "/api/v1/agent/conversations",
            alice,
            Map.of("operationId", UUID.randomUUID().toString()));
    assertThat(createBusy.statusCode()).isEqualTo(201);
    String busyConversationId = responseData(createBusy).get("id").asString();
    String busyTaskId = UUID.randomUUID().toString();
    seedConversationRows(
        ownerId,
        busyConversationId,
        busyTaskId,
        "running",
        UUID.randomUUID().toString(),
        UUID.randomUUID().toString(),
        null);

    HttpResponse<String> busyResponse =
        request("DELETE", "/api/v1/agent/conversations/" + busyConversationId, alice, null);
    assertThat(busyResponse.statusCode()).isEqualTo(409);
    JsonNode busyEnvelope = JSON.readTree(busyResponse.body());
    assertThat(busyEnvelope.get("code").asString()).isEqualTo("conversation_busy");
    assertThat(countByColumn("agent_conversations", "id", busyConversationId)).isEqualTo(1L);
    assertThat(countByColumn("agent_tasks", "conversation_id", busyConversationId)).isEqualTo(1L);
  }

  private static void seedConversationRows(
      String ownerId,
      String conversationId,
      String taskId,
      String taskStatus,
      String messageId,
      String eventId,
      String memoryId)
      throws Exception {
    try (Connection connection = database()) {
      try (PreparedStatement insertMessage =
          connection.prepareStatement(
              "INSERT INTO agent_conversation_messages "
                  + "(id, conversation_id, owner_id, role, kind, content) "
                  + "VALUES (?, ?, ?, 'user', 'user_input', 'hello')")) {
        insertMessage.setString(1, messageId);
        insertMessage.setString(2, conversationId);
        insertMessage.setString(3, ownerId);
        insertMessage.executeUpdate();
      }
      try (PreparedStatement insertTask =
          connection.prepareStatement(
              "INSERT INTO agent_tasks "
                  + "(id, conversation_id, owner_id, operation_id, session_digest, goal, status, "
                  + "model_id, model_version, original_goal, trigger_message_id) "
                  + "VALUES (?, ?, ?, ?, ?, 'test goal', ?, 'gpt', '1', 'test goal', ?)")) {
        insertTask.setString(1, taskId);
        insertTask.setString(2, conversationId);
        insertTask.setString(3, ownerId);
        insertTask.setString(4, UUID.randomUUID().toString());
        insertTask.setString(5, "0".repeat(64));
        insertTask.setString(6, taskStatus);
        insertTask.setString(7, messageId);
        insertTask.executeUpdate();
      }
      try (PreparedStatement insertEvent =
          connection.prepareStatement(
              "INSERT INTO agent_events "
                  + "(event_id, conversation_id, task_id, sequence, kind, payload) "
                  + "VALUES (?, ?, ?, 1, 'task', '{}'::jsonb)")) {
        insertEvent.setString(1, eventId);
        insertEvent.setString(2, conversationId);
        insertEvent.setString(3, taskId);
        insertEvent.executeUpdate();
      }
      if (memoryId != null) {
        try (PreparedStatement insertMemory =
            connection.prepareStatement(
                "INSERT INTO agent_memories "
                    + "(id, owner_id, content, source_conversation_id, preference_key, "
                    + "preference_topic, source_task_id, source_message_id) "
                    + "VALUES (?, ?, 'prefer concise replies', ?, ?, 'style', ?, ?)")) {
          insertMemory.setString(1, memoryId);
          insertMemory.setString(2, ownerId);
          insertMemory.setString(3, conversationId);
          insertMemory.setString(4, "a".repeat(64));
          insertMemory.setString(5, taskId);
          insertMemory.setString(6, messageId);
          insertMemory.executeUpdate();
        }
      }
    }
  }

  private static long countByColumn(String table, String column, String value) throws Exception {
    try (Connection connection = database();
        PreparedStatement query =
            connection.prepareStatement(
                "SELECT count(*) FROM " + table + " WHERE " + column + " = ?")) {
      query.setString(1, value);
      try (ResultSet result = query.executeQuery()) {
        result.next();
        return result.getLong(1);
      }
    }
  }

  private static String scalarString(String sql, String param) throws Exception {
    try (Connection connection = database();
        PreparedStatement query = connection.prepareStatement(sql)) {
      query.setString(1, param);
      try (ResultSet result = query.executeQuery()) {
        assertThat(result.next()).isTrue();
        return result.getString(1);
      }
    }
  }
}
