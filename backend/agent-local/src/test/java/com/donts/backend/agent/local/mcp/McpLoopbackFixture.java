package com.donts.backend.agent.local.mcp;

import com.donts.backend.agent.infrastructure.mcp.transport.BoundedMcpHttpClient;
import com.donts.backend.agent.infrastructure.mcp.transport.McpEndpointPolicy;
import com.donts.backend.agent.local.workspace.WorkspaceApproval;
import java.net.URI;
import java.util.function.BooleanSupplier;

/** 仅供隔离业务测试。生产入口和测试入口都先经过相同的 HTTPS 配置解析和逐项授权。 */
public final class McpLoopbackFixture {
  /** 测试专用逻辑地址，不解析或实际访问。 */
  public static final String SERVICE = "https://mcp.example.org/mcp";

  private McpLoopbackFixture() {}

  /** 只替换最终连接目标。仍使用真实的传输、授权回调与请求摘要校验。 */
  public static LocalMcp.Session bind(
      LocalMcp config, URI loopback, WorkspaceApproval approval, BooleanSupplier active) {
    McpEndpointPolicy.validateTargetWithoutDns(loopback.toString(), true);
    if (!"http".equals(loopback.getScheme())
        || !"127.0.0.1".equals(loopback.getHost())
        || !"/mcp".equals(loopback.getPath())
        || loopback.getPort() <= 0) {
      throw new IllegalArgumentException("Expected ephemeral MCP fixture");
    }
    return config.bind(
        approval,
        active,
        (target, check, mark) -> {
          if (!SERVICE.equals(target.toString())) {
            throw new IllegalArgumentException("Only synthetic connections may be bound");
          }
          return new McpReadClient.Channel(
              loopback, BoundedMcpHttpClient.builder(loopback, true, check, mark).build());
        });
  }
}
