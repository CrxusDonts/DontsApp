package com.donts.backend.capture.infrastructure.persistence.subscription;

import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Entry;
import com.donts.backend.capture.application.subscription.port.SubscriptionEntryStore;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionContent;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionCursor;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionEntryWrite;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionScope;
import java.time.Instant;
import java.util.List;
import org.apache.ibatis.annotations.Insert;
import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Select;
import org.apache.ibatis.annotations.Update;

/** 条目合并和账号内列表，区分正文版本、状态修订和首次入库顺序。 */
@Mapper
public interface SubscriptionEntryMapper extends SubscriptionEntryStore {
  /** 卡片永久删除后投影为空；已回收的卡片仍保持关联。 */
  String ENTRY_VIEW =
      """
      SELECT e.id, e.source_id, COALESCE(s.custom_title, s.title) AS source_title,
             e.title, e.author, e.url, e.published_at,
             e.discovered_at, e.preview, e.content_kind, e.is_read AS read, e.starred,
             c.id AS capture_id, (c.trashed_at IS NOT NULL) AS capture_trashed, e.sort_at, e.feed_priority
      FROM public.capture_subscription_entries e
      JOIN public.capture_subscription_sources s ON s.owner_id = e.owner_id AND s.id = e.source_id
      LEFT JOIN public.captures c ON c.owner_id = e.owner_id AND c.id = e.capture_id
      """;

  /** 详情与收集使用相同的版本快照。 */
  String CONTENT =
      """
      SELECT content_version AS version, content_kind, markdown, extracted_markdown
      FROM public.capture_subscription_entries WHERE owner_id = #{ownerId} AND id = #{id}
      """;

  @Override
  @Select(
      "<script>"
          + ENTRY_VIEW
          + SubscriptionEntryScopeSql.FILTERS
          + """
          <if test="cursor != null">
            AND (e.sort_at, e.feed_priority, e.id) &lt; (#{cursor.sortAt}, #{cursor.feedPriority}, #{cursor.id})
          </if>
          ORDER BY e.sort_at DESC, e.feed_priority DESC, e.id DESC
          LIMIT #{limit}
          </script>
          """)
  List<Entry> list(String ownerId, SubscriptionScope scope, SubscriptionCursor cursor, int limit);

  @Override
  @Select(ENTRY_VIEW + " WHERE e.owner_id = #{ownerId} AND e.id = #{id}")
  Entry find(String ownerId, String id);

  @Override
  @Select(CONTENT)
  SubscriptionContent findContent(String ownerId, String id);

  @Override
  @Select(CONTENT + " FOR UPDATE")
  SubscriptionContent lockContent(String ownerId, String id);

  @Override
  @Update(
      """
      UPDATE public.capture_subscription_entries
      SET is_read = COALESCE(#{read}, is_read), starred = COALESCE(#{starred}, starred),
          state_revision = state_revision + 1
      WHERE owner_id = #{ownerId} AND id = #{id}
      """)
  int patchState(String ownerId, String id, Boolean read, Boolean starred);

  @Override
  @Update(
      """
      UPDATE public.capture_subscription_entries
      SET extracted_markdown = #{markdown}, content_version = #{version}
      WHERE owner_id = #{ownerId} AND id = #{id}
      """)
  void storeExtraction(String ownerId, String id, String version, String markdown);

  @Override
  @Update(
      """
      UPDATE public.capture_subscription_entries SET capture_id = #{captureId}
      WHERE owner_id = #{ownerId} AND id = #{id}
      """)
  void associateCapture(String ownerId, String id, String captureId);

  @Override
  @Update(
      """
      UPDATE public.capture_subscription_entries e
      SET is_read = TRUE
      FROM (
        SELECT id FROM public.capture_subscription_entries
        WHERE owner_id = #{ownerId} AND source_id = #{sourceId}
        ORDER BY sort_at DESC, feed_priority DESC, id DESC
        OFFSET #{unreadLimit}
      ) older
      WHERE e.owner_id = #{ownerId} AND e.id = older.id
      """)
  void setInitialRead(String ownerId, String sourceId, int unreadLimit);

  @Override
  @Insert(
      """
      <script>
      INSERT INTO public.capture_subscription_entries AS current (
        owner_id, id, source_id, item_key, title, author, url, published_at, discovered_at, sort_at, feed_priority,
        preview, is_read, starred, state_revision, content_version, content_kind, markdown
      ) VALUES
      <foreach collection="rows" item="row" separator=",">
        (#{ownerId}, #{row.id}, #{sourceId}, #{row.item.key}, #{row.item.title}, #{row.item.author},
         #{row.item.url}, #{row.item.publishedAt}, #{now}, #{row.sortAt}, #{row.feedPriority}, #{row.item.preview},
         FALSE, FALSE, 0, #{row.version}, #{row.item.contentKind}, #{row.item.markdown})
      </foreach>
      ON CONFLICT (owner_id, source_id, item_key) DO UPDATE
      SET title = EXCLUDED.title, author = EXCLUDED.author, url = EXCLUDED.url,
          published_at = EXCLUDED.published_at, preview = EXCLUDED.preview,
          content_kind = EXCLUDED.content_kind, markdown = EXCLUDED.markdown,
          content_version = EXCLUDED.content_version,
          extracted_markdown = CASE WHEN current.url IS NOT DISTINCT FROM EXCLUDED.url
                                     THEN current.extracted_markdown ELSE NULL END
      WHERE (current.title, current.author, current.url, current.published_at, current.preview,
             current.content_kind, current.markdown)
         IS DISTINCT FROM
            (EXCLUDED.title, EXCLUDED.author, EXCLUDED.url, EXCLUDED.published_at, EXCLUDED.preview,
             EXCLUDED.content_kind, EXCLUDED.markdown)
      </script>
      """)
  void mergeEntries(
      String ownerId, String sourceId, Instant now, List<SubscriptionEntryWrite> rows);
}
