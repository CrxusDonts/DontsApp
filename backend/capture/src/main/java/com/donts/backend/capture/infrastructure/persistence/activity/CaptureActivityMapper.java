package com.donts.backend.capture.infrastructure.persistence.activity;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;
import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Param;
import org.apache.ibatis.annotations.Select;

/** 收集箱活动只读查询 Mapper，仅访问 {@code captures} 基表。 */
@Mapper
public interface CaptureActivityMapper {
  @Select(
      """
      WITH created AS (
          SELECT (c.created_at AT TIME ZONE #{zone})::date AS date, c.id
          FROM captures c
          WHERE c.trashed_at IS NULL
            AND c.owner_id = #{owner}
            AND c.created_at >= COALESCE(CAST(#{start} AS timestamptz), '-infinity'::timestamptz)
            AND c.created_at < #{end}
      )
      SELECT date, COUNT(DISTINCT id) AS new_captures
      FROM created
      GROUP BY GROUPING SETS ((date), ())
      ORDER BY date NULLS LAST
      """)
  List<DailyCountRow> counts(
      @Param("owner") String owner,
      @Param("start") Instant start,
      @Param("end") Instant end,
      @Param("zone") String zone);

  @Select(
      """
      WITH objects AS MATERIALIZED (
          SELECT c.id, MAX(c.title) AS title, MAX(c.created_at) AS recent
          FROM captures c
          WHERE c.trashed_at IS NULL
            AND c.owner_id = #{owner}
            AND c.created_at >= COALESCE(CAST(#{start} AS timestamptz), '-infinity'::timestamptz)
            AND c.created_at < #{end}
          GROUP BY c.id
      ), page AS MATERIALIZED (
          SELECT id, title, recent FROM objects
          ORDER BY recent DESC, id COLLATE "C"
          LIMIT #{limit}
      )
      SELECT p.id, p.title, p.recent, totals.total
      FROM (SELECT COUNT(*) AS total FROM objects) totals
      LEFT JOIN page p ON TRUE
      ORDER BY p.recent DESC, p.id COLLATE "C"
      """)
  List<CaptureActivityRow> items(
      @Param("owner") String owner,
      @Param("start") Instant start,
      @Param("end") Instant end,
      @Param("limit") int limit);

  record DailyCountRow(LocalDate date, long newCaptures) {}

  record CaptureActivityRow(String id, String title, Instant recent, long total) {}
}
