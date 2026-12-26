package com.donts.backend.agent.infrastructure.engine.delegation.cloud;

import com.donts.backend.agent.application.task.dto.DelegatedTaskBatch;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.DelegatedTaskStore;
import com.donts.backend.agent.infrastructure.engine.delegation.DelegatedScope;
import com.donts.backend.agent.infrastructure.engine.delegation.DelegatedTaskEngine;
import io.agentscope.core.tool.AgentTool;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;
import reactor.core.scheduler.Scheduler;

/** 按主工具调用号幂等准入，完成业务交接后直接返回按输入顺序排列的进度回执。 */
@Component
@RequiredArgsConstructor
public class DelegateTasksTool {
  /** 分工及调用幂等凭据。 */
  private final DelegatedTaskStore tasks;

  /** 提交给宿主的唯一 Durable 运行时。 */
  private final CloudBackgroundHandoff handoff;

  /** 阻塞数据库与框架持久化操作的执行入口。 */
  private final Scheduler agentBlockingScheduler;

  /** 只接受当前父运行的租约。后台凭据由持久化关联单独恢复。 */
  public AgentTool tool(RunLease lease) {
    return DelegatedTaskEngine.tool(
        DelegatedScope.KNOWLEDGE,
        agentBlockingScheduler,
        (call, assignments) -> {
          DelegatedTaskBatch batch = tasks.start(lease, call, assignments);
          if (batch.started()) {
            handoff.start(lease, batch.tasks());
          }
          return batch.tasks();
        });
  }
}
