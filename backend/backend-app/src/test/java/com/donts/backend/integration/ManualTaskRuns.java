package com.donts.backend.integration;

import com.donts.backend.agent.application.task.cloud.TaskCoordinator;
import com.donts.backend.agent.application.task.cloud.dto.TaskRunBinding;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.infrastructure.persistence.task.TaskMapper;
import java.time.Instant;
import java.util.Optional;
import java.util.UUID;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.JdbcTemplate;

/** 禁用后台执行的业务集成用例手动签发一次执行权。真实调度和重启另由 Durable 用例验证。 */
abstract class ManualTaskRuns {
  @Autowired private TaskCoordinator manualTasks;
  @Autowired private JdbcTemplate manualJdbc;

  protected Optional<RunLease> claimRun() {
    String select =
        "SELECT t.id FROM agent_tasks t WHERE t.status='queued' "
            + " AND t.superseded_by_task_id IS NULL AND t.queue_disposition IS NULL "
            + TaskMapper.CURRENT_ELIGIBLE
            + " AND NOT EXISTS (SELECT FROM agent_tasks a WHERE a.conversation_id=t.conversation_id"
            + " AND a.superseded_by_task_id IS NULL AND a.status IN ("
            + TaskMapper.ACTIVE_STATUSES
            + "))"
            + " ORDER BY t.created_at,t.id LIMIT 1";
    return manualJdbc.queryForList(select, String.class).stream()
        .findFirst()
        .flatMap(id -> bind(id, false));
  }

  protected RunLease rebindRun(RunLease previous) {
    return bind(previous.taskId(), false).orElseThrow();
  }

  protected RunLease bindForSettlement(RunLease previous) {
    return bind(previous.taskId(), true).orElseThrow();
  }

  private Optional<RunLease> bind(String taskId, boolean settling) {
    TaskRunBinding binding =
        manualJdbc.queryForObject(
            "SELECT owner_id,conversation_id,budget_epoch,durable_epoch FROM agent_tasks WHERE id=?",
            (row, index) ->
                TaskRunBinding.builder()
                    .taskId(taskId)
                    .settling(settling)
                    .ownerId(row.getString(1))
                    .conversationId(row.getString(2))
                    .budgetEpoch(row.getInt(3))
                    .epoch(row.getLong(4) + 1)
                    .runId(UUID.randomUUID().toString())
                    .expiresAt(Instant.now().plusSeconds(30))
                    .build(),
            taskId);
    return manualTasks.bindRun(binding);
  }
}
