package com.donts.backend.agent.application.execution.port;

import com.donts.backend.agent.application.execution.dto.ExecutionItemDetail;
import com.donts.backend.agent.application.execution.dto.ExecutionItemPage;
import com.donts.backend.agent.application.sandbox.dto.SandboxEventView;
import com.donts.backend.agent.application.task.dto.RunLease;

/**
 * 工具执行轨迹、沙箱事件、阶段进展与任务计划的单一职责持久化端口。
 */
public interface ExecutionHistoryStore extends ExecutionRecorder {
  /**
   * 按游标倒序分页读取指定任务的脱敏执行记录摘要列表。
   *
   * @param ownerId 可信账号标识
   * @param taskId 任务标识
   * @param cursor 上一页末尾项标识，首页为 null
   * @return 执行记录分页结果
   */
  ExecutionItemPage executionItems(String ownerId, String taskId, String cursor);

  /**
   * 读取单条执行记录的脱敏完整输入输出详情。
   *
   * @param ownerId 可信账号标识
   * @param taskId 任务标识
   * @param itemId 执行记录标识
   * @return 执行记录详情
   */
  ExecutionItemDetail executionItem(String ownerId, String taskId, String itemId);

  /**
   * 在租约围栏内追加受控沙箱事件。
   *
   * @param lease 当前运行租约
   * @param event 沙箱安全元数据事件
   */
  void sandboxEvent(RunLease lease, SandboxEventView event);

  /**
   * 在租约围栏内记录复杂任务的简短执行计划。
   *
   * @param lease 当前运行租约
   * @param text 计划正文（UTF-8 不超过 32768 字节）
   */
  void plan(RunLease lease, String text);
}
