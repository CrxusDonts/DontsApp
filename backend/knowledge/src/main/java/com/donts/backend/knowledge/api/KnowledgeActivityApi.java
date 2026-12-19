package com.donts.backend.knowledge.api;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;

/**
 * 知识库模块面向工作区活动聚合的只读统计与按日明细契约。
 */
public interface KnowledgeActivityApi {
  /**
   * 统计指定时间窗口与时区内本人编辑（保存新版本）的去重文档总数及按自然日计数。
   *
   * @param ownerId 可信账号标识
   * @param start 起始时刻（含，可为 {@code null} 表示不限起始）
   * @param end 截止时刻（不含）
   * @param timeZone IANA 时区名
   * @return 区间编辑文档汇总与按日计数
   */
  Summary editedPagesSummary(String ownerId, Instant start, Instant end, String timeZone);

  /**
   * 查询指定时间窗口内最近编辑的去重文档窗口切片与窗口总文档数。
   *
   * @param ownerId 可信账号标识
   * @param start 起始时刻（含）
   * @param end 截止时刻（不含）
   * @param limit 返回条目上限
   * @return 包含总文档数与排序后切片的结果
   */
  ActivityPage editedPagesWindow(String ownerId, Instant start, Instant end, int limit);

  /**
   * 知识库单日编辑文档计数。
   *
   * @param date 目标时区自然日
   * @param editedPages 当日编辑的去重文档数
   */
  record DailyCount(LocalDate date, long editedPages) {}

  /**
   * 知识库区间编辑文档汇总。
   *
   * @param totalEditedPages 整个区间内去重编辑文档总数
   * @param days 按自然日升序排列的每日计数
   */
  record Summary(long totalEditedPages, List<DailyCount> days) {}

  /**
   * 单条知识库文档活动摘要。
   *
   * @param id 文档标识
   * @param title 展示标题（未命名文档已补全首句兜底）
   * @param recent 窗口内最近一次保存时刻
   */
  record ActivityItem(String id, String title, Instant recent) {}

  /**
   * 知识库文档活动窗口切片与总数。
   *
   * @param total 窗口内去重文档总数
   * @param items 按最近保存时刻倒序、文档标识升序排列的前缀切片
   */
  record ActivityPage(long total, List<ActivityItem> items) {}
}
