-- One account per agent.db. Execution checkpoints belong to the SDK's separate LocalBackend.
CREATE TABLE conversations (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    workspace TEXT,
    workspace_identity TEXT,
    updated_at INTEGER NOT NULL,
    revision INTEGER NOT NULL,
    deleting INTEGER NOT NULL DEFAULT 0
) STRICT;
CREATE INDEX conversations_recent ON conversations(deleting, updated_at DESC, id);

-- A goal, its grant and its deadline are frozen once. A continuation reuses this row.
CREATE TABLE tasks (
    conversation_id TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    task_id TEXT NOT NULL,
    user_text TEXT NOT NULL,
    provider TEXT NOT NULL,
    model TEXT NOT NULL,
    access TEXT NOT NULL,
    command_mode TEXT,
    mcp_fingerprint TEXT,
    deadline_millis INTEGER NOT NULL,
    PRIMARY KEY (conversation_id, task_id)
) STRICT;

CREATE TABLE turns (
    conversation_id TEXT NOT NULL,
    operation_id TEXT NOT NULL,
    task_id TEXT NOT NULL,
    ordinal INTEGER NOT NULL,
    wake_from TEXT,
    status TEXT NOT NULL,
    answer TEXT NOT NULL DEFAULT '',
    code TEXT,
    requests INTEGER NOT NULL DEFAULT 0,
    settled INTEGER NOT NULL DEFAULT 0,
    tool_count INTEGER NOT NULL DEFAULT 0,
    input_tokens INTEGER,
    output_tokens INTEGER,
    cached_tokens INTEGER,
    PRIMARY KEY (conversation_id, operation_id),
    UNIQUE (conversation_id, ordinal),
    UNIQUE (conversation_id, wake_from),
    FOREIGN KEY (conversation_id, task_id) REFERENCES tasks(conversation_id, task_id) ON DELETE CASCADE,
    FOREIGN KEY (conversation_id, wake_from) REFERENCES turns(conversation_id, operation_id) ON DELETE CASCADE
) STRICT;
CREATE UNIQUE INDEX turns_single_input ON turns(conversation_id, task_id) WHERE wake_from IS NULL;
CREATE UNIQUE INDEX turns_single_active ON turns(conversation_id) WHERE status IN ('running', 'awaiting_approval');
CREATE INDEX turns_task ON turns(conversation_id, task_id, ordinal);

CREATE TABLE effects (
    conversation_id TEXT NOT NULL,
    operation_id TEXT NOT NULL,
    id TEXT NOT NULL,
    ordinal INTEGER NOT NULL,
    tool TEXT NOT NULL,
    path TEXT,
    digest TEXT NOT NULL,
    state TEXT NOT NULL,
    git_read INTEGER,
    runtime TEXT,
    exit_code INTEGER,
    command_code TEXT,
    PRIMARY KEY (conversation_id, operation_id, id),
    UNIQUE (conversation_id, operation_id, ordinal),
    FOREIGN KEY (conversation_id, operation_id) REFERENCES turns(conversation_id, operation_id) ON DELETE CASCADE
) STRICT;

CREATE TABLE children (
    conversation_id TEXT NOT NULL,
    operation_id TEXT NOT NULL,
    child_id TEXT NOT NULL,
    ordinal INTEGER NOT NULL,
    title TEXT NOT NULL,
    status TEXT NOT NULL,
    requests INTEGER NOT NULL DEFAULT 0,
    settled INTEGER NOT NULL DEFAULT 0,
    input_tokens INTEGER,
    output_tokens INTEGER,
    cached_tokens INTEGER,
    error_code TEXT,
    call_id TEXT NOT NULL,
    fingerprint TEXT NOT NULL,
    job_id TEXT,
    wake_id TEXT,
    iteration INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (conversation_id, child_id),
    UNIQUE (conversation_id, operation_id, ordinal),
    FOREIGN KEY (conversation_id, operation_id) REFERENCES turns(conversation_id, operation_id) ON DELETE CASCADE
) STRICT;
CREATE INDEX children_pending ON children(conversation_id, operation_id)
    WHERE status='running' OR wake_id IS NOT NULL;

-- Empty child_id identifies the main operation. Only relative, visible paths are projected.
CREATE TABLE steps (
    conversation_id TEXT NOT NULL,
    operation_id TEXT NOT NULL,
    child_id TEXT NOT NULL DEFAULT '',
    ordinal INTEGER NOT NULL,
    tool TEXT NOT NULL,
    path TEXT,
    status TEXT NOT NULL,
    PRIMARY KEY (conversation_id, operation_id, child_id, ordinal),
    FOREIGN KEY (conversation_id, operation_id) REFERENCES turns(conversation_id, operation_id) ON DELETE CASCADE
) STRICT;
