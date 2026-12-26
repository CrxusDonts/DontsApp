-- AgentScope owns the frozen input. The local ledger identifies the call, its
-- precondition and the user's decision, never its arguments or credentials.
ALTER TABLE effects ADD COLUMN call_id TEXT;
ALTER TABLE effects ADD COLUMN basis TEXT;
ALTER TABLE effects ADD COLUMN approved INTEGER CHECK (approved IN (0, 1));
CREATE UNIQUE INDEX effect_call ON effects(conversation_id, operation_id, call_id);
