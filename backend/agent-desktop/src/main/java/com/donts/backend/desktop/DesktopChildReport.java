package com.donts.backend.desktop;

import com.donts.backend.agent.application.model.dto.ModelTokenUsage;
import com.donts.backend.agent.domain.task.model.DelegatedErrorCode;
import java.util.List;
import java.util.Objects;
import lombok.Builder;

/**
 * 可写入本机父会话的只读子任务进度。计量属于父账本的子集，不再叠加。
 *
 * @param childId 稳定的子任务标识
 * @param ordinal 在本轮内从 1 递增的序号
 * @param title 分工目标的短标题，不包含背景与工具结果
 * @param status running、succeeded、failed 或 cancelled
 * @param requests 实际模型请求数，包含重试
 * @param settled 已收到可信用量的请求数
 * @param usage 已确认的累计用量，未知时为空
 * @param steps 脱敏的本机只读操作
 * @param errorCode 共享的失败或取消原因，成功及旧记录可为空
 */
@Builder(toBuilder = true)
record DesktopChildReport(
    String childId,
    int ordinal,
    String title,
    String status,
    int requests,
    int settled,
    ModelTokenUsage usage,
    List<Conversation.Step> steps,
    String errorCode) {
  DesktopChildReport {
    steps = List.copyOf(steps);
  }

  /** 单停信号与用量回执可能交错。终态只允许补记已预留的请求及其真实用量。 */
  boolean advances(DesktopChildReport previous) {
    if (previous == null) {
      return true;
    }
    if (requests < previous.requests
        || settled < previous.settled
        || steps.size() < previous.steps.size()) {
      return false;
    }
    if (!Conversation.RUNNING.equals(previous.status)) {
      return status.equals(previous.status)
          && Objects.equals(errorCode, previous.errorCode)
          && steps.equals(previous.steps)
          && (requests > previous.requests || settled > previous.settled);
    }
    for (int i = 0; i < previous.steps.size(); i++) {
      Conversation.Step old = previous.steps.get(i);
      if (!Conversation.RUNNING.equals(old.status()) && !old.equals(steps.get(i))) {
        return false;
      }
    }
    return !equals(previous);
  }

  DesktopChildReport close() {
    if (!Conversation.RUNNING.equals(status)) {
      return this;
    }
    return toBuilder()
        .status("cancelled")
        .errorCode(DelegatedErrorCode.PARENT_CANCELLED.getCode())
        .steps(steps.stream().map(Conversation.Step::close).toList())
        .build();
  }
}
