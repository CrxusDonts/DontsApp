package com.donts.backend.capture.infrastructure.persistence.subscription;

import com.donts.backend.capture.application.subscription.port.SubscriptionBatchStore;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionBatchState;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionScope;
import java.time.Instant;
import org.apache.ibatis.annotations.Delete;
import org.apache.ibatis.annotations.Insert;
import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Select;
import org.apache.ibatis.annotations.Update;

/** 将批量确认时的未读快照与实际应用修订分别持久化。 */
@Mapper
public interface SubscriptionBatchMapper extends SubscriptionBatchStore {
  @Override
  @Insert(
      """
      INSERT INTO public.capture_subscription_read_batches (owner_id, id, expires_at)
      VALUES (#{ownerId}, #{id}, #{expiresAt})
      """)
  void createBatch(String ownerId, String id, Instant expiresAt);

  @Override
  @Insert(
      """
      <script>
      INSERT INTO public.capture_subscription_read_batch_items (owner_id, batch_id, entry_id, preview_revision)
      SELECT e.owner_id, #{id}, e.id, e.state_revision
      FROM public.capture_subscription_entries e
      JOIN public.capture_subscription_sources s ON s.owner_id = e.owner_id AND s.id = e.source_id
      """
          + SubscriptionEntryScopeSql.FILTERS
          + """
          AND NOT e.is_read
          </script>
          """)
  int snapshotUnread(String ownerId, String id, SubscriptionScope scope);

  @Override
  @Select(
      """
      SELECT id, applied_count, undone_count FROM public.capture_subscription_read_batches
      WHERE owner_id = #{ownerId} AND id = #{id} AND expires_at > #{now}
      FOR UPDATE
      """)
  SubscriptionBatchState lockBatch(String ownerId, String id, Instant now);

  @Override
  @Delete(
      """
      WITH expired AS (
        DELETE FROM public.capture_subscription_read_batches b
        USING (
          SELECT owner_id, id FROM public.capture_subscription_read_batches
          WHERE expires_at <= #{now}
          ORDER BY expires_at, owner_id, id
          LIMIT 100 FOR UPDATE SKIP LOCKED
        ) due
        WHERE b.owner_id = due.owner_id AND b.id = due.id
        RETURNING b.owner_id, b.id
      )
      DELETE FROM public.capture_subscription_read_batch_items i
      USING expired
      WHERE i.owner_id = expired.owner_id AND i.batch_id = expired.id
      """)
  void purgeExpired(Instant now);

  @Override
  @Update(
      """
      WITH changed AS (
        UPDATE public.capture_subscription_entries e
        SET is_read = TRUE, state_revision = state_revision + 1
        FROM public.capture_subscription_read_batch_items i
        WHERE i.owner_id = #{ownerId} AND i.batch_id = #{id}
          AND e.owner_id = i.owner_id AND e.id = i.entry_id AND NOT e.is_read
          AND e.state_revision = i.preview_revision
        RETURNING e.id, e.state_revision
      )
      UPDATE public.capture_subscription_read_batch_items i
      SET applied_revision = changed.state_revision
      FROM changed
      WHERE i.owner_id = #{ownerId} AND i.batch_id = #{id} AND i.entry_id = changed.id
      """)
  int applyBatchEntries(String ownerId, String id);

  @Override
  @Update(
      """
      UPDATE public.capture_subscription_entries e
      SET is_read = FALSE, state_revision = state_revision + 1
      FROM public.capture_subscription_read_batch_items i
      WHERE i.owner_id = #{ownerId} AND i.batch_id = #{id}
        AND e.owner_id = i.owner_id AND e.id = i.entry_id
        AND e.is_read AND e.state_revision = i.applied_revision
      """)
  int undoBatchEntries(String ownerId, String id);

  @Override
  @Update(
      """
      UPDATE public.capture_subscription_read_batches SET applied_count = #{count}
      WHERE owner_id = #{ownerId} AND id = #{id}
      """)
  void recordApplied(String ownerId, String id, int count);

  @Override
  @Update(
      """
      UPDATE public.capture_subscription_read_batches SET undone_count = #{count}
      WHERE owner_id = #{ownerId} AND id = #{id}
      """)
  void recordUndone(String ownerId, String id, int count);
}
