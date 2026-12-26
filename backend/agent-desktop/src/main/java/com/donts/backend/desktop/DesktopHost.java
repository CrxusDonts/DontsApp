package com.donts.backend.desktop;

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
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.function.Consumer;
import java.util.regex.Pattern;
import lombok.RequiredArgsConstructor;

/** stdin 单线程串行接纳。每个对话只容许一轮，同一进程的其他对话可独立执行或取消。 */
@RequiredArgsConstructor
final class DesktopHost implements AutoCloseable {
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
  private final DesktopStore files;

  /** 本机模型执行入口。 */
  private final DesktopEngine engine;

  /** 协议响应和事件使用同一个有序输出。 */
  private final Consumer<Map<String, Object>> output;

  /** 一个账号目录只允许一个记忆管理实例，在并发会话间协调修订和原子持久化。 */
  private final DesktopMemory memory;

  /** Flutter 应用只允许通过包内签名服务执行命令。 */
  private final boolean macApp;

  /** 仅在本进程内有效的运行代次。 */
  private final Map<String, LocalRun> runs = new ConcurrentHashMap<>();

  /** 上限在接纳时检查，避免在队列中长时间持有用户密钥。 */
  private final ExecutorService executor = Executors.newVirtualThreadPerTaskExecutor();

  void handle(String request, String method, Map<String, Object> params) {
    switch (method) {
      case "hello" -> reply(request, Map.of("version", 2));
      case "capabilities" -> {
        Grant selected = grant(string(params, WORKSPACE, 4096));
        CommandMode mode = WorkspaceTools.commandMode(Path.of(selected.path()), macApp);
        reply(
            request,
            Map.of(
                Conversation.WORKSPACE_IDENTITY,
                selected.identity(),
                AgentToolNames.EXECUTE,
                mode != CommandMode.NONE,
                Conversation.COMMAND_MODE,
                mode.wire()));
      }
      case "memory" -> reply(request, memory.manage(params));
      case "list" -> reply(request, Map.of("conversations", files.list()));
      case "get" -> get(request, conversationId(params));
      case "send" -> send(request, conversationId(params), params);
      case "cancel", "delete", "decide", "cancelChild" -> {
        control(method, conversationId(params), params);
        reply(request, Map.of());
      }
      default -> throw new DesktopFailure(DesktopFailure.INVALID);
    }
  }

  private void get(String request, String id) {
    LocalRun current = runs.get(id);
    if (current == null) {
      Conversation stored = files.require(id);
      // 最后一次落盘失败时，不能把磁盘上的旧运行状态冒充成仍可控制的任务。
      if (stored.last().active()) {
        throw new DesktopFailure(DesktopFailure.STORAGE);
      }
      reply(request, stored.view());
      return;
    }
    // 保持快照和后续增量不交错。
    synchronized (current) {
      reply(request, current.view());
    }
  }

  private void control(String method, String id, Map<String, Object> params) {
    LocalRun current = runs.get(id);
    switch (method) {
      case "delete" -> {
        if (current != null) {
          throw new DesktopFailure(DesktopFailure.BUSY);
        }
        files.delete(id);
      }
      case "decide" -> {
        if (current == null) {
          throw new DesktopFailure(DesktopFailure.EXPIRED);
        }
        if (!(params.get("approved") instanceof Boolean approved)) {
          throw new DesktopFailure(DesktopFailure.INVALID);
        }
        current.decide(uuid(params, "approvalId"), approved);
      }
      case "cancelChild" -> {
        if (current == null) {
          throw new DesktopFailure("child_expired");
        }
        current.stopChild(uuid(params, TASK_ID), uuid(params, "childId"));
      }
      case "cancel" -> {
        if (current != null) {
          current.cancel();
        } else {
          files.require(id);
        }
      }
      default -> throw new DesktopFailure(DesktopFailure.INVALID);
    }
  }

  private void send(String request, String id, Map<String, Object> params) {
    String workspace = params.get(WORKSPACE) == null ? null : string(params, WORKSPACE, 4096);
    Grant expected =
        workspace == null
            ? null
            : new Grant(workspace, string(params, Conversation.WORKSPACE_IDENTITY, 512));
    DesktopMcp mcp = DesktopMcp.parse(params.get("mcp"));
    Input input = input(params, workspace, mcp);
    // 接纳串行，执行线程只会移除已结束的任务。读盘前冻结占用状态，避免用终态写入前的旧快照接纳下一轮。
    boolean busy = runs.containsKey(id);
    Optional<Conversation> found = files.load(id);
    if (found.isPresent()) {
      Conversation existing = found.get();
      if (!Objects.equals(expected, existing.root())) {
        throw new DesktopFailure(MISMATCH);
      }
      for (Turn turn : existing.turns()) {
        if (turn.input().operationId().equals(input.operationId())) {
          if (!turn.input().equals(input)) {
            throw new DesktopFailure("operation_conflict");
          }
          reply(request, Map.of(TASK_ID, turn.taskId()));
          return;
        }
      }
      if (existing.last().active() && !busy) {
        throw new DesktopFailure(DesktopFailure.STORAGE);
      }
    }
    if (busy || runs.size() >= MAX_RUNS) {
      throw new DesktopFailure(DesktopFailure.BUSY);
    }
    String key = string(params, "apiKey", 8192);
    if (key.equals(input.model())
        || (mcp != null && mcp.credentialConflict(key, input.model()))
        || !key.chars().allMatch(c -> c > 32 && c < 127)) {
      throw new DesktopFailure(DesktopFailure.INVALID);
    }
    CommandMode mode = requireGrant(workspace, expected, input);
    Conversation before =
        found.orElseGet(() -> new Conversation(Conversation.VERSION, id, expected, 0, List.of()));
    Conversation admitted = before.admit(input);
    LocalRun current = new LocalRun(admitted, files, output, mode);
    files.admit(admitted);
    runs.put(id, current);
    reply(request, Map.of(TASK_ID, current.lease().taskId()));
    executor.execute(() -> execute(current, admitted, key, mcp));
  }

  private CommandMode requireGrant(String workspace, Grant expected, Input input) {
    // 用户选中目录后到首次受理前也可能发生同名替换。重试沿用选择时的身份。
    if (!Objects.equals(expected, grant(workspace))) {
      throw new DesktopFailure(MISMATCH);
    }
    if (input.commandMode() == null) {
      return CommandMode.NONE;
    }
    // 旧 pipeline 只参与已接纳操作的幂等比对，不能触发 Shell 探测或获得新的命令授权。
    if (CommandMode.SHELL.wire().equals(input.commandMode())) {
      CommandMode actual = WorkspaceTools.commandMode(Path.of(workspace), macApp);
      if (actual != CommandMode.NONE) {
        return actual;
      }
    }
    throw new DesktopFailure("command_unavailable");
  }

  private void execute(LocalRun current, Conversation admitted, String key, DesktopMcp mcp) {
    String answer = null;
    String failure = null;
    try {
      current.assertActive(current.lease());
      Path root = admitted.root() == null ? null : Path.of(admitted.workspace());
      DesktopMcp.Session external = mcp == null ? null : mcp.bind(current, current::keepRunning);
      answer =
          engine.execute(current, admitted, root, key, memory.bind(current, admitted), external);
    } catch (RuntimeException | LinkageError error) {
      failure = DesktopFailure.modelError(error);
    } finally {
      if (answer == null && failure == null) {
        failure = "internal_error";
      }
      current.finish(answer, failure, () -> runs.remove(admitted.id(), current));
    }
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
      Path root = WorkspaceTools.validateRoot(selected, files.directory());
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

  private static Input input(Map<String, Object> params, String workspace, DesktopMcp mcp) {
    String provider = string(params, "provider", 12);
    String model = string(params, "model", 160);
    String access = params.containsKey("access") ? string(params, "access", 10) : READ;
    if (!Set.of("openai", "gemini").contains(provider)
        || !MODEL.matcher(model).matches()
        || !Set.of(READ, "edit", AgentToolNames.EXECUTE).contains(access)
        || (workspace == null && !READ.equals(access))) {
      throw new DesktopFailure(DesktopFailure.INVALID);
    }
    String mode =
        AgentToolNames.EXECUTE.equals(access)
            ? string(params, Conversation.COMMAND_MODE, 12)
            : null;
    if ((mode == null && params.containsKey(Conversation.COMMAND_MODE))
        || (mode != null && !Set.of("pipeline", "shell").contains(mode))) {
      throw new DesktopFailure(DesktopFailure.INVALID);
    }
    return Input.builder()
        .operationId(uuid(params, "operationId"))
        .text(string(params, "text", 65536))
        .provider(provider)
        .model(model)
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
    output.accept(Map.of("id", request, "result", result));
  }

  @Override
  public void close() {
    runs.values().forEach(LocalRun::cancel);
    executor.shutdown();
    try {
      if (!executor.awaitTermination(2, TimeUnit.SECONDS)) {
        executor.shutdownNow();
      }
    } catch (InterruptedException interrupted) {
      executor.shutdownNow();
      Thread.currentThread().interrupt();
    }
    runs.forEach(
        (id, run) -> run.finish(null, DesktopFailure.CANCELLED, () -> runs.remove(id, run)));
  }
}
