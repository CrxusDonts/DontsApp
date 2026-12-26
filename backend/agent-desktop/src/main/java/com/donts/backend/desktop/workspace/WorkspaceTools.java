package com.donts.backend.desktop.workspace;

import com.donts.backend.agent.application.execution.tool.ToolInputSchema;
import com.donts.backend.agent.application.execution.tool.ToolSchemas;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.context.BoundedToolOutput;
import com.donts.backend.common.json.JsonUtils;
import com.google.common.base.Utf8;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolResultState;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.ToolBase;
import io.agentscope.core.tool.ToolCallParam;
import java.io.IOException;
import java.nio.file.DirectoryIteratorException;
import java.nio.file.NoSuchFileException;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CancellationException;
import java.util.function.BooleanSupplier;
import java.util.function.Function;
import reactor.core.publisher.Mono;
import reactor.core.scheduler.Schedulers;

/** 单次本地任务可见的 AgentScope 工具。IO 和审批等待均在有界工作线程上运行。 */
public final class WorkspaceTools {
  /** 经实际执行探测的本机命令范围。 */
  public enum CommandMode {
    /** 未通过任何探针。 */
    NONE,
    /** 只允许处理工作区标准输入的系统工具。 */
    PIPELINE,
    /** 独立进程可单独收紧网络和文件权限。 */
    SHELL,
    /** App Sandbox 客户端只通过包内的独立签名 XPC 服务启动受限 Shell。 */
    APP_SHELL;

    /** 前端只选择权限。如何启动服务由 Java 宿主判定，不能由发送方指定。 */
    public String wire() {
      return (this == APP_SHELL ? SHELL : this).name().toLowerCase(java.util.Locale.ROOT);
    }
  }

  /** 工具回执中的状态字段。 */
  static final String STATUS = "status";

  /** 工作区内的相对路径参数名。 */
  private static final String PATH = "path";

  /**
   * 搜索字面量，禁止动态正则表达式。
   */
  private static final String QUERY = "query";

  /**
   * 文本按 UTF-16 偏移、目录或搜索按条目索引续读。
   */
  private static final String OFFSET = "offset";

  /** 目录与文件共用的只读分页入参。 */
  private static final Map<String, Object> READ_FIELDS =
      Map.of(PATH, ToolSchemas.stringRange(1, 4096), OFFSET, ToolSchemas.integerMin(0));

  /** 当前工作区授权。 */
  private final WorkspaceFiles files;

  /** 初始化后冻结的能力集合，未注册的操作无法被模型调用。 */
  private final List<AgentTool> tools;

  public WorkspaceTools(Path root, BooleanSupplier active, WorkspaceApproval approval) {
    this(root, active, approval, true);
  }

  public WorkspaceTools(
      Path root, BooleanSupplier active, WorkspaceApproval approval, boolean allowExecute) {
    this(
        root,
        active,
        approval,
        allowExecute && approval != null ? commandMode(root) : CommandMode.NONE);
  }

  /** 接纳时已按宿主上限和申请模式验证。装配工具时不重新选择或扩大执行模式。 */
  public WorkspaceTools(
      Path root, BooleanSupplier active, WorkspaceApproval approval, CommandMode mode) {
    files = new WorkspaceFiles(root, active);
    List<AgentTool> available = new ArrayList<>();
    available.add(
        bind(
            AgentToolNames.LIST_FILES,
            "列出本机工作区目录的可访问条目。path 默认是根目录 .，目录名末尾有 /，按 nextOffset 续读。",
            READ_FIELDS,
            List.of(),
            true,
            this::list));
    available.add(
        bind(
            AgentToolNames.READ_FILE,
            "按工作区相对路径读取最多 1 MiB 的 UTF-8 文本。每页 16 KiB，按 nextOffset 续读。",
            READ_FIELDS,
            List.of(PATH),
            true,
            (id, args) ->
                files.readPage(
                    WorkspaceFiles.relative(args.get(PATH), false),
                    ToolInputSchema.integer(args, OFFSET, 0, 0, WorkspaceFiles.MAX_BYTES))));
    Map<String, Object> searchFields = new HashMap<>(READ_FIELDS);
    searchFields.put(QUERY, ToolSchemas.stringRange(1, WorkspaceSearch.MAX_QUERY));
    available.add(
        bind(
            AgentToolNames.SEARCH_FILES,
            "在本机目录（path 默认 .）递归搜索文件名和 UTF-8 文本。query 不区分大小写，按字面匹配，"
                + "返回相对路径、行号和片段。按 nextOffset 续读，scanLimited 时请缩小目录范围。",
            Map.copyOf(searchFields),
            List.of(QUERY),
            true,
            (id, args) -> {
              Path path = WorkspaceFiles.relative(args.getOrDefault(PATH, "."), true);
              int offset = ToolInputSchema.integer(args, OFFSET, 0, 0, Integer.MAX_VALUE);
              WorkspaceSearch search = new WorkspaceSearch(files, args.get(QUERY), offset);
              return search.run(path);
            }));
    if (approval != null) {
      WorkspaceEffects effects = new WorkspaceEffects(files, approval);
      WorkspaceEditor editor = new WorkspaceEditor(files, effects);
      Map<String, Object> path = ToolSchemas.stringRange(1, 4096);
      Map<String, Object> content = ToolSchemas.stringMax(WorkspaceEditor.MAX_CHANGE);
      available.add(
          bind(
              AgentToolNames.WRITE_FILE,
              "经用户单次批准，在已有目录新建一个 UTF-8 文件。不能覆盖已有文件，单次变更预览最多 64 KiB。",
              Map.of(PATH, path, "content", content),
              List.of(PATH, "content"),
              false,
              editor::write));
      available.add(
          bind(
              AgentToolNames.EDIT_FILE,
              "先读取本机文件，再将唯一匹配的 old_string 精确替换为 new_string。变更预览最多 64 KiB，须用户批准。",
              Map.of(PATH, path, "old_string", content, "new_string", content),
              List.of(PATH, "old_string", "new_string"),
              false,
              editor::edit));
      if (mode != CommandMode.NONE) {
        MacWorkspaceCommand command = new MacWorkspaceCommand(files, effects, mode);
        Map<String, Object> fields = new HashMap<>();
        fields.put("command", ToolSchemas.stringRange(1, MacWorkspaceCommand.MAX_CHARS));
        fields.put("timeout_seconds", ToolSchemas.integerRange(1, MacWorkspaceCommand.MAX_SECONDS));
        if (mode == CommandMode.APP_SHELL) {
          fields.put(MacWorkspaceCommand.GIT_READ, ToolSchemas.bool());
        }
        available.add(
            bind(
                AgentToolNames.EXECUTE,
                mode == CommandMode.PIPELINE
                    ? MacTextPipeline.DESCRIPTION
                    : MacWorkspaceCommand.description(mode),
                Map.copyOf(fields),
                List.of("command"),
                false,
                command::execute));
      }
    }
    tools = List.copyOf(available);
  }

  /** 校验工作区与宿主私有数据目录互不包含，返回可用于绑定会话的规范路径。 */
  public static Path validateRoot(Path selected, Path dataDir) {
    try {
      return WorkspaceFiles.validateRoot(selected, dataDir);
    } catch (IOException invalid) {
      throw new IllegalArgumentException("请选择有效的项目目录，不能使用系统、用户主目录或会话数据目录。");
    }
  }

  /** 在请求命令权限前探测当前工作区能否建立所需的系统隔离。 */
  public static CommandMode commandMode(Path selected) {
    return commandMode(selected, false);
  }

  /** 应用探测私有 XPC 服务。独立执行器自行探测 Seatbelt。两者都可回到只读文本能力。 */
  public static CommandMode commandMode(Path selected, boolean app) {
    try {
      WorkspaceFiles workspace = new WorkspaceFiles(selected, () -> true);
      return MacWorkspaceCommand.detect(workspace, app);
    } catch (IllegalArgumentException | SecurityException invalid) {
      return CommandMode.NONE;
    }
  }

  /** 比对宿主持久化的目录身份，防止新任务沿用已被同名替换的旧工作区授权。 */
  public boolean matchesRoot(String identity) {
    return files.getRootKey().toString().equals(identity);
  }

  public List<AgentTool> tools() {
    return tools;
  }

  private Map<String, Object> list(String callId, Map<String, Object> args) throws IOException {
    Path path = WorkspaceFiles.relative(args.getOrDefault(PATH, "."), true);
    List<String> entries = files.list(path);
    int offset = ToolInputSchema.integer(args, OFFSET, 0, 0, entries.size());
    int end = offset;
    int remaining = BoundedToolOutput.MAX_READ_BYTES;
    while (end < entries.size() && end - offset < 200) {
      remaining -= Utf8.encodedLength(entries.get(end)) + 3;
      if (remaining < 0) {
        break;
      }
      end++;
    }
    Map<String, Object> page = new HashMap<>();
    page.put(PATH, path.toString());
    page.put("entries", entries.subList(offset, end));
    page.put("truncated", end < entries.size());
    if (end < entries.size()) {
      page.put("nextOffset", end);
    }
    return page;
  }

  private AgentTool bind(
      String name,
      String description,
      Map<String, Object> fields,
      List<String> required,
      boolean readOnly,
      Action action) {
    ToolInputSchema<Map<String, Object>> schema =
        ToolInputSchema.object(fields, required, Function.identity());
    ToolBase.Builder definition =
        ToolBase.builder()
            .name(name)
            .description(description)
            .inputSchema(schema.jsonSchema())
            .readOnly(readOnly)
            .concurrencySafe(readOnly);
    return new ToolBase(definition) {
      @Override
      public Mono<ToolResultBlock> callAsync(ToolCallParam parameter) {
        String id = parameter.getToolUseBlock().getId();
        return Mono.fromCallable(() -> invoke(id, parameter.getInput(), schema, action))
            .map(result -> result.withIdAndName(id, name))
            .subscribeOn(Schedulers.boundedElastic());
      }
    };
  }

  private ToolResultBlock invoke(
      String id,
      Map<String, Object> args,
      ToolInputSchema<Map<String, Object>> schema,
      Action action) {
    try {
      files.requireActive();
      Map<String, Object> payload = new HashMap<>(action.run(id, schema.decode(args)));
      files.requireActive();
      if (WorkspaceFailure.ERROR.equals(payload.get(STATUS))) {
        return ToolResultBlock.error(JsonUtils.toJson(payload));
      }
      payload.put(STATUS, "ok");
      return ToolResultBlock.text(JsonUtils.toJson(payload)).withState(ToolResultState.SUCCESS);
    } catch (InterruptedException interrupted) {
      Thread.currentThread().interrupt();
      return error("denied", "cancelled", "本次操作已取消。");
    } catch (CancellationException cancelled) {
      if (!Thread.currentThread().isInterrupted()) {
        throw cancelled;
      }
      return error("denied", "cancelled", "本次操作已取消。");
    } catch (WorkspaceFailure failure) {
      return error(failure.getStatus(), failure.getCode(), failure.getMessage());
    } catch (IllegalArgumentException invalid) {
      return error(WorkspaceFailure.ERROR, "invalid_input", "请核对工具参数、相对路径和分页偏移量。");
    } catch (NoSuchFileException missing) {
      return error(WorkspaceFailure.ERROR, "not_found", "文件或父目录不存在。");
    } catch (IOException | DirectoryIteratorException | UnsupportedOperationException failure) {
      return error(WorkspaceFailure.ERROR, "io_error", "无法安全访问工作区，请核对路径、文件类型或访问权限。");
    }
  }

  private static ToolResultBlock error(String status, String code, String message) {
    return ToolResultBlock.error(
        JsonUtils.toJson(Map.of(STATUS, status, "code", code, "message", message)));
  }

  @FunctionalInterface
  private interface Action {
    Map<String, Object> run(String id, Map<String, Object> args)
        throws IOException, InterruptedException;
  }
}
