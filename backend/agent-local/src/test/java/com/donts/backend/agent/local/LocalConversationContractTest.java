package com.donts.backend.agent.local;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.when;

import com.donts.testing.agent.ContractModel;
import com.donts.testing.agent.ConversationContract;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.ThreadKey;
import io.agentscope.durable.DurableTypes.TurnStatus;
import java.nio.file.Files;
import java.sql.DriverManager;
import java.time.Duration;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import tools.jackson.databind.JsonNode;

class LocalConversationContractTest extends LocalScenario implements ConversationContract {
  private final ContractModel script = new ContractModel(MODEL_NAME, "write_file");
  private Client client;

  @BeforeEach
  void open() throws Exception {
    when(factory.createBound(any(), any())).thenReturn(script);
    when(factory.create(any(), any(), any())).thenReturn(script);
    reopen();
  }

  @Override
  public ContractModel script() {
    return script;
  }

  @Override
  public void reopen() throws Exception {
    close();
    client = new Client(profile);
  }

  @AfterEach
  void close() throws Exception {
    if (client != null) client.close();
  }

  private Map<String, Object> request(Input input) {
    var params = new HashMap<>(send(input.text(), "edit"));
    params.put("operationId", input.operation());
    return params;
  }

  @Override
  public String post(Input input) throws Exception {
    return client.ok("send", request(input)).get("taskId").asString();
  }

  @Override
  public void expectConflict(Input changed) throws Exception {
    client.error("send", request(changed), "operation_conflict");
  }

  @Override
  public List<Exchange> history() throws Exception {
    JsonNode page = client.get();
    List<Exchange> history = new ArrayList<>();
    var cursors = new HashSet<String>();
    while (true) {
      var items = page.get("messages");
      List<Exchange> exchanges = new ArrayList<>();
      for (int i = 0; i < items.size(); ) {
        var prompt = items.get(i++);
        if (prompt.path("waking").asBoolean(false)) {
          assertThat(prompt.get("role").asString()).isEqualTo("assistant");
          exchanges.add(
              new Exchange(
                  prompt.get("operationId").asString(),
                  prompt.get("taskId").asString(),
                  null,
                  prompt.get("text").asString()));
          continue;
        }
        var answer = items.get(i++);
        assertThat(prompt.get("role").asString()).isEqualTo("user");
        assertThat(answer.get("role").asString()).isEqualTo("assistant");
        assertThat(answer.get("taskId")).isEqualTo(prompt.get("taskId"));
        assertThat(answer.get("operationId")).isEqualTo(prompt.get("operationId"));
        exchanges.add(
            new Exchange(
                prompt.get("operationId").asString(),
                answer.get("taskId").asString(),
                prompt.get("text").asString(),
                answer.get("text").asString()));
      }
      assertThat(exchanges).hasSizeBetween(1, 30);
      history.addAll(0, exchanges);
      JsonNode before = page.get("beforeOperationId");
      if (before.isNull()) return history;
      assertThat(exchanges).hasSize(30);
      assertThat(before.asString()).isEqualTo(exchanges.getFirst().operation());
      assertThat(cursors.add(before.asString())).as("历史游标必须推进").isTrue();
      page =
          client.ok(
              "history", Map.of("conversationId", id, "beforeOperationId", before.asString()));
    }
  }

  @Override
  public Receipt compact(String operation) throws Exception {
    var params = new HashMap<>(send("压缩", "edit"));
    params.remove("text");
    params.remove("access");
    params.put("operationId", operation);
    var receipt = client.ok("compact", params);
    return new Receipt(receipt.get("compactedTurns").asInt(), receipt.get("summaryChars").asInt());
  }

  @Override
  public void awaitWake(String task) throws Exception {
    assertThat(client.event("wake").get("taskId").asString()).isEqualTo(task);
  }

  @Override
  public String terminal(String task) throws Exception {
    var result = client.event("done");
    assertThat(result.get("taskId").asString()).isEqualTo(task);
    return result.get("status").asString();
  }

  @Override
  public Approval waiting(String task, String operation) throws Exception {
    var pending = client.event("approval");
    assertThat(pending.get("taskId").asString()).isEqualTo(task);
    assertThat(pending.get("operationId").asString()).isEqualTo(operation);
    // 在预览可操作时核对，不能等进程退出后才证明执行权已经交还。
    try (var durable = LocalState.open(profile, id)) {
      var main = new ThreadKey(new SessionKey(Conversation.OWNER_ID, id), "main");
      var receipt = durable.admission(main, operation).orElseThrow();
      var parked = durable.turn(main, receipt.turnId());
      assertThat(parked.status()).isEqualTo(TurnStatus.WAITING);
      assertThat(parked.waiting().deadline()).isGreaterThan(System.currentTimeMillis());
      assertThat(durable.claim(main, "unrelated", Duration.ofSeconds(1))).isEmpty();
      return new Approval(
          task, operation, pending.get("approvalId").asString(), null, null, receipt.turnId());
    }
  }

  @Override
  public void reopenForDecision(Approval approval) throws Exception {
    reopen();
    var stored = client.get();
    assertThat(stored.path("resumable").asBoolean()).isTrue();
    assertThat(stored.has("approval")).isFalse();
    approve(approval, true);
    var auth = new HashMap<>(send("恢复", "edit"));
    auth.keySet().removeAll(List.of("text", "access", "operationId"));
    auth.put("workspaceIdentity", "changed");
    client.error("resume", auth, "workspace_mismatch");
    auth.put("workspaceIdentity", identity);
    client.ok("resume", auth);
    assertThat(waiting(approval.task(), approval.operation())).isEqualTo(approval);
  }

  @Override
  public void approve(Approval approval, boolean replay) throws Exception {
    var params = new HashMap<>(decision(approval.id(), true));
    params.put("operationId", approval.operation());
    params.put("taskId", approval.task());
    if (replay) client.error("decide", params, "approval_expired");
    else client.ok("decide", params);
  }

  @Override
  public void cancel(Approval approval) throws Exception {
    client.ok(
        "cancel",
        Map.of(
            "conversationId", id, "operationId", approval.operation(), "taskId", approval.task()));
  }

  @Override
  public Charge charge(String task) throws Exception {
    // 等待审批时界面未必已有助手正文，此时从另一条只读连接核验已提交用量。
    String url = "jdbc:sqlite:" + profile.resolve("agent.db").toUri() + "?mode=ro";
    try (var database = DriverManager.getConnection(url);
        var query =
            database.prepareStatement(
                """
          SELECT requests,input_tokens,output_tokens FROM turns
          WHERE conversation_id=? AND task_id=? ORDER BY ordinal DESC LIMIT 1
          """)) {
      query.setString(1, id);
      query.setString(2, task);
      try (var result = query.executeQuery()) {
        assertThat(result.next()).isTrue();
        return new Charge(result.getLong(1), result.getLong(2), result.getLong(3));
      }
    }
  }

  @Override
  public List<String> writes() throws Exception {
    List<String> contents = new ArrayList<>();
    try (var entries = Files.list(project)) {
      for (var file : entries.sorted().toList()) {
        contents.add(Files.readString(file));
      }
    }
    return contents;
  }
}
