package com.donts.backend.agent.local;

import com.donts.backend.agent.application.conversation.MessageAdmission;
import com.donts.backend.agent.application.model.dto.ModelTokenUsage;
import com.donts.backend.agent.application.task.dto.BackgroundCompletion;
import com.donts.backend.agent.domain.approval.ApprovalState;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.domain.task.model.ConversationExchange;
import com.donts.backend.agent.domain.task.model.TaskBlockerCode;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.agent.local.workspace.ShellAccess;
import com.donts.backend.agent.local.workspace.WorkspaceApproval.CommandReceipt;
import com.donts.backend.agent.local.workspace.WorkspaceRequest;
import com.fasterxml.jackson.annotation.JsonIgnore;
import com.fasterxml.jackson.annotation.JsonProperty;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import java.util.stream.Collectors;
import lombok.Builder;
import org.apache.commons.lang3.StringUtils;

/**
 * 本机业务投影。重新验证模型版本和目录授权后，框架才能继续未完成的工作。
 *
 * @param revision 账号业务库中的会话修订号，写入必须匹配上一版
 * @param id 本机 UUID，与服务端会话命名空间隔离
 * @param root 首次授权目录，允许无目录对话
 * @param updatedAt 本机最后写入时间，毫秒
 * @param title 原始第一条消息生成的标题
 * @param selection 用户最近一次发送时选择的账号模型，后台唤醒不改写
 * @param turns 最近一页及尚有分工的任务，按首次接纳顺序排列
 */
@Builder(toBuilder = true)
record Conversation(
    long revision,
    String id,
    Grant root,
    long updatedAt,
    String title,
    LocalModel selection,
    List<Turn> turns) {
  /** 每个账号都有独立的存储空间。空间内的主线程、分工和模型请求使用相同的执行者。 */
  static final String OWNER_ID = "local";

  /** 界面一次读取的完整轮数，模型使用独立的上下文预算。 */
  static final int PAGE_SIZE = 30;

  /** 以本页第一轮作为向前翻页的排他游标。 */
  static final String BEFORE = "beforeOperationId";

  /** 轮次受理号，后台续答和最初输入各有唯一编号。 */
  static final String OPERATION = "operationId";

  /** 本机协议中的taskId。 */
  private static final String TASK_ID = "taskId";

  /** 本机协议中的status。 */
  private static final String STATUS = "status";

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

  /** 审批期间主回合已交还执行权，重启后须重新授权才能恢复。 */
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
   * @param model 已选择的账号模型与版本，未绑定版本的记录仅供阅读
   * @param access 本轮项目访问上限
   * @param commandMode 仅允许执行命令时显式绑定
   * @param mcpFingerprint 独立的外部连接授权摘要，不含令牌、地址和工具参数
   */
  @Builder(toBuilder = true)
  record Input(
      String operationId,
      String text,
      LocalModel model,
      String access,
      String commandMode,
      String mcpFingerprint)
      implements MessageAdmission {}

  /**
   * @param id 随机审批标识
   * @param tool 工具协议名
   * @param path 操作目标
   * @param digest 参数与版本绑定摘要
   * @param callId AgentScope 挂起的原始工具调用标识
   * @param basis 编辑版本或外部目录定义摘要
   * @param approved 已记录但尚未派发的用户决定
   * @param approval 端云共用的审批状态
   * @param gitRead 为真时表示本次请求使用 Git 只读权限
   * @param runtime 本次单独请求的工具链，未请求时为空
   * @param command 命令实际退出码和错误码，非命令时为空
   */
  @Builder(toBuilder = true)
  record Effect(
      String id,
      String tool,
      String path,
      String digest,
      @JsonIgnore String callId,
      @JsonIgnore String basis,
      @JsonIgnore Boolean approved,
      @JsonIgnore ApprovalState approval,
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
          .callId(request.callId())
          .basis(request.basis())
          .gitRead(access == ShellAccess.GIT ? Boolean.TRUE : null)
          .runtime(access == null ? null : access.getRuntime())
          .approval(ApprovalState.PENDING)
          .build();
    }

    // 对话存储与审批报文只在这一处投影字段，工具内部只传递互斥的权限。
    void describeScope(Map<String, Object> details) {
      if (Boolean.TRUE.equals(gitRead)) {
        details.put("gitRead", true);
      }
      if (runtime != null) {
        details.put("runtime", runtime);
      }
    }

    @JsonProperty("state")
    String state() {
      return switch (approval) {
        case PENDING -> AWAITING;
        case EXECUTING -> RUNNING;
        case REJECTED -> "denied";
        case APPLIED, FAILED, CONFLICTED -> "resolved";
        case UNKNOWN, EXPIRED, CANCELLED -> approval.getCode();
      };
    }

    @JsonProperty("status")
    String status() {
      return switch (approval) {
        case APPLIED -> "success";
        case FAILED, CONFLICTED -> FAILED;
        default -> null;
      };
    }

    Effect interrupted() {
      // 本机记忆和成功回执共用同一事务。没有成功回执，就没有提交过该变更。
      ApprovalState next =
          approval == ApprovalState.EXECUTING && AgentToolNames.MEMORY.equals(tool)
              ? approval.settle(ApprovalState.Outcome.FAILED)
              : approval.interrupted();
      return next == approval ? this : toBuilder().approval(next).build();
    }
  }

  /**
   * @param callId 读取与后续审批回执共用的调用号，不暴露给客户端
   * @param tool 本机读工具或自动压缩步骤名称
   * @param path 受限相对路径，不保存查询或正文
   * @param status 实际工具轨迹状态
   */
  record Step(@JsonIgnore String callId, String tool, String path, String status) {
    Step finish(boolean success) {
      return new Step(callId, tool, path, success ? COMPLETED : FAILED);
    }

    Step close() {
      return RUNNING.equals(status) ? finish(false) : this;
    }
  }

  /**
   * @param ordinal 会话内严格递增的序号，唤醒占用独立序号
   * @param input 已确认的不可变输入
   * @param taskId 仅分配一次的任务标识
   * @param status 运行状态
   * @param answer 可见正文，含中断前保存的片段
   * @param code 终态错误码
   * @param steps 只读工具与自动压缩步骤，不含模型输入或读取结果
   * @param children 本轮只读分工及用量
   * @param effects 逐次决策及执行状态，不含命令和正文
   * @param deadlineMillis 首次接纳时的绝对截止时间
   * @param toolCount 主任务与后台分工累计占用的工具次数
   * @param wakeFrom 原任务在这次唤醒前的操作号，用户发送的首轮为空
   * @param requests 已派发的模型请求数
   * @param usage 已确认的计量，缺少回执时不推测费用
   * @param settled 已确认用量的请求数
   */
  @Builder(toBuilder = true)
  record Turn(
      int ordinal,
      Input input,
      String taskId,
      String status,
      String answer,
      String code,
      List<Step> steps,
      List<LocalChildReport> children,
      List<Effect> effects,
      int requests,
      ModelTokenUsage usage,
      int settled,
      long deadlineMillis,
      int toolCount,
      String wakeFrom) {
    Turn {
      steps = List.copyOf(steps);
      children = List.copyOf(children);
      effects = List.copyOf(effects);
    }

    boolean active() {
      return RUNNING.equals(status) || AWAITING.equals(status);
    }

    boolean live() {
      return active() || children.stream().anyMatch(LocalChildReport::pending);
    }

    boolean ready() {
      return COMPLETED.equals(status) && BackgroundCompletion.ready(children);
    }

    boolean waking() {
      return wakeFrom != null;
    }

    String operation() {
      return input.operationId();
    }

    String wakeOperation() {
      return BackgroundCompletion.requestId(children);
    }

    Turn recover(long now) {
      // 没有账号模型绑定的任务不得由默认模型代为恢复或执行旧审批。
      boolean expired = deadlineMillis <= now || input.model() == null;
      boolean unsafe = effects.stream().anyMatch(effect -> effect.approval().uncertain());
      if (active() && (expired || unsafe)) {
        return finish(INTERRUPTED, INTERRUPTED);
      }
      if (expired && live()) {
        return toBuilder()
            .children(children.stream().map(LocalChildReport::close).toList())
            .build();
      }
      return this;
    }

    /** 本机协议将失败、中断和待核实分别展示，主回合均受阻。 */
    TaskStatus taskStatus() {
      return switch (status) {
        case COMPLETED -> TaskStatus.COMPLETED;
        case LocalFailure.CANCELLED -> TaskStatus.CANCELLED;
        case RUNNING -> TaskStatus.RUNNING;
        case AWAITING -> TaskStatus.WAITING_CONFIRMATION;
        default -> TaskStatus.BLOCKED;
      };
    }

    // 流中断前的半句答复不能充当交付证据。仅引用落盘的工具类型和结果，不附命令或预览。
    ConversationExchange exchange() {
      String reply = COMPLETED.equals(status) ? answer : null;
      return new ConversationExchange(
          taskId, waking() ? null : input.text(), reply, status, reason());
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

    Turn finish(String result, String failure) {
      List<Effect> resolved = effects.stream().map(Effect::interrupted).toList();
      if (TaskBlockerCode.requiresVerification(
          failure,
          resolved.stream().anyMatch(e -> e.approval().uncertain()),
          LocalFailure.UNCERTAIN.equals(failure))) {
        result = UNKNOWN;
        failure = LocalFailure.UNCERTAIN;
      }
      List<Step> finished = steps.stream().map(Step::close).toList();
      return toBuilder()
          .status(result)
          .code(failure)
          .steps(finished)
          .children(
              COMPLETED.equals(result)
                  ? children
                  : children.stream().map(LocalChildReport::close).toList())
          .effects(resolved)
          .build();
    }

    Map<String, Object> message(boolean user) {
      Map<String, Object> out = new LinkedHashMap<>();
      out.put("role", user ? "user" : "assistant");
      out.put("text", user ? input.text() : answer);
      out.put(OPERATION, input.operationId());
      out.put(TASK_ID, taskId);
      out.put(STATUS, status);
      if (!user) {
        if (code != null) {
          out.put("code", code);
        }
        details(out);
      }
      return out;
    }

    void details(Map<String, Object> out) {
      if (waking()) {
        out.put("waking", true);
      }
      if (input.model() != null) {
        out.put("model", input.model());
      }
      out.put("access", input.access());
      if (input.commandMode() != null) {
        out.put(COMMAND_MODE, input.commandMode());
      }
      out.put("requests", requests);
      out.put("settled", settled);
      out.put("usage", usage);
      out.put("steps", steps);
      out.put(TASK_ID, taskId);
      out.put("children", children.stream().map(LocalChildReport::view).toList());
      out.put("effects", effects);
    }
  }

  Conversation {
    turns = List.copyOf(turns);
  }

  static Conversation empty(String id, Grant root) {
    return Conversation.builder().id(id).root(root).turns(List.of()).build();
  }

  Turn last() {
    return turns.getLast();
  }

  Conversation admit(Input input) {
    Turn next =
        Turn.builder()
            .ordinal(turns.isEmpty() ? 1 : Math.incrementExact(last().ordinal()))
            .input(input)
            .taskId(UUID.randomUUID().toString())
            .deadlineMillis(
                System.currentTimeMillis() + java.time.Duration.ofMinutes(15).toMillis())
            .status(RUNNING)
            .answer("")
            .steps(List.of())
            .children(List.of())
            .effects(List.of())
            .build();
    List<Turn> all = new ArrayList<>(turns);
    all.add(next);
    return toBuilder()
        .revision(Math.incrementExact(revision))
        .updatedAt(System.currentTimeMillis())
        .title(
            title == null
                ? StringUtils.abbreviate(StringUtils.normalizeSpace(input.text()), 70)
                : title)
        .selection(input.model())
        .turns(all)
        .build();
  }

  /** 仅当前批次可以续跑一次。转交调用余额而非创建新的任务预算。 */
  Conversation wake(Turn origin) {
    if (last().active() || !origin.ready() || !origin.equals(turn(origin.taskId()))) {
      throw new LocalFailure(LocalFailure.BUSY);
    }
    Turn previous =
        origin.toBuilder()
            .children(origin.children().stream().map(LocalChildReport::close).toList())
            .build();
    List<Turn> all = new ArrayList<>(update(previous).turns());
    Input resumed = origin.input().toBuilder().operationId(origin.wakeOperation()).build();
    Turn continuation =
        origin.toBuilder()
            .ordinal(Math.incrementExact(last().ordinal()))
            .input(resumed)
            .wakeFrom(origin.operation())
            .answer("")
            .code(null)
            .status(RUNNING)
            .effects(List.of())
            .steps(List.of())
            .children(List.of())
            .build();
    all.add(continuation);
    return revised(all);
  }

  Optional<Turn> findOperation(String operationId) {
    return turns.reversed().stream()
        .filter(item -> item.operation().equals(operationId))
        .findFirst();
  }

  Turn operation(String operationId) {
    return findOperation(operationId).orElseThrow(() -> new LocalFailure("not_found"));
  }

  Turn turn(String taskId) {
    return turns.reversed().stream()
        .filter(item -> item.taskId().equals(taskId))
        .findFirst()
        .orElseThrow(() -> new LocalFailure("not_found"));
  }

  Conversation update(Turn turn) {
    List<Turn> next = new ArrayList<>(turns);
    Turn current = turn(turn.taskId());
    if (!current.operation().equals(turn.operation())) {
      throw new LocalFailure(LocalFailure.EXPIRED);
    }
    next.set(next.indexOf(current), turn);
    return revised(next);
  }

  private Conversation revised(List<Turn> next) {
    return toBuilder()
        .revision(Math.incrementExact(revision))
        .updatedAt(System.currentTimeMillis())
        .turns(next)
        .build();
  }

  String workspace() {
    return root == null ? null : root.path();
  }

  /** 只在新增一轮后收缩。保留活跃任务的全部分工轮次，用于预留预算和消费完成通知。 */
  Conversation workingSet() {
    if (turns.size() <= PAGE_SIZE) {
      return this;
    }
    java.util.Set<String> live =
        turns.stream().filter(Turn::live).map(Turn::taskId).collect(Collectors.toSet());
    int cutoff = last().ordinal() - PAGE_SIZE;
    List<Turn> recent =
        turns.stream().filter(t -> t.ordinal() > cutoff || live.contains(t.taskId())).toList();
    return toBuilder().turns(recent).build();
  }

  static Map<String, Object> summary(
      String id, String title, long updatedAt, String workspace, LocalModel selection) {
    Map<String, Object> result = new LinkedHashMap<>();
    result.put("id", id);
    result.put("title", title);
    result.put("updatedAt", updatedAt);
    result.put("workspace", workspace);
    if (selection != null) {
      result.put("model", selection);
    }
    return result;
  }

  /** 列表只用于定位。操作号、审批标识与预览均不经此处传递。 */
  static Map<String, String> attention(String taskId, boolean needsDecision) {
    return Map.of("kind", needsDecision ? "approval" : "task", TASK_ID, taskId);
  }

  static Map<String, Object> page(List<Turn> page) {
    Map<String, Object> result = new LinkedHashMap<>();
    List<Map<String, Object>> messages = new ArrayList<>();
    for (Turn turn : page) {
      if (!turn.waking()) {
        messages.add(turn.message(true));
      }
      if (turn.waking() || !turn.active() || !turn.answer().isEmpty()) {
        messages.add(turn.message(false));
      }
    }
    result.put("messages", messages);
    result.put(
        BEFORE,
        !page.isEmpty() && page.getFirst().ordinal() > 1 ? page.getFirst().operation() : null);
    return result;
  }

  private static Map<String, Object> activeChild(Turn turn, LocalChildReport report) {
    Map<String, Object> data = report.view();
    data.put(OPERATION, turn.operation());
    return data;
  }

  Map<String, Object> view() {
    Map<String, Object> result = summary(id, title(), updatedAt, workspace(), selection);
    if (root != null) {
      result.put(WORKSPACE_IDENTITY, root.identity());
    }
    result.putAll(page(turns.subList(Math.max(0, turns.size() - PAGE_SIZE), turns.size())));
    result.put(
        STATUS,
        switch (last().status()) {
          case RUNNING, INTERRUPTED, UNKNOWN -> last().status();
          // 决定已落盘，恢复信号可能还未发出。此时不应再次提示用户决定。
          case AWAITING ->
              last().effects().stream()
                      .anyMatch(e -> e.approval() == ApprovalState.PENDING && e.approved() == null)
                  ? AWAITING
                  : RUNNING;
          default -> "idle";
        });
    result.put(
        "children",
        turns.stream()
            .flatMap(
                turn ->
                    turn.children().stream()
                        .filter(LocalChildReport::pending)
                        .map(child -> activeChild(turn, child)))
            .toList());
    if (last().active()) {
      result.put(TASK_ID, last().taskId());
      result.put(OPERATION, last().operation());
      result.put("waking", last().waking());
      // 首段模型正文可能尚未发出。恢复审批时仍要能独立核对受理时冻结的命令模式。
      if (last().input().commandMode() != null) {
        result.put(COMMAND_MODE, last().input().commandMode());
      }
    }
    return result;
  }
}
