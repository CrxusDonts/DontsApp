package com.donts.backend.agent.application.execution.port;

import com.donts.backend.agent.application.execution.dto.ExecutionItemDetail;
import com.donts.backend.agent.application.task.dto.RunLease;

/** 引擎只写执行进度与脱敏轨迹，查询与云端沙箱事件留给宿主。 */
public interface ExecutionRecorder {
  /**
   * 在租约围栏内写入或按修订更新单条结构化工具执行记录，并同事务追加 activity 事件。
   *
   * @param lease 当前运行租约
   * @param detail 含脱敏输入输出的执行项详情
   */
  void toolExecution(RunLease lease, ExecutionItemDetail detail);

  /**
   * 在租约围栏内更新任务当前执行阶段说明（仅用于展示，不代表工具已完成）。
   *
   * @param lease 当前运行租约
   * @param action 当前阶段说明，清空时可为 null
   */
  void progress(RunLease lease, String action);
}
