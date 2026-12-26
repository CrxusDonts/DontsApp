-- The private provider data itself stays in the AgentScope checkpoint.
CREATE TABLE model_context (
    conversation_id TEXT NOT NULL,
    operation_id TEXT NOT NULL,
    fingerprint TEXT NOT NULL,
    PRIMARY KEY (conversation_id, operation_id, fingerprint),
    FOREIGN KEY (conversation_id, operation_id) REFERENCES turns(conversation_id, operation_id) ON DELETE CASCADE
) STRICT;
