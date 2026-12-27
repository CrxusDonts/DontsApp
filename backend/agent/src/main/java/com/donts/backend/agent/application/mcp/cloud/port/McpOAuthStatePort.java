package com.donts.backend.agent.application.mcp.cloud.port;

import com.donts.backend.agent.application.mcp.cloud.dto.McpConnectionData;
import com.donts.backend.agent.application.mcp.cloud.dto.McpOAuthPending;
import com.donts.backend.agent.application.mcp.cloud.dto.McpOAuthTokens;

/** MCP OAuth 授权挑战状态、凭据提交与刷新互斥持久化端口。 */
public interface McpOAuthStatePort {
  McpConnectionData connection(String owner, String id);

  void save(McpOAuthPending pending);

  McpOAuthPending consume(String stateHash);

  void complete(McpOAuthPending pending, McpOAuthTokens tokens);

  void release(McpOAuthPending pending);

  boolean claimRefresh(McpConnectionData connection, String nonce);

  void completeRefresh(McpConnectionData connection, String nonce, McpOAuthTokens tokens);

  void releaseRefresh(McpConnectionData connection, String nonce, boolean invalid);
}
