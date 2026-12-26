-- A suspended read receives its result in a later Durable invocation.
ALTER TABLE steps ADD COLUMN call_id TEXT;
