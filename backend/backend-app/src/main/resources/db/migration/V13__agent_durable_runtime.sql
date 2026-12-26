-- AgentScope 2.1 PostgresBackend 在启动时只检查表结构，建表权限留给 Flyway。
CREATE TABLE durable_records (
    record_key varchar(512) PRIMARY KEY,
    payload text
);
CREATE TABLE durable_parts (
    record_key varchar(512) NOT NULL,
    part_key varchar(512) NOT NULL,
    payload text NOT NULL,
    PRIMARY KEY (record_key, part_key)
);
CREATE TABLE durable_work (
    queue varchar(256) NOT NULL,
    record_key varchar(512) NOT NULL,
    work_id varchar(512) NOT NULL,
    ready_at bigint NOT NULL,
    payload text NOT NULL,
    PRIMARY KEY (queue, record_key, work_id)
);
CREATE INDEX durable_work_ready ON durable_work (queue, ready_at, record_key, work_id);
CREATE INDEX durable_work_scoped_ready ON durable_work (queue, record_key, ready_at, work_id);
CREATE INDEX durable_records_key_order ON durable_records (record_key COLLATE "C")
    WHERE payload IS NOT NULL;
CREATE INDEX durable_parts_key_order ON durable_parts (record_key, part_key COLLATE "C");

-- 业务事务与框架独立提交。待交接标记只用于补送，执行顺序、租约和重领由 Durable 管理。
ALTER TABLE agent_tasks
    ADD COLUMN durable_pending boolean NOT NULL DEFAULT false,
    ADD COLUMN durable_epoch bigint NOT NULL DEFAULT 0;
UPDATE agent_tasks SET durable_pending = true
WHERE status IN ('queued', 'running', 'stopping', 'waiting_confirmation')
    AND superseded_by_task_id IS NULL;
CREATE INDEX agent_tasks_durable_pending ON agent_tasks (conversation_id, created_at, id)
    WHERE durable_pending;
