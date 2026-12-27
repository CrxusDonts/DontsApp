-- A later call can reuse children from several earlier dispatches. Keep the original order only.
CREATE TABLE delegation_calls (
    conversation_id TEXT NOT NULL,
    task_id TEXT NOT NULL,
    call_id TEXT NOT NULL,
    fingerprint TEXT NOT NULL,
    child_ids TEXT NOT NULL,
    PRIMARY KEY (conversation_id, task_id, call_id),
    FOREIGN KEY (conversation_id, task_id) REFERENCES tasks(conversation_id, task_id) ON DELETE CASCADE
) STRICT;
