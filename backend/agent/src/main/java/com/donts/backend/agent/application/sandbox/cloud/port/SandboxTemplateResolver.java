package com.donts.backend.agent.application.sandbox.cloud.port;

import com.donts.backend.agent.application.sandbox.dto.ExecutionInputs;

/** 沙箱准入模板解析端口。 */
public interface SandboxTemplateResolver {
  String template(String ownerId, String taskId, ExecutionInputs options);
}
