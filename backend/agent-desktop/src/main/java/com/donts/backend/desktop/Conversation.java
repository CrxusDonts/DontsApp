package com.donts.backend.desktop;

import com.donts.backend.agent.application.model.dto.ModelTokenUsage;
import com.donts.backend.agent.domain.task.model.ConversationDigest;
import com.donts.backend.agent.domain.task.model.ConversationExchange;
import com.donts.backend.agent.domain.task.model.HistoryWindow;
import com.donts.backend.agent.domain.task.model.TaskRef;
import com.donts.backend.desktop.workspace.ShellAccess;
import com.donts.backend.desktop.workspace.WorkspaceApproval.CommandReceipt;
import com.donts.backend.desktop.workspace.WorkspaceRequest;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.stream.Collectors;
import lombok.Builder;
import org.apache.commons.lang3.StringUtils;

/**
 * 整份会话原子替换。上次未结束的调用仅恢复显示，禁止在新进程中凭旧授权执行。
 *
 * @param version 文件格式版本，未来版本不得静默覆盖
 * @param id 本机 UUID，与服务端会话命名空间隔离
 * @param root 首次授权目录，允许无目录对话
 * @param updatedAt 本机最后写入时间，毫秒
 * @param turns 按首次接纳顺序排列的各轮输入及结果
 */
record Conversation(int version, String id, Grant root, long updatedAt, List<Turn> turns) {
  /** 当前文件格式。 */
  static final int VERSION = 1;

  /** 私有管道传递的目录身份，不能只比较路径名。 */
  static final String WORKSPACE_IDENTITY = "workspaceIdentity";

  /** 本轮实际授权的执行模式。 */
  static final String COMMAND_MODE = "commandMode";

  /** 正在模型或工具循环中。 */
  static final String RUNNING = "running";

  /** 结果已交付。 */
  static final String COMPLETED = "completed";

  /** 上次进程未完成任务。 */
  static final String INTERRUPTED = "interrupted";

  /** 已批准，但未能确认操作结果。 */
  static final String UNKNOWN = "unknown";

  /** 审批前等待用户，不继承到新进程。 */
  static final String AWAITING = "awaiting_approval";

  /** 任务失败。 */
  static final String FAILED = "failed";

  /**
   * @param path 用户原始选择的绝对路径
   * @param identity 所选目录自身的文件系统身份，防止同名替换
   */
  record Grant(String path, String identity) {}

  /**
   * 参与幂等比对的输入，不含凭据。
   * @param operationId 客户端操作号
   * @param text 原始消息
   * @param provider 官方模型提供方
   * @param model 模型名称
   * @param access 本轮项目访问上限
   * @param commandMode 仅允许执行命令时显式绑定，旧记录为空
   * @param mcpFingerprint 独立的外部连接授权摘要，不含令牌、地址和工具参数
   */
  @Builder
  record Input(
      String operationId,
      String text,
      String provider,
      String model,
      String access,
      String commandMode,
      String mcpFingerprint) {
    Input(String operationId, String text, String provider, String model, String access) {
      this(operationId, text, provider, model, access, null, null);
    }
  }

  /**
   * @param id 随机审批标识
   * @param tool 工具协议名
   * @param path 操作目标
   * @param digest 参数与版本绑定摘要
   * @param state 审批与执行状态
   * @param status 有明确工具回执时的成功或失败
   * @param gitRead 为真时表示本次请求使用 Git 只读权限，旧记录为空
   * @param runtime 本次单独请求的工具链，旧记录及未请求时为空
   * @param command 命令实际退出码和失败段，非命令或旧回执为空
   */
  @Builder(toBuilder = true)
  record Effect(
      String id,
      String tool,
      String path,
      String digest,
      String state,
      String status,
      Boolean gitRead,
      String runtime,
      CommandReceipt command) {
    static Effect pending(String id, WorkspaceRequest request) {
      ShellAccess access = request.shellAccess();
      return Effect.builder()
          .id(id)
          .tool(request.tool())
          .path(request.path())
          .digest(request.digest())
          .gitRead(access == ShellAccess.GIT ? Boolean.TRUE : null)
          .runtime(access == null ? null : access.getRuntime())
          .state(AWAITING)
          .build();
    }

    // 对话存储与审批报文只在这一处投影旧字段，工具内部只传递互斥的权限。
    void describeScope(Map<String, Object> details) {
      if (Boolean.TRUE.equals(gitRead)) {
        details.put("gitRead", true);
      }
      if (runtime != null) {
        details.put("runtime", runtime);
      }
    }

    Effect withState(String next) {
      return toBuilder().state(next).status(null).command(null).build();
    }
  }

  /**
   * @param tool 本机读工具名称
   * @param path 受限相对路径，不保存查询或正文
   * @param status 实际工具轨迹状态
   */
  record Step(String tool, String path, String status) {
    Step close() {
      return RUNNING.equals(status) ? new Step(tool, path, FAILED) : this;
    }
  }

  /**
   * @param input 已确认的不可变输入
   * @param taskId 仅分配一次的任务标识
   * @param status 运行状态
   * @param answer 可见正文，含中断前保存的片段
   * @param code 终态错误码
   * @param steps 已调用的只读工具，不含模型或读取结果
   * @param children 本轮只读分工及用量，既有对话默认无子任务
   * @param effects 逐次决策及执行状态，不含命令和正文
   * @param requests 已派发的模型请求数
   * @param usage 已确认的计量，缺少回执时不推测费用
   * @param settled 已确认用量的请求数
   */
  @Builder(toBuilder = true)
  record Turn(
      Input input,
      String taskId,
      String status,
      String answer,
      String code,
      List<Step> steps,
      List<DesktopChildReport> children,
      List<Effect> effects,
      int requests,
      ModelTokenUsage usage,
      int settled) {
    Turn {
      steps = steps == null ? List.of() : List.copyOf(steps);
      children = children == null ? List.of() : List.copyOf(children);
      effects = List.copyOf(effects);
    }

    boolean active() {
      return RUNNING.equals(status) || AWAITING.equals(status);
    }

    boolean uncertain() {
      return effects.stream().anyMatch(e -> RUNNING.equals(e.state()) || UNKNOWN.equals(e.state()));
    }

    // 流中断前的半句答复不能充当交付证据。仅引用落盘的工具类型和结果，不附命令或预览。
    ConversationExchange exchange() {
      return new ConversationExchange(
          taskId, input.text(), COMPLETED.equals(status) ? answer : null, status, reason());
    }

    private String reason() {
      if (effects.isEmpty()) {
        return code;
      }
      String receipts =
          effects.stream()
              .map(
                  effect ->
                      effect.tool()
                          + "="
                          + (effect.status() == null ? effect.state() : effect.status()))
              .collect(Collectors.joining(", "));
      return StringUtils.defaultString(code) + " 操作回执 " + receipts;
    }

    ConversationDigest digest() {
      String goal = input.text();
      String excerpt =
          goal.codePointCount(0, goal.length()) <= 192
              ? goal
              : goal.substring(0, goal.offsetByCodePoints(0, 191)) + "…";
      return new ConversationDigest(new TaskRef(taskId, 1), excerpt, status, reason(), List.of());
    }

    Turn finish(String result, String failure) {
      if (uncertain()) {
        result = UNKNOWN;
        failure = DesktopFailure.UNCERTAIN;
      }
      List<Effect> resolved =
          effects.stream()
              .map(
                  effect ->
                      switch (effect.state()) {
                        case RUNNING -> effect.withState(UNKNOWN);
                        case AWAITING -> effect.withState("expired");
                        default -> effect;
                      })
              .toList();
      List<Step> finished = steps.stream().map(Step::close).toList();
      return toBuilder()
          .status(result)
          .code(failure)
          .steps(finished)
          .children(children.stream().map(DesktopChildReport::close).toList())
          .effects(resolved)
          .build();
    }

    Map<String, Object> message(boolean user) {
      Map<String, Object> out = new LinkedHashMap<>();
      out.put("role", user ? "user" : "assistant");
      out.put("text", user ? input.text() : answer);
      out.put("operationId", input.operationId());
      out.put("status", status);
      if (!user) {
        if (code != null) {
          out.put("code", code);
        }
        details(out);
      }
      return out;
    }

    void details(Map<String, Object> out) {
      out.put("provider", input.provider());
      out.put("model", input.model());
      out.put("access", input.access());
      if (input.commandMode() != null) {
        out.put(COMMAND_MODE, input.commandMode());
      }
      out.put("requests", requests);
      out.put("settled", settled);
      out.put("usage", usage);
      out.put("steps", steps);
      out.put("children", children);
      out.put("effects", effects);
    }
  }

  Conversation {
    turns = List.copyOf(turns);
  }

  Turn last() {
    return turns.getLast();
  }

  Conversation admit(Input input) {
    Turn next =
        Turn.builder()
            .input(input)
            .taskId(UUID.randomUUID().toString())
            .status(RUNNING)
            .answer("")
            .effects(List.of())
            .build();
    List<Turn> all = new ArrayList<>(turns);
    all.add(next);
    return new Conversation(version, id, root, System.currentTimeMillis(), all);
  }

  Conversation update(Turn turn) {
    List<Turn> next = new ArrayList<>(turns);
    next.set(next.size() - 1, turn);
    return new Conversation(version, id, root, System.currentTimeMillis(), next);
  }

  String workspace() {
    return root == null ? null : root.path();
  }

  HistoryWindow history() {
    List<Turn> previous = turns.subList(0, turns.size() - 1);
    HistoryWindow raw = HistoryWindow.freeze(previous.stream().map(Turn::exchange).toList());
    if (raw.omitted() == 0) {
      return raw;
    }
    // 单轮消息可能超过整个原文窗口，至少保留最近几轮的目标摘要和已经发生的操作。
    List<ConversationDigest> recap =
        previous.subList(Math.max(0, raw.omitted() - 4), raw.omitted()).stream()
            .map(Turn::digest)
            .toList();
    return new HistoryWindow(raw.exchanges(), raw.omitted(), recap);
  }

  Map<String, Object> summary() {
    Map<String, Object> result = new LinkedHashMap<>();
    result.put("id", id);
    result.put(
        "title",
        StringUtils.abbreviate(StringUtils.normalizeSpace(turns.getFirst().input().text()), 70));
    result.put("updatedAt", updatedAt);
    result.put("workspace", workspace());
    return result;
  }

  Map<String, Object> view() {
    Map<String, Object> result = summary();
    if (root != null) {
      result.put(WORKSPACE_IDENTITY, root.identity());
    }
    List<Map<String, Object>> messages = new ArrayList<>();
    for (Turn turn : turns) {
      messages.add(turn.message(true));
      if (!turn.active() || !turn.answer().isEmpty()) {
        messages.add(turn.message(false));
      }
    }
    result.put("messages", messages);
    result.put(
        "status",
        switch (last().status()) {
          case RUNNING, AWAITING, INTERRUPTED, UNKNOWN -> last().status();
          default -> "idle";
        });
    if (last().active()) {
      result.put("taskId", last().taskId());
      result.put("children", last().children());
      // 首段模型正文可能尚未发出。恢复审批时仍要能独立核对受理时冻结的命令模式。
      if (last().input().commandMode() != null) {
        result.put(COMMAND_MODE, last().input().commandMode());
      }
    }
    return result;
  }
}
