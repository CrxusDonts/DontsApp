package com.donts.backend.agent.infrastructure.engine.interactive;

import com.donts.backend.agent.application.execution.tool.ToolInputSchema;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.domain.task.model.AnswerRequirement;
import com.donts.backend.agent.infrastructure.engine.NativeToolFailure;
import com.google.common.base.Utf8;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.core.message.TextBlock;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolResultState;
import io.agentscope.core.tool.ToolBase;
import io.agentscope.core.tool.ToolCallParam;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.apache.commons.lang3.StringUtils;
import reactor.core.publisher.Mono;

/** 每个执行租约一份，确认过的内容随工具回执进入任务检查点，不写入工作区。 */
public final class InteractiveAnswerTool extends ToolBase {
  /** 原生工具名。 */
  private static final String NAME = AgentToolNames.SHOW_INTERACTIVE;

  /** 检查点中已校验的内容。 */
  private static final String RECEIPT = "dontsapp.interactiveAnswer";

  /** 检查点中所属的任务与目标修订。 */
  private static final String SCOPE = "dontsapp.answerScope";

  /** 同目标恢复时沿用已消耗的尝试次数。 */
  private static final String ATTEMPTS = "dontsapp.interactiveAttempts";

  /** 模型模式与解码器。 */
  private static final ToolInputSchema<InteractiveAnswer> INPUT = InteractiveAnswer.schema();

  /** 当前任务与目标修订。 */
  private final String scope;

  /** 交付时只读取最后确认的内容。 */
  private volatile String accepted;

  /** 包含首次和修正请求的提交次数。 */
  private int attempts;

  public InteractiveAnswerTool(String scope) {
    super(definition());
    this.scope = scope;
  }

  private static ToolBase.Builder definition() {
    return ToolBase.builder()
        .name(NAME)
        .description(
            "在当前回答中展示可点选的场景比较，无需文件或 HTML。选一组同样的行和 2 至 6 个条件。"
                + "流程用 steps 和每个选项的 paths，每行每步一个状态；数值用 unit 和每个选项的 bars。两者互斥。"
                + "第一项默认展示最能解释差异的场景。每个选项给出具体结论 summary 和原因 reason。"
                + "只展示有依据的变化，假设写进 prompt。每轮只交付一份，成功后只需简短文字结论。")
        .inputSchema(INPUT.jsonSchema())
        .readOnly(true)
        .concurrencySafe(false);
  }

  @Override
  public Mono<ToolResultBlock> callAsync(ToolCallParam call) {
    return Mono.fromSupplier(() -> submit(call.getToolUseBlock().getId(), call.getInput()));
  }

  synchronized ToolResultBlock submit(String id, Map<String, Object> input) {
    if (accepted != null) {
      return NativeToolFailure.ERROR.result(id, NAME, "already_shown", "本轮已有演示，请直接给出文字结论。");
    }
    if (attempts >= 2) {
      return failure(id, null);
    }
    attempts++;
    try {
      InteractiveAnswer result = INPUT.decode(input);
      TextBlock ack =
          TextBlock.builder().text("已准备好交互演示，系统会在文字回答下方展示。请直接给出结论与关键假设，不要重复输出数据、源码或占位符。").build();
      accepted = result.json();
      return ToolResultBlock.of(ack, Map.of(SCOPE, scope, RECEIPT, accepted))
          .withIdAndName(id, NAME)
          .withState(ToolResultState.SUCCESS);
    } catch (IllegalArgumentException failure) {
      return failure(id, failure.getMessage());
    }
  }

  private ToolResultBlock failure(String id, String diagnostic) {
    ToolResultBlock result =
        attempts == 1
            ? NativeToolFailure.NEEDS_CORRECTION.result(
                id, NAME, "invalid_interactive", diagnostic + "。请修正后重试一次。")
            : NativeToolFailure.ERROR.result(
                id, NAME, "invalid_interactive", "演示仍未通过检查，保留文字结论，用简短对照表说明差异。");
    Map<String, Object> metadata = new HashMap<>(result.getMetadata());
    metadata.put(SCOPE, scope);
    metadata.put(ATTEMPTS, attempts);
    return new ToolResultBlock(id, NAME, result.getOutput(), metadata, result.getState());
  }

  /** 仅从同任务、同目标修订的工具回执恢复。普通文本与过去对话中的演示均不参与恢复。 */
  public synchronized void restore(List<Msg> context) {
    if (accepted != null) {
      return;
    }
    for (Msg message : context.reversed()) {
      if (message.getRole() != MsgRole.TOOL) {
        continue;
      }
      for (ToolResultBlock receipt : message.getContentBlocks(ToolResultBlock.class)) {
        Map<String, Object> metadata = receipt.getMetadata();
        if (!NAME.equals(receipt.getName()) || !scope.equals(metadata.get(SCOPE))) {
          continue;
        }
        if (receipt.getState() == ToolResultState.SUCCESS
            && metadata.get(RECEIPT) instanceof String json) {
          accepted = json;
          return;
        }
        if (receipt.getState() == ToolResultState.ERROR
            && metadata.get(ATTEMPTS) instanceof Number count) {
          attempts = Math.max(attempts, count.intValue());
        }
      }
    }
  }

  /** 只在模型与交付检查结束后挂载，不把半成品、重试或被丢弃的答复送给客户端。 */
  public String attach(String answer) {
    String json = accepted;
    if (json == null || StringUtils.isBlank(answer)) {
      return answer;
    }
    String combined = answer + "\n\n```dontsapp-interactive\n" + json + "\n```";
    return Utf8.encodedLength(combined) <= AnswerRequirement.MAX_ANSWER_BYTES ? combined : answer;
  }
}
