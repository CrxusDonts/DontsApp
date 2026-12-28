-- Persist turn timing and per-step execution duration for timeline parity.
ALTER TABLE turns ADD COLUMN started_at INTEGER;
ALTER TABLE turns ADD COLUMN finished_at INTEGER;
ALTER TABLE steps ADD COLUMN duration_ms INTEGER;
