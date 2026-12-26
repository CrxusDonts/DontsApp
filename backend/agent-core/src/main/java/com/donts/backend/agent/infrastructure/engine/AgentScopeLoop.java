package com.donts.backend.agent.infrastructure.engine;

import com.donts.backend.agent.application.execution.dto.DeliveryProgress;
import com.donts.backend.agent.application.execution.dto.EngineRunResult;
import com.donts.backend.agent.application.execution.dto.IncompleteModelOutputException;
import com.donts.backend.agent.application.execution.port.ExecutionRecorder;
import com.donts.backend.agent.application.execution.port.RunControl;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.AnswerControl;
import com.donts.backend.agent.application.task.port.StreamSink;
import com.donts.backend.agent.application.task.port.TaskBudgetStore;
import com.donts.backend.agent.domain.task.model.DeliveryVerdict;
import com.donts.backend.agent.domain.task.model.TaskBlockerCode;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.agent.infrastructure.engine.trace.ExecutionMessages;
import io.agentscope.core.agent.RuntimeContext;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import io.agentscope.harness.agent.HarnessAgent;
import java.util.List;
import java.util.function.Function;
import lombok.RequiredArgsConstructor;
import org.apache.commons.lang3.StringUtils;

/** 两端共用的一次运行。模型、回执、流控制和交付补做的顺序由此处唯一决定。 */
@RequiredArgsConstructor
public final class AgentScopeLoop {
  /** 当前租约与宿主流。 */
  private final LeaseExecutionContext run;

  /** 运行所需持久化和调度能力。 */
  private final EnginePersistencePorts ports;

  /** 每次运行独立创建的宿主适配器。 */
  private final RunBindings bindings;

  public EngineRunResult execute(
      SelectedTaskModel selected,
      List<Msg> messages,
      RuntimeContext context,
      Function<String, DeliveryProgress> deliveryCheck) {
    RunInput runInput = run.input();
    messages = BackgroundInput.resume(run, messages);
    RunLease lease = runInput.lease();
    StreamSink stream = run.stream();
    RunControl control = run.control();
    AnswerControl streams = ports.streams();
    TaskBudgetStore budgets = ports.budgets();
    ExecutionRecorder history = ports.history();
    LeaseStream execution = new LeaseStream(run, ports, bindings);
    try (HarnessAgent harness = execution.harness(selected)) {
      int externalPhases = 0;
      boolean deliveryRetried = false;
      boolean maxTokensRetried = false;
      String preservedPrefix = "";
      while (true) {
        ExecutionMessages.Pending candidateTrace = new ExecutionMessages.Pending();
        context.put(ExecutionMessages.Pending.class, candidateTrace);
        StreamResult phase = execution.runPhase(harness, messages, context);
        if (phase.failure() != null) {
          IncompleteModelOutputException incomplete =
              IncompleteModelOutputException.findIn(phase.failure());
          EngineRunResult stopped =
              stoppedAfterFailure(incomplete != null, deliveryCheck, phase.stopped());
          if (stopped != null) {
            return stopped;
          }
          MaxTokensRecovery.RecoveryPlan recovery =
              MaxTokensRecovery.recoverOrRecord(
                  incomplete,
                  runInput,
                  phase.partialText(),
                  maxTokensRetried,
                  stream,
                  streams,
                  budgets,
                  history,
                  control);
          if (recovery != null) {
            maxTokensRetried = true;
            externalPhases = 0;
            preservedPrefix =
                recovery.discardPartial()
                    ? ""
                    : MaxTokensRecovery.joinContinuation(preservedPrefix, phase.partialText());
            messages = buildReminderMessages(recovery.recoveryInstruction());
            continue;
          }
          throw phase.failure();
        }

        // 结果未知或需用户决策时，即使同一流还报告了可自动处理的外部请求，也必须先停下。
        if (phase.stopped() != null) {
          return phase.stopped();
        }
        externalPhases = advanceExternalPhases(externalPhases, phase);
        if (phase.external()) {
          continue;
        }

        String fullAnswer = MaxTokensRecovery.joinContinuation(preservedPrefix, phase.answer());
        DeliveryProgress progress = assessDelivery(deliveryCheck, fullAnswer);
        candidateTrace.settle(shouldSettleCandidate(phase.answer(), progress));
        if (progress != null) {
          if (progress.discardCandidate()) {
            stream.boundary();
            streams.discardAnswer(lease);
            preservedPrefix = "";
          }
          EngineRunResult committed = stoppedForDeliveryOutcome(progress);
          if (committed != null) {
            return committed;
          }
          if (progress.verdict() == DeliveryVerdict.NEEDS_WORK && !deliveryRetried) {
            deliveryRetried = true;
            externalPhases = 0;
            if (!progress.discardCandidate()) {
              streams.retryAnswer(lease);
            }
            messages = buildReminderMessages(progress.retryInstruction());
            continue;
          }
        }
        String acceptedAnswer =
            shouldSettleCandidate(fullAnswer, progress)
                ? execution.finalAnswer(fullAnswer, stream)
                : fullAnswer;
        return new EngineRunResult.Completed(acceptedAnswer, List.of());
      }
    }
  }

  private static DeliveryProgress assessDelivery(
      Function<String, DeliveryProgress> deliveryCheck, String answer) {
    return answer != null && deliveryCheck != null ? deliveryCheck.apply(answer) : null;
  }

  private static boolean shouldSettleCandidate(String answer, DeliveryProgress progress) {
    return answer != null && (progress == null || !progress.discardCandidate());
  }

  private static List<Msg> buildReminderMessages(String instruction) {
    if (StringUtils.isBlank(instruction)) {
      return List.of();
    }
    Msg reminder = Msg.builder().role(MsgRole.USER).textContent(instruction.strip()).build();
    return List.of(reminder);
  }

  private static int advanceExternalPhases(int current, StreamResult phase) {
    int baseline = phase.modelCalled() ? 0 : current;
    if (!phase.external()) {
      return baseline;
    }
    int next = baseline + 1;
    if (next >= 3) {
      throw new IllegalStateException("Native external resolution did not settle");
    }
    return next;
  }

  private static EngineRunResult stoppedAfterFailure(
      boolean modelInterrupted,
      Function<String, DeliveryProgress> deliveryCheck,
      EngineRunResult toolOutcome) {
    if (toolOutcome instanceof EngineRunResult.OutcomeUnknown
        || !modelInterrupted
        || deliveryCheck == null) {
      return toolOutcome;
    }
    EngineRunResult committed = stoppedForDeliveryOutcome(deliveryCheck.apply(null));
    return toolOutcome != null && !(committed instanceof EngineRunResult.Failed)
        ? toolOutcome
        : committed;
  }

  private static EngineRunResult stoppedForDeliveryOutcome(DeliveryProgress assessment) {
    if (assessment == null) {
      return null;
    }
    String unknown = TaskBlockerCode.EXTERNAL_OUTCOME_UNKNOWN.getCode();
    if (unknown.equals(assessment.blockerCode())) {
      return new EngineRunResult.Failed(unknown, null, null);
    }
    if (assessment.verdict() == DeliveryVerdict.AWAITING_DECISION) {
      return new EngineRunResult.PausedForDecision(null, null, "存在待用户确认的正式提案。");
    }
    return null;
  }

  /**
   * 一次 SDK 订阅结束时的快照。异常流也可能已写入产品提案或记录外部操作结果未知。
   *
   * @param answer 本阶段完整候选答复
   * @param partialText 本阶段最近一次模型调用已流式输出的助手正文片段，用于 MAX_TOKENS 恢复分析
   * @param stopped 已观察到的产品挂起或未知结果
   * @param external 本阶段有可由权威回执接续的工具调用
   * @param modelCalled 本阶段是否发起过模型调用，用于跨轮重置连续外部调用上限
   * @param failure SDK 订阅异常，正常结束时为空
   */
  record StreamResult(
      String answer,
      String partialText,
      EngineRunResult stopped,
      boolean external,
      boolean modelCalled,
      RuntimeException failure) {
    StreamResult(
        String answer,
        EngineRunResult stopped,
        boolean external,
        boolean modelCalled,
        RuntimeException failure) {
      this(answer, "", stopped, external, modelCalled, failure);
    }
  }
}
