package com.donts.backend.agent.application.task.cloud.port;

import com.donts.backend.agent.application.task.dto.DelegatedTaskView;

/** 只向同一账号内正在执行的原始后台分工注入指令，不另行创建任务。 */
public interface DelegatedInstructions {
  /** 同一操作键和内容只能追加一次。 */
  DelegatedTaskView steer(
      String ownerId, String taskId, String childId, String operationId, String content);
}
