-- A single revision covers preferences and settings, including changes during an approval.
CREATE TABLE memory_settings (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    enabled INTEGER NOT NULL CHECK (enabled IN (0, 1)),
    revision INTEGER NOT NULL CHECK (revision > 0)
) STRICT;
INSERT INTO memory_settings(id, enabled, revision) VALUES (1, 0, 1);

-- No conversation foreign key. A confirmed preference outlives the originating conversation.
-- The empty pair identifies conversations without a project. A recreated path has a new identity.
CREATE TABLE personal_memories (
    id TEXT PRIMARY KEY CHECK (length(id) = 36),
    workspace TEXT NOT NULL,
    workspace_identity TEXT NOT NULL,
    revision INTEGER NOT NULL CHECK (revision > 0),
    changed_revision INTEGER NOT NULL UNIQUE CHECK (changed_revision >= revision),
    topic TEXT NOT NULL CHECK (length(topic) BETWEEN 2 AND 80),
    scope TEXT CHECK (length(scope) BETWEEN 1 AND 100),
    content TEXT NOT NULL CHECK (length(content) BETWEEN 1 AND 1000),
    topic_key TEXT NOT NULL,
    content_key TEXT NOT NULL,
    CHECK ((workspace = '') = (workspace_identity = '')),
    UNIQUE (workspace, workspace_identity, topic_key),
    UNIQUE (workspace, workspace_identity, content_key)
) STRICT;
CREATE INDEX memories_by_workspace ON personal_memories(workspace, workspace_identity, changed_revision DESC);
