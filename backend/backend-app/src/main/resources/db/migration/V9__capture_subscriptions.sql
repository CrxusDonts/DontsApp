CREATE TABLE public.capture_subscription_groups (
    owner_id varchar(36) NOT NULL,
    id varchar(36) NOT NULL,
    name varchar(100) NOT NULL,
    PRIMARY KEY (owner_id, id)
);

CREATE TABLE public.capture_subscription_sources (
    owner_id varchar(36) NOT NULL,
    id varchar(36) NOT NULL,
    title text NOT NULL,
    feed_url text NOT NULL,
    feed_key varchar(64) NOT NULL,
    site_url text,
    group_id varchar(36),
    active boolean NOT NULL,
    last_success_at timestamptz NOT NULL,
    last_error text,
    consecutive_failures integer NOT NULL,
    next_refresh_at timestamptz NOT NULL,
    refresh_requested boolean NOT NULL,
    lease_token varchar(36),
    lease_until timestamptz,
    PRIMARY KEY (owner_id, id),
    UNIQUE (owner_id, feed_key)
);

CREATE INDEX capture_subscription_sources_due_idx
    ON public.capture_subscription_sources (next_refresh_at, owner_id, id) WHERE active;

CREATE TABLE public.capture_subscription_entries (
    owner_id varchar(36) NOT NULL,
    id varchar(36) NOT NULL,
    source_id varchar(36) NOT NULL,
    item_key varchar(64) NOT NULL,
    title text NOT NULL,
    author text,
    url text,
    published_at timestamptz,
    discovered_at timestamptz NOT NULL,
    sort_at timestamptz NOT NULL,
    preview text NOT NULL,
    is_read boolean NOT NULL,
    starred boolean NOT NULL,
    state_revision bigint NOT NULL,
    capture_id varchar(36),
    content_version varchar(36) NOT NULL,
    content_kind varchar(12) NOT NULL,
    markdown text NOT NULL,
    extracted_markdown text,
    PRIMARY KEY (owner_id, id),
    UNIQUE (owner_id, source_id, item_key)
);

CREATE INDEX capture_subscription_entries_sort_idx
    ON public.capture_subscription_entries (owner_id, sort_at DESC, id DESC);
CREATE INDEX capture_subscription_entries_source_idx
    ON public.capture_subscription_entries (owner_id, source_id, sort_at DESC, id DESC);
CREATE INDEX capture_subscription_entries_unread_idx
    ON public.capture_subscription_entries (owner_id, sort_at DESC, id DESC) WHERE NOT is_read;
CREATE INDEX capture_subscription_entries_source_unread_idx
    ON public.capture_subscription_entries (owner_id, source_id) WHERE NOT is_read;
CREATE INDEX capture_subscription_entries_starred_idx
    ON public.capture_subscription_entries (owner_id, sort_at DESC, id DESC) WHERE starred;

CREATE TABLE public.capture_subscription_read_batches (
    owner_id varchar(36) NOT NULL,
    id varchar(36) NOT NULL,
    expires_at timestamptz NOT NULL,
    applied_count integer,
    undone_count integer,
    PRIMARY KEY (owner_id, id)
);

CREATE INDEX capture_subscription_read_batches_expiry_idx
    ON public.capture_subscription_read_batches (expires_at, owner_id, id);

CREATE TABLE public.capture_subscription_read_batch_items (
    owner_id varchar(36) NOT NULL,
    batch_id varchar(36) NOT NULL,
    entry_id varchar(36) NOT NULL,
    preview_revision bigint NOT NULL,
    applied_revision bigint,
    PRIMARY KEY (owner_id, batch_id, entry_id)
);
