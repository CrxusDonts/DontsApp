ALTER TABLE public.capture_subscription_sources
    ADD COLUMN etag text,
    ADD COLUMN last_modified text;

DROP INDEX public.capture_subscription_entries_source_unread_idx;

CREATE INDEX capture_subscription_entries_source_unread_idx
    ON public.capture_subscription_entries (owner_id, source_id, sort_at DESC, feed_priority DESC, id DESC) WHERE NOT is_read;
