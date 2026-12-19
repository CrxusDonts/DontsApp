package com.donts.backend.capture.api;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;

/**
 * 收集箱模块面向工作区活动聚合的只读统计与按日明细契约。
 */
public interface CaptureActivityApi {
  /**
   * 统计指定时间窗口与时区内本人新增的去重收集总数及按自然日计数。
   *
   * @param ownerId 可信账号标识
   * @param start 起始时刻（含，可为 {@code null} 表示不限起始）
   * @param end 截止时刻（不含）
   * @param timeZone IANA 时区名
   * @return 区间收集汇总与按日计数
   */
  Summary newCapturesSummary(String ownerId, Instant start, Instant end, String timeZone);

  /**
   * 查询指定时间窗口内最近新建的去重收集切片与窗口总收集数。
   *
   * @param ownerId 可信账号标识
   * @param start 起始时刻（含）
   * @param end 截止时刻（不含）
   * @param limit 返回条目上限
   * @return 包含总收集数与排序后切片的结果
   */
  ActivityPage newCapturesWindow(String ownerId, Instant start, Instant end, int limit);

  /**
   * 收集箱单日新增收集计数。
   *
   * @param date 目标时区自然日
   * @param newCaptures 当日新增的收集数
   */
  record DailyCount(LocalDate date, long newCaptures) {}

  /**
   * 收集箱区间新增收集汇总。
   *
   * @param totalNewCaptures 整个区间内新增收集总数
   * @param days 按自然日升序排列的每日计数
   */
  record Summary(long totalNewCaptures, List<DailyCount> days) {}

  /**
   * 单条收集活动摘要。
   *
   * @param id 收集标识
   * @param title 原始标题（空白标题由调用方按需补齐）
   * @param recent 创建时刻
   */
  record ActivityItem(String id, String title, Instant recent) {}

  /**
   * 收集活动窗口切片与总数。
   *
   * @param total 窗口内去重收集总数
   * @param items 按创建时间倒序、收集标识升序排列的前缀切片
   */
  record ActivityPage(long total, List<ActivityItem> items) {}
}
