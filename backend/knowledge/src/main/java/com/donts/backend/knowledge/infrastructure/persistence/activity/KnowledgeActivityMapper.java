package com.donts.backend.knowledge.infrastructure.persistence.activity;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;
import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Param;
import org.apache.ibatis.annotations.Select;

/** 知识库文档版本活动只读查询 Mapper，仅访问 {@code knowledge_*} 基表。 */
@Mapper
public interface KnowledgeActivityMapper {
  @Select(
      """
      WITH edited AS (
          SELECT (v.saved_at AT TIME ZONE #{zone})::date AS date, d.id
          FROM knowledge_document_versions v
          JOIN knowledge_documents d
            ON d.id = v.document_id AND d.owner_id = v.owner_id
          WHERE d.trashed_at IS NULL
            AND v.owner_id = #{owner}
            AND v.saved_at >= COALESCE(CAST(#{start} AS timestamptz), '-infinity'::timestamptz)
            AND v.saved_at < #{end}
      )
      SELECT date, COUNT(DISTINCT id) AS edited_pages
      FROM edited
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
          SELECT d.id, MAX(d.title) AS title, MAX(v.saved_at) AS recent
          FROM knowledge_document_versions v
          JOIN knowledge_documents d
            ON d.id = v.document_id AND d.owner_id = v.owner_id
          WHERE d.trashed_at IS NULL
            AND v.owner_id = #{owner}
            AND v.saved_at >= COALESCE(CAST(#{start} AS timestamptz), '-infinity'::timestamptz)
            AND v.saved_at < #{end}
          GROUP BY d.id
      ), page AS MATERIALIZED (
          SELECT id, title, recent FROM objects
          ORDER BY recent DESC, id COLLATE "C"
          LIMIT #{limit}
      )
      SELECT p.id,
          CASE WHEN btrim(p.title) IN ('', '未命名页面')
              THEN (
                  SELECT CASE
                      WHEN length(s.sentence) > 40 THEN left(s.sentence, 40) || '…'
                      ELSE COALESCE(NULLIF(s.sentence, ''), '未命名页面')
                  END
                  FROM knowledge_documents d
                  CROSS JOIN LATERAL (
                      SELECT btrim(regexp_replace(
                          substring(d.search_text, '(?n)^[[:blank:]]*([^[:space:]].*)'),
                          '[[:space:]]+', ' ', 'g'
                      )) AS first_line
                  ) l
                  CROSS JOIN LATERAL (
                      SELECT substring(l.first_line, '^.*?(?:[。！？]|[.!?](?= |$)|$)') AS sentence
                  ) s
                  WHERE d.trashed_at IS NULL AND d.owner_id = #{owner} AND d.id = p.id
              )
              ELSE p.title END AS title,
          p.recent,
          totals.total
      FROM (SELECT COUNT(*) AS total FROM objects) totals
      LEFT JOIN page p ON TRUE
      ORDER BY p.recent DESC, p.id COLLATE "C"
      """)
  List<DocumentActivityRow> items(
      @Param("owner") String owner,
      @Param("start") Instant start,
      @Param("end") Instant end,
      @Param("limit") int limit);

  record DailyCountRow(LocalDate date, long editedPages) {}

  record DocumentActivityRow(String id, String title, Instant recent, long total) {}
}
