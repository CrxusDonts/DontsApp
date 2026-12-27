package com.donts.backend.desktop;

import com.donts.backend.agent.application.model.dto.ModelTokenUsage;
import com.donts.backend.agent.application.task.dto.BackgroundCompletion;
import com.donts.backend.agent.domain.task.delegation.DelegatedAssignment;
import com.donts.backend.agent.domain.task.model.DelegatedErrorCode;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import lombok.Builder;

/** 后台任务的业务投影。委派上下文和模型结果只由 Durable 保管，界面只收到 view 中的回执字段。
 * @param taskId 原主任务
 * @param childId 稳定分工标识
 * @param ordinal 原始序号
 * @param title 脱敏标题
 * @param status 当前分工状态
 * @param requests 子任务模型请求数
 * @param settled 已获可信回执数
 * @param usage 已确认用量，包含在父账本中
 * @param steps 仅保存工具名和可见相对路径
 * @param errorCode 停止或失败分类
 * @param callId 原始调用号
 * @param fingerprint 规范化单项分工指纹
 * @param jobId 框架签发的任务标识
 * @param wakeId 待汇报的唤醒号，交付后清空
 * @param iteration 已开始的模型轮次
 */
@Builder(toBuilder = true)
record DesktopChildReport(
    String taskId,
    String childId,
    int ordinal,
    String title,
    String status,
    int requests,
    int settled,
    ModelTokenUsage usage,
    List<Conversation.Step> steps,
    String errorCode,
    String callId,
    String fingerprint,
    String jobId,
    String wakeId,
    int iteration)
    implements BackgroundCompletion.Item, DelegatedAssignment.Existing {
  DesktopChildReport {
    steps = List.copyOf(steps);
  }

  boolean running() {
    return Conversation.RUNNING.equals(status);
  }

  boolean pending() {
    return running() || wakeId != null;
  }

  @Override
  public boolean hasEvidence() {
    return wakeId != null;
  }

  Map<String, Object> view() {
    Map<String, Object> out = new LinkedHashMap<>();
    out.put("taskId", taskId);
    out.put("childId", childId);
    out.put("ordinal", ordinal);
    out.put("title", title);
    out.put("status", status);
    out.put("requests", requests);
    out.put("settled", settled);
    out.put("usage", usage);
    out.put("steps", steps);
    out.put("errorCode", errorCode);
    out.put("iteration", iteration);
    out.put("reporting", wakeId != null);
    return out;
  }

  DesktopChildReport close() {
    if (!running()) {
      return wakeId == null ? this : toBuilder().wakeId(null).build();
    }
    return toBuilder()
        .status("cancelled")
        .errorCode(DelegatedErrorCode.PARENT_CANCELLED.getCode())
        .steps(steps.stream().map(Conversation.Step::close).toList())
        .build();
  }
}
