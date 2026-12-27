-- 本机任务和对话留在设备上。账号只记录服务端受理的模型调用，未获可信回执时用量为空。
CREATE TABLE agent_local_model_calls (
    request_id varchar(36) PRIMARY KEY,
    owner_id varchar(36) NOT NULL,
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    model_name text NOT NULL,
    known_tokens bigint
);

CREATE INDEX agent_local_model_calls_owner_time ON agent_local_model_calls (owner_id, created_at);
