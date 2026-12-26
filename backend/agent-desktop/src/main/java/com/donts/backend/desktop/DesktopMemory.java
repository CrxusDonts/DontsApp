package com.donts.backend.desktop;

import static com.donts.backend.agent.infrastructure.engine.memory.MemoryToolProtocol.ACTION_CORRECT;
import static com.donts.backend.agent.infrastructure.engine.memory.MemoryToolProtocol.ACTION_FORGET;
import static com.donts.backend.agent.infrastructure.engine.memory.MemoryToolProtocol.ACTION_LIST;
import static com.donts.backend.agent.infrastructure.engine.memory.MemoryToolProtocol.ACTION_SAVE;

import com.donts.backend.agent.application.execution.dto.ToolOutcome;
import com.donts.backend.agent.application.execution.tool.ToolActionSchema;
import com.donts.backend.agent.application.execution.tool.ToolInputSchema;
import com.donts.backend.agent.application.execution.tool.ToolSchemas;
import com.donts.backend.agent.application.memory.dto.PreferenceEvidence;
import com.donts.backend.agent.application.memory.dto.PreferenceListPage;
import com.donts.backend.agent.application.memory.dto.PreferenceReceipt;
import com.donts.backend.agent.application.memory.port.MemoryRecall;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.memory.service.PersonalMemoryPolicy;
import com.donts.backend.agent.domain.memory.service.PreferenceTextSanitizer;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.NativeToolFailure;
import com.donts.backend.agent.infrastructure.engine.memory.MemoryToolProtocol;
import com.donts.backend.agent.infrastructure.engine.memory.MemoryToolProtocol.Input;
import com.donts.backend.agent.infrastructure.persistence.memory.PreferenceRecallProjector;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.common.validation.UuidValidator;
import com.donts.backend.desktop.Conversation.Grant;
import com.donts.backend.desktop.DesktopMemoryFile.Entry;
import com.donts.backend.desktop.DesktopMemoryFile.Snapshot;
import com.donts.backend.desktop.workspace.WorkspaceRequest;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolResultState;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.ToolBase;
import io.agentscope.core.tool.ToolCallParam;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.function.Function;
import reactor.core.publisher.Mono;
import reactor.core.scheduler.Schedulers;

/** 一台设备、一个账号的长期偏好。管理操作与模型工具使用不同的协议和授权入口。 */
final class DesktopMemory {
  /** 管理命令修改本机开关。 */
  private static final String SETTINGS = "settings";

  /** 清空整个账号，不开放给模型。 */
  private static final String CLEAR = "clear";

  /** 账号或条目的预期修订号。 */
  private static final String REVISION = "revision";

  /** 需更正或撤回的条目标识。 */
  private static final String ID = "id";

  /** 与用户核对的主题。 */
  private static final String TOPIC = "topic";

  /** 可选适用场景，只描述条目本身。 */
  private static final String SCOPE = "scope";

  /** 手工更正的记忆正文。 */
  private static final String CONTENT = "content";

  /** 本机个人记忆开关。 */
  private static final String ENABLED = "enabled";

  /** 仅可直接管理现有记忆，不从管理协议接收任意目录或文件标识。 */
  private static final ToolInputSchema<Map<String, Object>> MANAGEMENT =
      new ToolActionSchema()
          .action(ACTION_LIST, List.of())
          .action(SETTINGS, List.of(REVISION, ENABLED))
          .action(CLEAR, List.of(REVISION))
          .action(ACTION_FORGET, List.of(ID, REVISION))
          .action(ACTION_CORRECT, List.of(ID, REVISION, CONTENT), TOPIC, SCOPE)
          .compile(
              Map.of(
                  REVISION, ToolSchemas.integerMin(1),
                  ENABLED, ToolSchemas.bool(),
                  ID, ToolSchemas.stringRange(36, 36),
                  CONTENT, ToolSchemas.stringRange(1, PersonalMemoryPolicy.ASSERTION_LIMIT),
                  TOPIC, ToolSchemas.stringRange(2, PersonalMemoryPolicy.TOPIC_LIMIT),
                  SCOPE, ToolSchemas.stringRange(1, PersonalMemoryPolicy.SCOPE_LIMIT)),
              Set.of(ACTION_LIST),
              Function.identity());

  /** 只向模型提供长期记忆动作，不公开历史会话检索。 */
  private static final ToolInputSchema<Input> TOOL = MemoryToolProtocol.personal();

  /** 所属账号的私有存储。 */
  private final DesktopMemoryFile file;

  DesktopMemory(DesktopStore account) {
    file = new DesktopMemoryFile(account);
  }

  /** 不按项目过滤的管理视图只允许本机用户在私有管道中直接访问。 */
  Map<String, Object> manage(Map<String, Object> params) {
    try {
      Map<String, Object> args = MANAGEMENT.decode(params);
      String action = ToolInputSchema.text(args, "action");
      Snapshot saved = file.read();
      if (ACTION_LIST.equals(action)) {
        return saved.view();
      }
      long revision = ((Number) args.get(REVISION)).longValue();
      Snapshot next =
          switch (action) {
            case SETTINGS -> saved.configure(revision, (boolean) args.get(ENABLED), false);
            case CLEAR -> saved.configure(revision, saved.enabled(), true);
            case ACTION_CORRECT, ACTION_FORGET -> {
              String id = UuidValidator.requireCanonical(ToolInputSchema.text(args, ID));
              Entry old = saved.require(id, revision);
              Entry changed = null;
              if (ACTION_CORRECT.equals(action)) {
                PreferenceEvidence evidence =
                    new PreferenceEvidence(
                        ToolInputSchema.text(args, TOPIC),
                        ToolInputSchema.text(args, SCOPE),
                        ToolInputSchema.text(args, CONTENT),
                        null);
                changed = Entry.propose(old.root(), old, evidence);
              }
              yield saved.change(old, changed);
            }
            default -> throw new DesktopFailure(DesktopFailure.INVALID);
          };
      file.replace(saved, next);
      return next.view();
    } catch (IllegalArgumentException | BusinessException invalid) {
      throw new DesktopFailure(DesktopFailure.INVALID);
    }
  }

  /** 损坏的记忆文件不应阻塞普通对话。管理面与显式工具调用仍报告存储错误。 */
  private Snapshot readableMemory() {
    try {
      return file.read();
    } catch (DesktopFailure unreadable) {
      return null;
    }
  }

  /** 会话授权和当前消息只取自已经接纳的本轮，不接受模型自报。 */
  Session bind(LocalRun run, Conversation conversation) {
    RunLease lease = run.lease();
    if (!conversation.id().equals(lease.conversationId())
        || !conversation.last().taskId().equals(lease.taskId())) {
      throw new DesktopFailure(DesktopFailure.INVALID);
    }
    return new Session(run, conversation);
  }

  /** 仅本轮有效。每次模型请求都重读开关和有效条目，审批前后的文件修订必须一致。 */
  final class Session extends ToolBase implements MemoryRecall {
    /** 已接纳的本轮租约和审批记录。 */
    private final LocalRun run;

    /** 已绑定的目录及其文件系统身份，空值对应无目录对话。 */
    private final Grant root;

    /** 仅核对本轮用户原话，不读取文件、历史答复或工具结果作为新记忆。 */
    private final String message;

    /** 开始时未授权的能力不能在运行中开启。 */
    private final boolean admitted;

    /** 重复订阅和相同调用号均不能重复写入。 */
    private final Set<String> seen = ConcurrentHashMap.newKeySet();

    private static ToolBase.Builder definition() {
      return ToolBase.builder()
          .name(AgentToolNames.MEMORY)
          .description(
              "本机长期记忆限同一项目，无项目对话单独共享。list 按关键词查找。仅在用户明确要求时提议 save、correct 或 forget，每项须确认。"
                  + "正文 assertion、主题 topic 和可选场景 scope 都须逐字摘自本轮用户原话。不能保存文件、工具输出或凭据。")
          .inputSchema(TOOL.jsonSchema())
          .readOnly(false)
          .concurrencySafe(false);
    }

    private Session(LocalRun run, Conversation conversation) {
      super(definition());
      this.run = run;
      root = conversation.root();
      message = conversation.last().input().text();
      Snapshot current = readableMemory();
      admitted = current != null && current.enabled();
    }

    List<AgentTool> tools() {
      return admitted ? List.of(this) : List.of();
    }

    @Override
    public String recall(RunLease lease) {
      run.assertActive(lease);
      if (!admitted) {
        return "";
      }
      Snapshot current = readableMemory();
      if (current == null) {
        return "";
      }
      List<Entry> active = current.active(root);
      return PreferenceRecallProjector.renderRecall(
          active.stream().map(Entry::projection).toList());
    }

    @Override
    public Mono<ToolResultBlock> callAsync(ToolCallParam call) {
      String id = call.getToolUseBlock().getId();
      return Mono.fromCallable(() -> invoke(id, call.getInput()))
          .subscribeOn(Schedulers.boundedElastic());
    }

    private ToolResultBlock invoke(String id, Map<String, Object> params) {
      try {
        run.assertActive(run.lease());
        Input input = TOOL.decode(params);
        Snapshot saved = file.read();
        if (!admitted || !saved.enabled()) {
          return receipt(id, MemoryToolProtocol.preferenceOutcome(PreferenceReceipt.disabled()));
        }
        if (ACTION_LIST.equals(input.action())) {
          PreferenceListPage page =
              PreferenceRecallProjector.listPage(
                  saved.active(root).stream().map(Entry::memory).toList(),
                  input.query(),
                  input.offset(),
                  input.limit());
          return receipt(id, MemoryToolProtocol.listOutcome(page));
        }
        if (id == null || id.isBlank() || !seen.add(id)) {
          return error(id, "duplicate_call", "本轮已处理该调用，请勿重放。");
        }
        return propose(id, input, saved);
      } catch (InterruptedException interrupted) {
        Thread.currentThread().interrupt();
        return error(id, DesktopFailure.CANCELLED, "本次确认已取消。");
      } catch (DesktopFailure failure) {
        return switch (failure.getMessage()) {
          case DesktopMemoryFile.CONFLICT ->
              error(id, DesktopMemoryFile.CONFLICT, "记忆已变更或不在当前范围，请先重新查询。");
          case DesktopFailure.INVALID -> error(id, "memory_rejected", "内容不安全、条目重复或已满。请先查询并核对已有条目。");
          case DesktopFailure.UNCERTAIN -> error(id, DesktopFailure.UNCERTAIN, "请用户核对记忆，不要自行重放。");
          default -> error(id, DesktopFailure.STORAGE, "无法安全读写本机记忆。");
        };
      } catch (IllegalArgumentException | BusinessException invalid) {
        return error(id, DesktopFailure.INVALID, "请核对记忆工具的动作和字段。");
      }
    }

    private boolean quoted(String text, String plain, String unchanged) {
      return text == null
          || text.equals(unchanged)
          || (message.contains(text) && plain.contains(text));
    }

    private ToolResultBlock propose(String id, Input input, Snapshot saved)
        throws InterruptedException {
      Entry old = null;
      if (!ACTION_SAVE.equals(input.action())) {
        old = saved.require(input.id(), input.revision());
        if (!Objects.equals(old.root(), root)) {
          throw new DesktopFailure(DesktopMemoryFile.CONFLICT);
        }
      }
      Entry next = null;
      if (!ACTION_FORGET.equals(input.action())) {
        PreferenceEvidence proposed = input.evidence();
        String plain = PreferenceTextSanitizer.forEvidence(message);
        if (!quoted(proposed.assertion(), plain, null)
            || !quoted(proposed.topic(), plain, old == null ? null : old.memory().topic())
            || !quoted(proposed.scope(), plain, old == null ? null : old.memory().scope())) {
          return error(
              id, "memory_source", "正文、主题和场景只能摘录本轮用户原话中的连续短句，不能摘录引用、代码、文件或工具内容。更正时可省略不变的主题和场景。");
        }
        next = Entry.propose(root, old, proposed);
        if (ACTION_SAVE.equals(input.action())) {
          Entry existing = next.duplicateIn(saved.active(root));
          if (existing != null) {
            return receipt(id, MemoryToolProtocol.preferenceOutcome(unchanged(next, existing)));
          }
        }
      }
      Snapshot changed = saved.change(old, next);
      WorkspaceRequest request = approval(id, saved, old, next);
      if (!run.confirm(request)) {
        return error(id, "approval_denied", "用户未批准本次记忆变更，请勿自行重试。");
      }
      commit(request, saved, changed);
      PreferenceReceipt result =
          next == null
              ? PreferenceReceipt.forgotten(old.memory().id(), old.memory().revision() + 1)
              : PreferenceReceipt.saved(
                  next.memory().id(), next.memory().revision(), "本次记忆已保存至本机。");
      return receipt(id, MemoryToolProtocol.preferenceOutcome(result));
    }

    /** 仅同一主题可提示更正目标，回执不携带原文、目录或其他主题的标识。 */
    private static PreferenceReceipt unchanged(Entry proposed, Entry existing) {
      if (!proposed.sameTopic(existing)) {
        return PreferenceReceipt.unchanged(null, null, "当前范围内已有相同内容的记忆，未重复新增。", null);
      }
      return PreferenceReceipt.unchanged(
          existing.memory().id(),
          existing.memory().revision(),
          "当前范围内同一主题与场景已有记忆，未重复新增。",
          "如用户明确要求更正，请使用 action=correct，id 取本回执的 memoryId，并传入本回执的 revision。更正仍需用户确认。");
    }

    private WorkspaceRequest approval(String id, Snapshot saved, Entry old, Entry next) {
      String action = old == null ? "新增" : next == null ? "遗忘" : "更正";
      String range =
          root == null ? "本账号所有未选项目的本机对话" : "本账号中同一项目的本机对话 " + JsonUtils.toJson(root.path());
      String preview =
          action
              + "本机长期记忆\n适用范围："
              + range
              + "\n开启记忆时，相关内容会提供给这些对话使用的模型服务。"
              + (old == null ? "" : "\n原记忆：" + describe(old))
              + (next == null ? "\n遗忘不会删除既有对话记录。" : "\n新记忆：" + describe(next));
      String digest =
          DigestUtils.sha256Hex(
              JsonUtils.toJson(
                  List.of(
                      run.lease().taskId(),
                      id,
                      root == null ? "" : root.identity(),
                      saved.revision(),
                      old == null ? "" : old.memory().id(),
                      next == null ? "" : next.memory().id(),
                      preview)));
      return new WorkspaceRequest(id, AgentToolNames.MEMORY, "本机长期记忆", preview, digest);
    }

    private void commit(WorkspaceRequest request, Snapshot saved, Snapshot changed) {
      boolean success = false;
      boolean unknown = false;
      try {
        run.fenced(
            run.lease(),
            () -> {
              file.replace(saved, changed);
              return null;
            });
        success = true;
      } catch (DesktopFailure failure) {
        unknown = DesktopFailure.UNCERTAIN.equals(failure.getMessage());
        throw failure;
      } finally {
        boolean interrupted = Thread.interrupted();
        try {
          if (unknown) {
            run.unknown(request);
          } else {
            run.completed(request, success);
          }
        } catch (RuntimeException unrecorded) {
          run.unknown(request);
          throw new DesktopFailure(DesktopFailure.UNCERTAIN);
        } finally {
          if (interrupted) {
            Thread.currentThread().interrupt();
          }
        }
      }
    }
  }

  private static String describe(Entry entry) {
    return "主题 "
        + entry.memory().topic()
        + (entry.memory().scope() == null ? "" : "，场景 " + entry.memory().scope())
        + "\n"
        + entry.memory().content();
  }

  private static ToolResultBlock receipt(String id, ToolOutcome<Object> outcome) {
    if (outcome instanceof ToolOutcome.Succeeded<Object> result) {
      return ToolResultBlock.text(JsonUtils.toJson(result.value()))
          .withState(ToolResultState.SUCCESS)
          .withIdAndName(id, AgentToolNames.MEMORY);
    }
    if (outcome instanceof ToolOutcome.Failed<Object> failure) {
      return error(id, failure.code(), failure.diagnostic());
    }
    throw new DesktopFailure(DesktopFailure.INVALID);
  }

  private static ToolResultBlock error(String id, String code, String reason) {
    return NativeToolFailure.ERROR.result(id, AgentToolNames.MEMORY, code, reason);
  }
}
