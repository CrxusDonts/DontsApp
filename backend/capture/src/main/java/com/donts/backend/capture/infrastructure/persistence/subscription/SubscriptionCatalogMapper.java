package com.donts.backend.capture.infrastructure.persistence.subscription;

import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Group;
import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Source;
import com.donts.backend.capture.application.subscription.port.SubscriptionCatalogStore;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionRefresh;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionRefreshResult;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionSourceWrite;
import java.time.Instant;
import java.util.List;
import org.apache.ibatis.annotations.Delete;
import org.apache.ibatis.annotations.Insert;
import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Select;
import org.apache.ibatis.annotations.Update;

/** 在订阅来源行上维护跨节点刷新租约，并按可信账号查询来源和分组。 */
@Mapper
public interface SubscriptionCatalogMapper extends SubscriptionCatalogStore {
  /** 公开来源概览，未读数限于该来源。 */
  String SOURCE_VIEW =
      """
      SELECT s.id, s.title, s.feed_url, s.site_url, s.group_id, s.active,
             (SELECT count(*) FROM public.capture_subscription_entries e
              WHERE e.owner_id = s.owner_id AND e.source_id = s.id AND NOT e.is_read) AS unread_count,
             s.last_success_at, s.last_error,
             (s.active AND (s.refresh_requested OR s.lease_token IS NOT NULL)) AS refreshing
      FROM public.capture_subscription_sources s
      WHERE s.owner_id = #{ownerId}
      """;

  @Override
  @Select(
      """
      SELECT id, name FROM public.capture_subscription_groups
      WHERE owner_id = #{ownerId} ORDER BY lower(name), id
      """)
  List<Group> listGroups(String ownerId);

  @Override
  @Select(SOURCE_VIEW + " ORDER BY lower(s.title), s.id")
  List<Source> listSources(String ownerId);

  @Override
  @Select(
      "SELECT EXISTS (SELECT 1 FROM public.capture_subscription_groups WHERE owner_id = #{ownerId} AND id = #{id})")
  boolean hasGroup(String ownerId, String id);

  @Override
  @Select(
      "SELECT EXISTS (SELECT 1 FROM public.capture_subscription_sources WHERE owner_id = #{ownerId} AND id = #{id})")
  boolean hasSource(String ownerId, String id);

  @Override
  @Select(SOURCE_VIEW + " AND s.id = #{id}")
  Source findSource(String ownerId, String id);

  @Override
  @Select(SOURCE_VIEW + " AND s.feed_key = #{feedKey}")
  Source findByFeedKey(String ownerId, String feedKey);

  @Override
  @Insert(
      """
      INSERT INTO public.capture_subscription_groups (owner_id, id, name)
      VALUES (#{ownerId}, #{id}, #{name})
      """)
  void insertGroup(String ownerId, String id, String name);

  @Override
  @Update(
      """
      UPDATE public.capture_subscription_groups SET name = #{name}
      WHERE owner_id = #{ownerId} AND id = #{id}
      """)
  int renameGroup(String ownerId, String id, String name);

  @Override
  @Delete(
      "DELETE FROM public.capture_subscription_groups WHERE owner_id = #{ownerId} AND id = #{id}")
  int deleteGroup(String ownerId, String id);

  @Override
  @Update(
      """
      UPDATE public.capture_subscription_sources SET group_id = NULL
      WHERE owner_id = #{ownerId} AND group_id = #{groupId}
      """)
  void ungroupSources(String ownerId, String groupId);

  @Override
  @Insert(
      """
      INSERT INTO public.capture_subscription_sources (
          owner_id, id, title, feed_url, feed_key, site_url, group_id, active,
          last_success_at, consecutive_failures, next_refresh_at, refresh_requested
      ) VALUES (
          #{ownerId}, #{id}, #{feed.title}, #{feed.feedUrl}, #{feedKey}, #{feed.siteUrl}, #{groupId},
          TRUE, #{now}, 0, #{nextRefreshAt}, FALSE
      )
      """)
  void insertSource(SubscriptionSourceWrite source);

  @Override
  @Update(
      """
      UPDATE public.capture_subscription_sources
      SET title = #{feed.title}, site_url = #{feed.siteUrl}, group_id = #{groupId}, active = TRUE,
          last_success_at = #{now}, last_error = NULL, consecutive_failures = 0,
          next_refresh_at = #{nextRefreshAt}, refresh_requested = FALSE,
          lease_token = NULL, lease_until = NULL
      WHERE owner_id = #{ownerId} AND id = #{id}
      """)
  void reactivateSource(SubscriptionSourceWrite source);

  @Override
  @Update(
      """
      UPDATE public.capture_subscription_sources
      SET group_id = #{groupId}
      WHERE owner_id = #{ownerId} AND id = #{id}
      """)
  int moveSource(String ownerId, String id, String groupId);

  @Override
  @Update(
      """
      UPDATE public.capture_subscription_sources
      SET active = #{active},
          next_refresh_at = CASE WHEN #{active} AND NOT active THEN #{now} ELSE next_refresh_at END,
          refresh_requested = #{active} AND (NOT active OR refresh_requested),
          lease_token = CASE WHEN #{active} THEN lease_token ELSE NULL END,
          lease_until = CASE WHEN #{active} THEN lease_until ELSE NULL END
      WHERE owner_id = #{ownerId} AND id = #{id}
      """)
  int setSourceActive(String ownerId, String id, boolean active, Instant now);

  @Override
  @Update(
      """
      <script>
      UPDATE public.capture_subscription_sources
      SET refresh_requested = TRUE, next_refresh_at = #{now}
      WHERE owner_id = #{ownerId}
      <if test="sourceId != null">AND id = #{sourceId}</if>
        AND active AND NOT refresh_requested
        AND (lease_until IS NULL OR lease_until &lt;= #{now})
      </script>
      """)
  int requestRefresh(String ownerId, String sourceId, Instant now);

  @Override
  @Select(
      value =
          """
          UPDATE public.capture_subscription_sources s
          SET lease_token = #{token}, lease_until = #{leaseUntil}, refresh_requested = FALSE
          FROM (
              SELECT owner_id, id FROM public.capture_subscription_sources
              WHERE active AND next_refresh_at <= #{now}
                AND (lease_until IS NULL OR lease_until <= #{now})
              ORDER BY refresh_requested DESC, next_refresh_at, owner_id, id
              LIMIT 1 FOR UPDATE SKIP LOCKED
          ) due
          WHERE s.owner_id = due.owner_id AND s.id = due.id
          RETURNING s.owner_id, s.id AS source_id, s.feed_url, s.lease_token, s.consecutive_failures
          """,
      affectData = true)
  SubscriptionRefresh claimRefresh(String token, Instant now, Instant leaseUntil);

  @Override
  @Update(
      """
      <script>
      UPDATE public.capture_subscription_sources
      SET last_error = #{error}, consecutive_failures = #{consecutiveFailures},
          next_refresh_at = #{nextRefreshAt}, lease_token = NULL, lease_until = NULL,
          refresh_requested = FALSE
      <if test="feed != null">
          ,title = #{feed.title}, site_url = #{feed.siteUrl}, last_success_at = #{now}
      </if>
      WHERE owner_id = #{refresh.ownerId} AND id = #{refresh.sourceId} AND active
        AND lease_token = #{refresh.token} AND lease_until &gt; #{now}
      </script>
      """)
  int finishRefresh(SubscriptionRefreshResult result);
}
