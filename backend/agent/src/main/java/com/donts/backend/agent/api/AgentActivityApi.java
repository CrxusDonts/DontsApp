package com.donts.backend.agent.api;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;

/**
 * Agent 模块面向工作区活动聚合的只读会话活跃度、模型用量与按日明细契约。
 */
public interface AgentActivityApi {
  /**
   * 统计指定时间窗口与时区内本人活跃对话总数、按自然日活跃对话数及模型请求用量。
   *
   * @param ownerId 可信账号标识
   * @param start 起始时刻（含，可为 {@code null} 表示不限起始）
   * @param end 截止时刻（不含）
   * @param timeZone IANA 时区名
   * @return 区间对话活跃度、按日计数与模型用量汇总
   */
  Summary activitySummary(String ownerId, Instant start, Instant end, String timeZone);

  /**
   * 查询指定时间窗口内最近活跃的去重对话窗口切片与窗口总对话数。
   *
   * @param ownerId 可信账号标识
   * @param start 起始时刻（含）
   * @param end 截止时刻（不含）
   * @param limit 返回条目上限
   * @return 包含总对话数与排序后切片的结果
   */
  ActivityPage activeConversationsWindow(String ownerId, Instant start, Instant end, int limit);

  /**
   * 单日活跃对话计数。
   *
   * @param date 目标时区自然日
   * @param activeConversations 当日去重活跃对话数
   */
  record DailyCount(LocalDate date, long activeConversations) {}

  /**
   * 账号模型请求的区间用量统计；全部未知时 {@code knownTokens} 为空。
   *
   * @param modelRequests 云端任务已预留及服务端已受理的本机模型请求总次数
   * @param knownTokens 已结算请求的已知输入输出 Token 总量（无已知记录或无请求时见调用方约定）
   * @param unknownRequests 未结算或 Token 未知的请求次数
   * @param topModel 调用次数最多的模型名（并列按字典序取首位，可为空）
   * @param firstRequestAt 区间内最早请求时间，包含没有云端对话的本机请求，无请求时为空
   */
  record ModelUsage(
      long modelRequests,
      Long knownTokens,
      long unknownRequests,
      String topModel,
      Instant firstRequestAt) {}

  /**
   * Agent 模块区间活跃对话与模型用量汇总。
   *
   * @param totalActiveConversations 整个区间内去重活跃对话总数
   * @param days 按自然日升序排列的每日计数
   * @param models 区间模型用量统计
   */
  record Summary(long totalActiveConversations, List<DailyCount> days, ModelUsage models) {}

  /**
   * 单条活跃对话摘要。
   *
   * @param id 对话标识
   * @param title 对话标题
   * @param recent 窗口内最近一次活跃时刻
   */
  record ActivityItem(String id, String title, Instant recent) {}

  /**
   * 活跃对话窗口切片与总数。
   *
   * @param total 窗口内去重活跃对话总数
   * @param items 按最近活跃时刻倒序、对话标识升序排列的前缀切片
   */
  record ActivityPage(long total, List<ActivityItem> items) {}
}
