package com.donts.backend.agent.interfaces.http.sandbox;

import com.donts.backend.agent.application.sandbox.cloud.SandboxCapabilitiesService;
import com.donts.backend.agent.application.sandbox.cloud.dto.SandboxCapabilityView;
import com.donts.backend.common.dto.ApiResponse;
import com.donts.backend.identity.api.ExecutionIdentity;
import lombok.RequiredArgsConstructor;
import org.springframework.web.bind.annotation.*;

/**
 * 查询沙箱可用性，不返回密钥或模板连接令牌。
 */
@RestController
@RequestMapping("/api/v1/agent/sandbox")
@RequiredArgsConstructor
public class SandboxController {
  /** 汇总沙箱可用性与生效执行限额的应用服务。 */
  private final SandboxCapabilitiesService capabilities;

  /**
   * 获取当前设备会话的可信身份。
   */
  private final ExecutionIdentity identity;

  @GetMapping("/capabilities")
  public ApiResponse<SandboxCapabilityView> capabilities() {
    ExecutionIdentity.SessionReference session = identity.capture();
    return ApiResponse.success(capabilities.capabilities(session.ownerId()));
  }
}
