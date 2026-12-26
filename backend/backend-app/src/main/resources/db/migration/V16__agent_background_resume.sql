-- 后台分工回到原任务的同一目标和预算周期。运行队列与执行权仍只存于 Durable。
ALTER TABLE agent_tasks
    ADD COLUMN wake_id varchar(36),
    ADD COLUMN wake_started_at timestamptz;
ALTER TABLE agent_delegated_tasks ADD COLUMN wake_id varchar(36);
