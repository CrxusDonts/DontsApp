package com.donts.backend.agent.interfaces.http.task;

import com.donts.backend.agent.application.task.cloud.ExecutionPolicies;
import com.donts.backend.agent.application.task.cloud.dto.ExecutionSettingsCommand;
import com.donts.backend.agent.application.task.cloud.dto.ExecutionSettingsView;
import com.donts.backend.common.dto.ApiResponse;
import com.donts.backend.identity.api.ExecutionIdentity;
import lombok.RequiredArgsConstructor;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/v1/agent/execution-settings")
@RequiredArgsConstructor
public class ExecutionSettingsController {
  /** 账号生效执行限额设置应用服务。 */
  private final ExecutionPolicies policies;

  /** 可信当前设备会话身份。 */
  private final ExecutionIdentity identity;

  @GetMapping
  public ApiResponse<ExecutionSettingsView> get() {
    return ApiResponse.success(policies.get(identity.capture().ownerId()));
  }

  @PutMapping
  public ApiResponse<ExecutionSettingsView> save(@RequestBody ExecutionSettingsCommand command) {
    return ApiResponse.success(policies.save(identity.capture().ownerId(), command));
  }
}
