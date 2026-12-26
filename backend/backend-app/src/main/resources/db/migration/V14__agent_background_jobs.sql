-- 原分工只保存业务归属和交接凭据；执行、追加、停止和唤醒使用 AgentScope Job。
ALTER TABLE agent_delegated_tasks
    ADD COLUMN dispatch_id varchar(36),
    ADD COLUMN dispatch_session_digest varchar(64),
    ADD COLUMN durable_job_id text,
    ADD COLUMN cancel_pending boolean NOT NULL DEFAULT false,
    ADD COLUMN trace_parent varchar(55);
CREATE INDEX agent_delegated_dispatch ON agent_delegated_tasks (dispatch_id,ordinal)
    WHERE dispatch_id IS NOT NULL;
CREATE INDEX agent_delegated_unsent ON agent_delegated_tasks (started_at,id)
    WHERE dispatch_id IS NOT NULL AND durable_job_id IS NULL AND status='running';

CREATE INDEX agent_delegated_stopping ON agent_delegated_tasks (finished_at,id)
    WHERE cancel_pending;

-- 已发出的请求即使在用户停止后才结束，也只能结算本子任务的原始预留。
ALTER TABLE agent_model_calls ADD COLUMN delegated_child_id varchar(36);
