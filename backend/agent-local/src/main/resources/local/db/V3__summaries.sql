-- Keep each explicit summary at its exact turn boundary, including assistant-only wakeups.
CREATE TABLE conversation_summaries (
    conversation_id TEXT NOT NULL,
    operation_id TEXT NOT NULL,
    request_hash TEXT NOT NULL,
    anchor_ordinal INTEGER NOT NULL,
    summary TEXT NOT NULL,
    compacted_at INTEGER NOT NULL,
    compacted_turns INTEGER NOT NULL CHECK (compacted_turns > 0),
    source_chars INTEGER NOT NULL CHECK (source_chars >= 0),
    PRIMARY KEY (conversation_id, operation_id),
    UNIQUE (conversation_id, anchor_ordinal),
    FOREIGN KEY (conversation_id, anchor_ordinal)
        REFERENCES turns(conversation_id, ordinal) ON DELETE CASCADE
) STRICT;
