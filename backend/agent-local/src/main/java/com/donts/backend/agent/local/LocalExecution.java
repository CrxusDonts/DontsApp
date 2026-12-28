package com.donts.backend.agent.local;

import com.donts.backend.agent.application.capability.TaskToolCatalog;
import com.donts.backend.agent.application.execution.dto.ExecutionItem;
import com.donts.backend.agent.application.execution.dto.ExecutionItemDetail;
import com.donts.backend.agent.application.execution.dto.ExecutionItemKind;
import com.donts.backend.agent.application.execution.port.ExecutionRecorder;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.approval.ApprovalState;
import com.donts.backend.agent.local.Conversation.Step;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** 只投影本机可展示的工具名、路径、状态与耗时，工具参数与读取结果不进入执行记录。 */
final class LocalExecution implements ExecutionRecorder {
  /** 主回合控制面，与输出和审批共用同一把锁。 */
  private final LocalRun run;

  /** 按初次调用顺序保存，每次进度和审批回执更新原步骤。 */
  private final Map<String, Step> steps = new LinkedHashMap<>();

  /** 记录每条步骤的稳定顺序号，便于界面实时就地更新状态和耗时。 */
  private final Map<String, Integer> ordinals = new LinkedHashMap<>();

  /** 最近一次向界面报告的活动标识。 */
  private String activity;

  LocalExecution(LocalRun run, List<Step> restored) {
    this.run = run;
    for (int i = 0; i < restored.size(); i++) {
      Step step = restored.get(i);
      steps.put(step.callId(), step);
      ordinals.put(step.callId(), i);
    }
  }

  List<Step> steps() {
    return List.copyOf(steps.values());
  }

  String activity() {
    return activity;
  }

  @Override
  public void progress(RunLease current, String action) {
    synchronized (run) {
      run.assertActive(current);
      if (action != null && !action.isBlank()) {
        activity = action;
        run.emit("activity", Map.of("action", action));
      }
    }
  }

  @Override
  public void toolExecution(RunLease current, ExecutionItemDetail detail) {
    synchronized (run) {
      ExecutionItem item = detail.item();
      if (!run.keepRunning()) {
        return;
      }
      // 压缩属于运行时进度，不计工具次数，不把摘要正文或模型输入复制到本机时间线。
      boolean compaction = ExecutionItemKind.COMPACTION.getCode().equals(item.kind());
      if (!compaction) {
        if (!ExecutionItemKind.TOOL.getCode().equals(item.kind())) {
          return;
        }
        progress(current, item.name());
        // 外部目录发现也以 tool_search 开始。已有审批账本时只能用受控回执结算原步骤。
        if (!TaskToolCatalog.LOCAL_READS.contains(item.name())
            || run.turn().effects().stream().anyMatch(e -> e.callId().equals(item.callId()))) {
          return;
        }
      } else if (Conversation.RUNNING.equals(item.status())) {
        progress(current, item.name());
      }
      String state =
          switch (item.status()) {
            case Conversation.COMPLETED, Conversation.RUNNING -> item.status();
            default -> Conversation.FAILED;
          };
      Long durationMs =
          Conversation.RUNNING.equals(state) ? null : Math.max(0L, item.durationMillis());
      Step step =
          new Step(
              item.callId(),
              item.name(),
              compaction ? null : item.workspacePath(),
              state,
              durationMs);
      int index = ordinals.computeIfAbsent(item.callId(), ignored -> ordinals.size());
      steps.put(item.callId(), step);
      emitStep(index, step);
    }
  }

  void settleRead(String callId, ApprovalState state) {
    if (!state.uncertain() && state != ApprovalState.PENDING) {
      Step updated =
          steps.computeIfPresent(callId, (id, step) -> step.finish(state == ApprovalState.APPLIED));
      Integer index = ordinals.get(callId);
      if (updated != null && index != null) {
        emitStep(index, updated);
      }
    }
  }

  private void emitStep(int index, Step step) {
    Map<String, Object> fields = new LinkedHashMap<>();
    fields.put("index", index);
    fields.put("tool", step.tool());
    if (step.path() != null) {
      fields.put("path", step.path());
    }
    fields.put("status", step.status());
    if (step.durationMs() != null) {
      fields.put("durationMs", step.durationMs());
    }
    run.emit("step", fields);
  }
}
