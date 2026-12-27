-- Model configuration is per user submission. A background continuation shares that task.
ALTER TABLE tasks RENAME COLUMN provider TO api_style;
ALTER TABLE tasks ADD COLUMN model_profile_id TEXT;
ALTER TABLE tasks ADD COLUMN model_version TEXT;
ALTER TABLE tasks ADD COLUMN model_options TEXT;
ALTER TABLE tasks ADD COLUMN model_effective_efforts TEXT NOT NULL DEFAULT '[]';

-- Locate the user's latest choice without loading the conversation or following a wakeup.
CREATE INDEX turns_latest_message ON turns(conversation_id, ordinal DESC, task_id)
    WHERE wake_from IS NULL;
