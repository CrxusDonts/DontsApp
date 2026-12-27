package com.donts.backend.agent.application.mcp.cloud;

import com.donts.backend.agent.application.mcp.cloud.dto.McpConnectionOptions;
import com.donts.backend.agent.application.mcp.cloud.dto.McpConnectionView;
import com.donts.backend.agent.application.mcp.cloud.dto.McpOAuthStart;
import com.donts.backend.agent.application.mcp.cloud.port.McpConnectionStore;
import com.donts.backend.agent.application.mcp.cloud.port.McpOAuth;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;

/**
 * 个人 MCP 连接配置、能力探测与 OAuth 授权编排应用服务，隔离接口层与底层存储/OAuth 端口。
 */
@Service
@RequiredArgsConstructor
public class McpConnectionService {
  /** MCP 连接配置与探测持久化端口。 */
  private final McpConnectionStore connections;

  /** MCP OAuth 授权码流程端口。 */
  private final McpOAuth oauth;

  /**
   * 返回当前部署允许的 MCP 连接模式与能力选项。
   *
   * @return 选项列表
   */
  public List<McpConnectionOptions> options() {
    return connections.options();
  }

  /**
   * 列出当前账号配置的 MCP 连接。
   *
   * @param ownerId 可信账号标识
   * @return 连接视图列表
   */
  public List<McpConnectionView> list(String ownerId) {
    return connections.list(ownerId);
  }

  /**
   * 幂等创建个人 MCP 连接。
   *
   * @param session 可信设备会话
   * @param operationId 幂等操作标识
   * @param name 连接显示名称
   * @param profile 部署预置标识
   * @param endpoint 连接端点
   * @param authMode 认证模式
   * @param credential 凭据密文或原始输入
   * @return 创建后的连接视图
   */
  public McpConnectionView create(
      SessionReference session,
      String operationId,
      String name,
      String profile,
      String endpoint,
      String authMode,
      String credential) {
    return connections.create(session, operationId, name, profile, endpoint, authMode, credential);
  }

  /**
   * 探测远程 MCP 连接可用性并刷新工具目录。
   *
   * @param session 可信设备会话
   * @param connectionId 连接标识
   * @return 最新连接视图
   */
  public McpConnectionView probe(SessionReference session, String connectionId) {
    return connections.probe(session, connectionId);
  }

  /**
   * 撤销并停用指定 MCP 连接。
   *
   * @param session 可信设备会话
   * @param connectionId 连接标识
   */
  public void revoke(SessionReference session, String connectionId) {
    connections.revoke(session, connectionId);
  }

  /**
   * 启动 MCP OAuth PKCE 授权码流程。
   *
   * @param session 可信设备会话
   * @param connectionId 连接标识
   * @return 授权起始视图
   */
  public McpOAuthStart startOAuth(SessionReference session, String connectionId) {
    return oauth.start(session, connectionId);
  }

  /**
   * 完成 MCP OAuth 回调换取并持久化加密令牌。
   *
   * @param state 一次性状态令牌
   * @param code 授权码
   * @param iss 签发方标识
   * @param error 上游错误码
   */
  public void handleOAuthCallback(String state, String code, String iss, String error) {
    oauth.callback(state, code, iss, error);
  }
}
