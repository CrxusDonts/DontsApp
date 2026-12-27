package com.donts.backend.agent.local;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.ArgumentMatchers.argThat;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.model.dto.ModelStreamEvent;
import com.donts.backend.agent.application.model.dto.ModelTokenUsage;
import com.donts.backend.agent.infrastructure.engine.model.ModelExchange;
import io.agentscope.core.model.ChatResponse;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.attribute.PosixFilePermissions;
import java.sql.DriverManager;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import reactor.core.publisher.Flux;
import tools.jackson.databind.JsonNode;

class LocalAccountModelsTest extends LocalScenario {
  @Test
  void serverRequestsStayOnTheSelectedProfileAndOnlyTheLocalHostReadsTheProject() throws Exception {
    Files.writeString(project.resolve("note.md"), "识别码：青枣");
    try (var client = new Client(profile, false, channel -> new LocalEngine(channel::factory))) {
      client.ok("send", send("读取 note.md 中的识别码", "read"));
      JsonNode first = client.event("modelRequest");
      var prompt = first.path("request");
      assertThat(prompt.path("profileId").asString()).isEqualTo(GPT.profileId());
      assertThat(prompt.path("version").asString()).isEqualTo(GPT.version());
      assertThat(prompt.at("/limits/maxOutputTokens").asInt())
          .isEqualTo(GPT.options().maxOutputTokens());
      assertThat(prompt.toString())
          .contains("读取 note.md 中的识别码", "read_file")
          .doesNotContain(project.toString(), identity, "识别码：青枣", "apiKey", "baseUrl");
      reply(client, first, call("read_file", Map.of("path", "note.md")));
      JsonNode followUp = client.event("modelRequest");
      assertThat(followUp.get("callId")).isNotEqualTo(first.get("callId"));
      assertThat(followUp.at("/request/version").asString()).isEqualTo(GPT.version());
      assertThat(followUp.at("/request/messages").toString()).contains("识别码：青枣");
      client.modelFrame(first, ModelStreamEvent.error("model_changed"));
      reply(client, followUp, answer("识别码是青枣"));
      JsonNode done = client.event("done");
      assertThat(done.path("text").asString()).isEqualTo("识别码是青枣");
      assertThat(done.path("settled").asInt()).isEqualTo(2);
      assertThat(done.at("/usage/inputTokens").asInt()).isEqualTo(20);
      assertThat(done.at("/steps/0/tool").asString()).isEqualTo("read_file");

      var next = new HashMap<>(send("再核对一次", "read"));
      next.put("model", GEMINI);
      client.ok("send", next);
      JsonNode switched = client.event("modelRequest");
      assertThat(switched.at("/request/version").asString()).isEqualTo(GEMINI.version());
      client.modelFrame(switched, ModelStreamEvent.error("model_changed"));
      assertThat(client.event("done").get("code").asString()).isEqualTo("model_changed");
      assertThat(client.get().at("/model/version").asString()).isEqualTo(GEMINI.version());
    }
    verifyNoInteractions(model);
  }

  private static void reply(Client client, JsonNode request, Flux<ChatResponse> stream)
      throws Exception {
    for (ChatResponse chunk : stream.toIterable()) {
      client.modelFrame(request, ModelExchange.chunk(chunk));
    }
    client.modelFrame(request, ModelStreamEvent.complete(new ModelTokenUsage(10, 5, 0)));
  }

  @Test
  void upgradedHistoryIsReadableButAnUnboundApprovalCannotRunUnderTheNewAccountModel()
      throws Exception {
    String operation = UUID.randomUUID().toString();
    String task = UUID.randomUUID().toString();
    String approval = UUID.randomUUID().toString();
    pendingApprovalBeforeAccountModels(operation, task, approval);
    try (var client = new Client(profile)) {
      var history = client.get();
      assertThat(history.has("resumable")).isFalse();
      assertThat(history.has("model")).isFalse();
      assertThat(history.at("/messages/0/text").asString()).isEqualTo("修改草稿");
      assertThat(history.at("/messages/1/status").asString()).isEqualTo("interrupted");
      assertThat(history.at("/messages/1/effects/0/state").asString()).isEqualTo("expired");
      var stale = new HashMap<>(decision(approval, true));
      stale.put("operationId", operation);
      stale.put("taskId", task);
      client.error("decide", stale, "approval_expired");
      client.error("resume", send("修改草稿", "edit"), "model_changed");
      verifyNoInteractions(model);
      when(model.stream(anyList(), any(), any())).thenReturn(answer("未执行写入"));
      client.ok("send", send("之前修改草稿了吗？", "read"));
      client.event("done");
      assertThat(client.get().at("/messages/3/model/version").asString()).isEqualTo(GPT.version());
    }
    verify(model).stream(anyList(), any(), any());
  }

  @Test
  void accountConfigurationAndEffectiveLimitsAreFrozenBeforeAdmissionAndSurviveRestart()
      throws Exception {
    var params = new HashMap<>(send("核对项目", "read"));
    var defaults = new ModelExecutionOptions("high", 1024, 210, "model_default", 65536);
    var selection =
        new LocalModel(
            GPT.profileId(),
            GPT.version(),
            MODEL_NAME,
            "responses",
            defaults,
            List.of("medium", "high"));
    String task;
    try (var client = new Client(profile)) {
      params.put(
          "model",
          Map.of(
              "profileId",
              GPT.profileId(),
              "version",
              GPT.version(),
              "modelName",
              MODEL_NAME,
              "apiStyle",
              "responses",
              "options",
              defaults,
              "apiKey",
              SECRET));
      client.error("send", params, "invalid_request");
      assertThat(client.ok("list", Map.of()).get("conversations")).isEmpty();
      verifyNoInteractions(model);
      params.put("model", selection);
      when(model.stream(anyList(), any(), any())).thenReturn(answer("已核对"));
      task = client.ok("send", params).get("taskId").asString();
      client.event("done");
    }
    try (var client = new Client(profile)) {
      var history = client.get();
      var selected = history.get("model");
      assertThat(selected.path("version").asString()).isEqualTo(GPT.version());
      assertThat(selected.at("/options/maxOutputTokens").asInt()).isEqualTo(32768);
      assertThat(selected.at("/effectiveSupportedEfforts/0").asString()).isEqualTo("medium");
      assertThat(history.at("/contextUsage/hardWindowTokens").asInt()).isEqualTo(65536);
      assertThat(history.at("/messages/1/model")).isEqualTo(selected);
      assertThat(client.ok("list", Map.of()).at("/conversations/0/model")).isEqualTo(selected);
      assertThat(client.ok("send", params).get("taskId").asString()).isEqualTo(task);
      when(factory.create(any(), any(), any())).thenReturn(model);
      var compact = new HashMap<>(send("摘要", "read"));
      compact.keySet().removeAll(List.of("text", "access"));
      compact.put("model", selected);
      assertThat(client.ok("compact", compact).get("compactedTurns").asInt()).isOne();
      verify(factory)
          .create(
              any(),
              eq(GPT.version()),
              argThat(options -> "medium".equals(options.reasoningEffort())));
      params.put(
          "model",
          new LocalModel(
              GPT.profileId(),
              UUID.randomUUID().toString(),
              MODEL_NAME,
              "responses",
              defaults,
              selection.effectiveSupportedEfforts()));
      client.error("send", params, "operation_conflict");
    }
    verify(model, times(2)).stream(anyList(), any(), any());
  }

  private void pendingApprovalBeforeAccountModels(String operation, String task, String approval)
      throws Exception {
    Files.createDirectory(
        profile,
        PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rwx------")));
    var file =
        Files.createFile(
            profile.resolve("agent.db"),
            PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rw-------")));
    try (var db = DriverManager.getConnection("jdbc:sqlite:" + file.toUri().toASCIIString());
        var sql = db.createStatement()) {
      for (String name :
          List.of(
              "V1__conversations.sql",
              "V2__memory.sql",
              "V3__summaries.sql",
              "V4__approval_calls.sql",
              "V5__model_context.sql",
              "V6__step_calls.sql",
              "V7__delegation_calls.sql")) {
        try (InputStream source = LocalDatabase.class.getResourceAsStream("/local/db/" + name)) {
          sql.executeUpdate(new String(source.readAllBytes(), StandardCharsets.UTF_8));
        }
      }
      sql.execute("PRAGMA application_id=0x44414C31");
      sql.execute("PRAGMA user_version=7");
      LocalDatabase.update(
          db,
          "INSERT INTO conversations(id,title,workspace,workspace_identity,updated_at,revision)"
              + " VALUES(?,'修改草稿',?,?,1,1)",
          id,
          project.toString(),
          identity);
      LocalDatabase.update(
          db,
          "INSERT INTO"
              + " tasks(conversation_id,task_id,user_text,provider,model,access,deadline_millis)"
              + " VALUES(?,?,'修改草稿','openai',?,'edit',?)",
          id,
          task,
          MODEL_NAME,
          System.currentTimeMillis() + 600000);
      LocalDatabase.update(
          db,
          "INSERT INTO turns(conversation_id,operation_id,task_id,ordinal,status)"
              + " VALUES(?,?,?,1,'awaiting_approval')",
          id,
          operation,
          task);
      LocalDatabase.update(
          db,
          "INSERT INTO effects(conversation_id,operation_id,id,ordinal,tool,digest,state,call_id)"
              + " VALUES(?,?,?,1,'write_file','digest','PENDING','call-1')",
          id,
          operation,
          approval);
    }
  }
}
