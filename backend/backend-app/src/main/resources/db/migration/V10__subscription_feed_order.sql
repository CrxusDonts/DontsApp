-- Keep the first imported order of items sharing a timestamp. Older rows have no recorded feed position.
ALTER TABLE public.capture_subscription_entries
    ADD COLUMN feed_priority integer NOT NULL DEFAULT 0;

DROP INDEX public.capture_subscription_entries_sort_idx;
DROP INDEX public.capture_subscription_entries_source_idx;
DROP INDEX public.capture_subscription_entries_unread_idx;
DROP INDEX public.capture_subscription_entries_starred_idx;

CREATE INDEX capture_subscription_entries_sort_idx
    ON public.capture_subscription_entries (owner_id, sort_at DESC, feed_priority DESC, id DESC);
CREATE INDEX capture_subscription_entries_source_idx
    ON public.capture_subscription_entries (owner_id, source_id, sort_at DESC, feed_priority DESC, id DESC);
CREATE INDEX capture_subscription_entries_unread_idx
    ON public.capture_subscription_entries (owner_id, sort_at DESC, feed_priority DESC, id DESC) WHERE NOT is_read;
CREATE INDEX capture_subscription_entries_starred_idx
    ON public.capture_subscription_entries (owner_id, sort_at DESC, feed_priority DESC, id DESC) WHERE starred;
