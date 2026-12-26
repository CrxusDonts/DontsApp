-- 旧版只在原主进程中执行的子任务没有 Durable 检查点，不能安全补发。
-- 保留已完成结果、原始步骤和预算记录，仅闭合升级时仍然悬挂的旧执行。
UPDATE agent_delegated_tasks
SET status = 'cancelled',
    current_activity = NULL,
    error_code = 'parent_cancelled',
    error_message = '原执行进程已结束，旧版子任务无法继续。可重新委派。',
    finished_at = COALESCE(finished_at, now()),
    duration_ms = COALESCE(duration_ms, CASE WHEN started_at IS NOT NULL THEN
        LEAST(2147483647, GREATEST(0, EXTRACT(EPOCH FROM (now() - started_at)) * 1000))::integer END),
    trace_version = trace_version + 1,
    steps = COALESCE((
        SELECT jsonb_agg(CASE WHEN item->>'status' = 'running'
            THEN item || jsonb_build_object('status', 'cancelled', 'finishedAt', now())
            ELSE item END ORDER BY position)
        FROM jsonb_array_elements(steps) WITH ORDINALITY AS s(item, position)
    ), '[]'::jsonb)
WHERE status = 'running' AND dispatch_id IS NULL AND durable_job_id IS NULL;
