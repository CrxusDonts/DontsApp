package com.donts.backend.agent.application.task.dto;

import java.util.List;
import java.util.Set;

/**
 * 批量派生登记的回执。
 *
 * @param tasks 按调用参数原顺序排列的子任务
 * @param started 是否在本次调用新建了待运行的条目
 * @param pendingReports 已成功但还要通过整批唤醒交付的分工，当前工具回执不提前提供其摘要
 */
public record DelegatedTaskBatch(
    List<DelegatedTaskView> tasks, boolean started, Set<String> pendingReports) {
  public DelegatedTaskBatch {
    tasks = List.copyOf(tasks);
    pendingReports = Set.copyOf(pendingReports);
  }
}
