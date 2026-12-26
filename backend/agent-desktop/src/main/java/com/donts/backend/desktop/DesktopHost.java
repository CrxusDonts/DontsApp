package com.donts.backend.desktop;

import static com.donts.backend.desktop.Conversation.OPERATION;

import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.common.validation.UuidValidator;
import com.donts.backend.desktop.Conversation.Grant;
import com.donts.backend.desktop.Conversation.Input;
import com.donts.backend.desktop.Conversation.Turn;
import com.donts.backend.desktop.mcp.DesktopMcp;
import com.donts.backend.desktop.workspace.WorkspaceTools;
import com.donts.backend.desktop.workspace.WorkspaceTools.CommandMode;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.attribute.BasicFileAttributes;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.function.Consumer;
import java.util.regex.Pattern;
import lombok.RequiredArgsConstructor;

/** stdin 单线程串行接纳。每个对话只容许一轮，同一进程的其他对话可独立执行或取消。 */
@RequiredArgsConstructor
final class DesktopHost implements AutoCloseable {
  /** 消息与回执配对的 IPC 请求号。 */
  private static final String REQUEST_ID = "id";

  /** 本机协议中的steerChild。 */
  private static final String STEER = "steerChild";

  /** 进程在单个客户端账号目录内的并发运行上限。 */
  private static final int MAX_RUNS = 4;

  /** 只允许官方服务的模型名称，不接受地址、路径或请求参数。 */
  private static final Pattern MODEL = Pattern.compile("[a-zA-Z0-9][a-zA-Z0-9._:-]{0,159}");

  /** 首轮的项目路径不可在之后修改。 */
  private static final String MISMATCH = "workspace_mismatch";

  /** 无目录或未指定权限时仅允许读取。 */
  private static final String READ = "read";

  /** 选择的目录路径字段。 */
  private static final String WORKSPACE = "workspace";

  /** 本机任务号。 */
  private static final String TASK_ID = "taskId";

  /** 未知结果或未来版本的会话不得静默改写。 */
  private final DesktopStore store;

  /** 本机模型执行入口。 */
  private final DesktopEngine engine;

  /** 协议响应和事件使用同一个有序输出。 */
  private final Consumer<Map<String, Object>> output;

  /** 一个账号目录只允许一个记忆管理实例，在并发会话间协调修订和原子持久化。 */
  private final DesktopMemory memory;

  /** Flutter 应用只允许通过包内签名服务执行命令。 */
  private final boolean macApp;

  /** 用户主动压缩时仍允许读取历史，但同一会话不同时启动模型任务。 */
  private final Map<String, Thread> compacting = new ConcurrentHashMap<>();

  /** 控制面由 IPC 串行访问，本机执行由各自的框架宿主管理。 */
  private final Map<String, DesktopSession> sessions = new java.util.HashMap<>();

  void handle(String request, String method, Map<String, Object> params) {
    switch (method) {
      case "hello" -> reply(request, Map.of("version", 5));
      case "capabilities" -> {
        Grant selected = grant(string(params, WORKSPACE, 4096));
        CommandMode mode = WorkspaceTools.commandMode(Path.of(selected.path()), macApp);
        reply(
            request,
            Map.of(
                Conversation.WORKSPACE_IDENTITY,
                selected.identity(),
                Conversation.COMMAND_MODE,
                mode.wire()));
      }
      case "memory" -> reply(request, memory.manage(params));
      case "list" -> reply(request, Map.of("conversations", store.list()));
      case "get" -> get(request, conversationId(params), params);
      case "history" ->
          reply(
              request,
              Conversation.page(
                  store.earlier(conversationId(params), uuid(params, Conversation.BEFORE))));
      case "compact" -> compact(request, conversationId(params), params);
      case "send" -> send(request, conversationId(params), params);
      case "resume" -> resume(request, conversationId(params), params);
      case "cancel", "cancelChild" -> {
        String id = conversationId(params);
        String taskId = uuid(params, TASK_ID);
        DesktopSession session = sessions.get(id);
        if (session == null) {
          session = open(store.require(id));
        }
        reply(
            request,
            "cancel".equals(method)
                ? session.cancel(taskId, uuid(params, OPERATION))
                : session.cancelChild(taskId, uuid(params, "childId")));
      }
      case "delete", "decide", STEER -> {
        control(method, conversationId(params), params);
        reply(request, Map.of());
      }
      default -> throw new DesktopFailure(DesktopFailure.INVALID);
    }
  }

  private void get(String request, String id, Map<String, Object> params) {
    DesktopSession session = sessions.get(id);
    Conversation stored = session == null ? store.require(id) : session.getJournal().current();
    LocalRun current = session == null ? null : session.getBindings().current();
    Map<String, Object> fields = new java.util.LinkedHashMap<>();
    fields.put("contextUsage", DesktopContext.usage(store, stored));
    if (params.containsKey("pendingOperationId") || params.containsKey("pendingText")) {
      String pending = uuid(params, "pendingOperationId");
      String text = string(params, "pendingText", 65536);
      boolean accepted =
          store
              .admission(id, pending)
              .filter(row -> !row.waking() && row.input().text().equals(text))
              .isPresent();
      fields.put("accepted", accepted);
    }
    if (current == null) {
      Map<String, Object> view = stored.view();
      Optional<Turn> unbound =
          session == null
              ? stored.turns().stream().filter(Turn::live).findFirst()
              : session.getBindings().unbound();
      unbound.ifPresent(turn -> view.putAll(DesktopTaskBindings.target(turn)));
      view.putAll(fields);
      reply(request, view);
      return;
    }
    synchronized (current) {
      Map<String, Object> view = current.view();
      session
          .getBindings()
          .unbound()
          .ifPresent(turn -> view.putAll(DesktopTaskBindings.target(turn)));
      view.putAll(fields);
      reply(request, view);
    }
  }

  /** 摘要模型不使用项目工具。线程只持有本次授权，其他会话和本会话翻页不必等待。 */
  private void compact(String request, String id, Map<String, Object> params) {
    Conversation current = store.require(id);
    if (current.turns().stream().anyMatch(Turn::live) || compacting.size() >= MAX_RUNS) {
      throw new DesktopFailure(DesktopFailure.BUSY);
    }
    if (!Objects.equals(current.root(), expected(params))
        || !Objects.equals(current.root(), grant(current.workspace()))) {
      throw new DesktopFailure(MISMATCH);
    }
    ModelTarget target = modelTarget(params);
    String credential = key(params, target.model(), null);
    String operation = uuid(params, OPERATION);
    String instruction =
        params.get("instruction") == null ? null : string(params, "instruction", 1000);
    Thread worker =
        Thread.ofVirtual()
            .name("desktop-compact")
            .unstarted(
                () -> {
                  Map<String, Object> response;
                  try {
                    Map<String, ?> result =
                        DesktopCompaction.compact(
                            store,
                            engine,
                            current,
                            target.provider(),
                            target.model(),
                            credential,
                            operation,
                            instruction);
                    response = Map.of(REQUEST_ID, request, "result", result);
                  } catch (RuntimeException failure) {
                    String code = DesktopFailure.modelError(failure);
                    response = Map.of(REQUEST_ID, request, "error", DesktopFailure.error(code));
                  } finally {
                    compacting.remove(id, Thread.currentThread());
                  }
                  output.accept(response);
                });
    if (compacting.putIfAbsent(id, worker) != null) {
      throw new DesktopFailure(DesktopFailure.BUSY);
    }
    worker.start();
  }

  private void control(String method, String id, Map<String, Object> params) {
    DesktopSession session = sessions.get(id);
    switch (method) {
      case "delete" -> {
        if (compacting.containsKey(id) || (session != null && session.busy())) {
          throw new DesktopFailure(DesktopFailure.BUSY);
        }
        if (session != null) {
          sessions.remove(id).close();
        }
        store.delete(id);
      }
      case "decide" -> {
        LocalRun current = session == null ? null : session.getBindings().current();
        if (current == null
            || !current.getOperationId().equals(uuid(params, OPERATION))
            || !current.lease().taskId().equals(uuid(params, TASK_ID))) {
          throw new DesktopFailure(DesktopFailure.EXPIRED);
        }
        if (!(params.get("approved") instanceof Boolean approved)) {
          throw new DesktopFailure(DesktopFailure.INVALID);
        }
        requireSlot(session);
        session.decide(current, uuid(params, "approvalId"), approved);
      }
      case STEER -> {
        if (session == null) {
          throw new DesktopFailure("child_expired");
        }
        session
            .getDelegation()
            .steer(
                uuid(params, TASK_ID),
                uuid(params, "childId"),
                uuid(params, OPERATION),
                string(params, "content", 4096));
      }
      default -> throw new DesktopFailure(DesktopFailure.INVALID);
    }
  }

  private static Grant expected(Map<String, Object> params) {
    return params.get(WORKSPACE) == null
        ? null
        : new Grant(
            string(params, WORKSPACE, 4096), string(params, Conversation.WORKSPACE_IDENTITY, 512));
  }

  /** 管道串行接纳用户消息、恢复和决定。取消与读取不受执行名额限制。 */
  private void requireSlot(DesktopSession session) {
    if ((session == null || !session.executing())
        && sessions.values().stream().filter(DesktopSession::executing).count() >= MAX_RUNS) {
      throw new DesktopFailure(DesktopFailure.BUSY);
    }
  }

  private DesktopSession open(Conversation before) {
    DesktopSession session = sessions.get(before.id());
    if (session != null) {
      return session;
    }
    sessions
        .values()
        .removeIf(
            other -> {
              if (other.busy()) {
                return false;
              }
              other.close();
              return true;
            });
    Grant root = before.root();
    session =
        new DesktopSession(
            store,
            before,
            engine,
            output,
            memory,
            input -> requireGrant(root == null ? null : root.path(), root, input));
    sessions.put(before.id(), session);
    return session;
  }

  private void resume(String request, String id, Map<String, Object> params) {
    Conversation stored = store.require(id);
    if (!Objects.equals(expected(params), stored.root())) {
      throw new DesktopFailure(MISMATCH);
    }
    ModelTarget target = modelTarget(params);
    DesktopMcp mcp = DesktopMcp.parse(params.get("mcp"));
    String key = key(params, target.model(), mcp);
    if (!Objects.equals(stored.root(), grant(stored.workspace()))) {
      throw new DesktopFailure(MISMATCH);
    }
    requireSlot(sessions.get(id));
    reply(request, open(stored).resume(target.provider(), target.model(), key, mcp));
  }

  private static String key(Map<String, Object> params, String model, DesktopMcp mcp) {
    String key = string(params, "apiKey", 8192);
    if (key.equals(model)
        || (mcp != null && mcp.credentialConflict(key, model))
        || !key.chars().allMatch(c -> c > 32 && c < 127)) {
      throw new DesktopFailure(DesktopFailure.INVALID);
    }
    return key;
  }

  private void send(String request, String id, Map<String, Object> params) {
    Grant expected = expected(params);
    String workspace = expected == null ? null : expected.path();
    DesktopMcp mcp = DesktopMcp.parse(params.get("mcp"));
    Input input = input(params, workspace, mcp);
    DesktopSession session = sessions.get(id);
    Optional<Conversation> found =
        session == null ? store.load(id) : Optional.of(session.getJournal().current());
    if (found.isPresent()) {
      Conversation existing = found.get();
      if (!Objects.equals(expected, existing.root())) {
        throw new DesktopFailure(MISMATCH);
      }
      Optional<DesktopStore.Admission> prior =
          input.replay(
              operation -> store.admission(id, operation),
              row -> row.waking() ? null : row.input());
      if (prior.isPresent()) {
        reply(request, Map.of(TASK_ID, prior.get().taskId()));
        return;
      }
      if (compacting.containsKey(id)
          || existing.last().active()
          || (session == null
              ? existing.turns().stream().anyMatch(Turn::live)
              : session.getBindings().unbound().isPresent())) {
        throw new DesktopFailure(DesktopFailure.BUSY);
      }
    }
    String key = key(params, input.model(), mcp);
    CommandMode mode = requireGrant(workspace, expected, input);
    Conversation before = found.orElseGet(() -> Conversation.empty(id, expected));
    requireSlot(session);
    DesktopSession target = open(before);
    try {
      target.send(input, key, mode, mcp, taskId -> reply(request, Map.of(TASK_ID, taskId)));
    } finally {
      if (target.getJournal().current().turns().isEmpty()) {
        sessions.remove(id).close();
      }
    }
  }

  private CommandMode requireGrant(String workspace, Grant expected, Input input) {
    // 用户选中目录后到首次受理前也可能发生同名替换。重试沿用选择时的身份。
    if (!Objects.equals(expected, grant(workspace))) {
      throw new DesktopFailure(MISMATCH);
    }
    if (input.commandMode() == null) {
      return CommandMode.NONE;
    }
    if (CommandMode.SHELL.wire().equals(input.commandMode())) {
      CommandMode actual = WorkspaceTools.commandMode(Path.of(workspace), macApp);
      if (actual != CommandMode.NONE) {
        return actual;
      }
    }
    throw new DesktopFailure("command_unavailable");
  }

  private Grant grant(String workspace) {
    if (workspace == null) {
      return null;
    }
    try {
      Path selected = Path.of(workspace);
      if (!selected.isAbsolute() || !selected.equals(selected.normalize())) {
        throw new DesktopFailure(DesktopFailure.INVALID);
      }
      Path root = WorkspaceTools.validateRoot(selected, store.directory());
      BasicFileAttributes attrs =
          Files.readAttributes(root, BasicFileAttributes.class, LinkOption.NOFOLLOW_LINKS);
      if (attrs.fileKey() == null || !attrs.isDirectory() || !Files.isReadable(root)) {
        throw new DesktopFailure(DesktopFailure.UNAVAILABLE);
      }
      return new Grant(workspace, attrs.fileKey().toString());
    } catch (IOException | IllegalArgumentException | SecurityException error) {
      throw new DesktopFailure(DesktopFailure.UNAVAILABLE);
    }
  }

  /**
   * @param provider 允许连接的模型供应商
   * @param model 已校验的模型名称
   */
  private record ModelTarget(String provider, String model) {}

  private static ModelTarget modelTarget(Map<String, Object> params) {
    String provider = string(params, "provider", 12);
    String model = string(params, "model", 160);
    if (!Set.of("openai", "gemini").contains(provider) || !MODEL.matcher(model).matches()) {
      throw new DesktopFailure(DesktopFailure.INVALID);
    }
    return new ModelTarget(provider, model);
  }

  private static Input input(Map<String, Object> params, String workspace, DesktopMcp mcp) {
    ModelTarget target = modelTarget(params);
    String access = string(params, "access", 10);
    if (!Set.of(READ, "edit", AgentToolNames.EXECUTE).contains(access)
        || (workspace == null && !READ.equals(access))) {
      throw new DesktopFailure(DesktopFailure.INVALID);
    }
    String mode =
        AgentToolNames.EXECUTE.equals(access)
            ? string(params, Conversation.COMMAND_MODE, 12)
            : null;
    if ((mode == null && params.containsKey(Conversation.COMMAND_MODE))
        || (mode != null && !CommandMode.SHELL.wire().equals(mode))) {
      throw new DesktopFailure(DesktopFailure.INVALID);
    }
    return Input.builder()
        .operationId(uuid(params, OPERATION))
        .text(string(params, "text", 65536))
        .provider(target.provider())
        .model(target.model())
        .access(access)
        .commandMode(mode)
        .mcpFingerprint(mcp == null ? null : mcp.fingerprint())
        .build();
  }

  private static String conversationId(Map<String, Object> params) {
    return uuid(params, "conversationId");
  }

  private static String uuid(Map<String, Object> params, String name) {
    String value = string(params, name, 36);
    if (!UuidValidator.isCanonical(value)) {
      throw new DesktopFailure(DesktopFailure.INVALID);
    }
    return UuidValidator.requireCanonical(value);
  }

  static String string(Map<String, Object> params, String name, int max) {
    if (!(params.get(name) instanceof String value) || value.isBlank() || value.length() > max) {
      throw new DesktopFailure(DesktopFailure.INVALID);
    }
    return value;
  }

  private void reply(String request, Map<String, ?> result) {
    output.accept(Map.of(REQUEST_ID, request, "result", result));
  }

  @Override
  public void close() {
    compacting.values().forEach(Thread::interrupt);
    sessions.values().forEach(DesktopSession::close);
    sessions.clear();
  }
}
