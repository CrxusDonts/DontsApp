package com.donts.backend.agent.application.mcp.cloud;

import com.donts.backend.agent.application.mcp.cloud.dto.McpConnectionData;
import com.donts.backend.agent.application.mcp.cloud.dto.McpOAuthPending;
import com.donts.backend.agent.application.mcp.cloud.dto.McpOAuthTokens;
import com.donts.backend.agent.application.mcp.cloud.port.McpOAuthStatePort;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

/**
 * MCP OAuth 授权与凭据刷新事务协调器：将短事务（含 {@code REQUIRES_NEW} 刷新互斥边界）集中收口在应用层，避免外部令牌交换 I/O 持锁。
 */
@Service
@RequiredArgsConstructor
public class McpOAuthCoordinator {
  /** OAuth 挑战状态与刷新租约端口。 */
  private final McpOAuthStatePort states;

  public McpConnectionData connection(String owner, String id) {
    return states.connection(owner, id);
  }

  public void save(McpOAuthPending pending) {
    states.save(pending);
  }

  public McpOAuthPending consume(String stateHash) {
    return states.consume(stateHash);
  }

  public void complete(McpOAuthPending pending, McpOAuthTokens tokens) {
    states.complete(pending, tokens);
  }

  public void release(McpOAuthPending pending) {
    states.release(pending);
  }

  @Transactional(propagation = Propagation.REQUIRES_NEW)
  public boolean claimRefresh(McpConnectionData connection, String nonce) {
    return states.claimRefresh(connection, nonce);
  }

  @Transactional(propagation = Propagation.REQUIRES_NEW)
  public void completeRefresh(McpConnectionData connection, String nonce, McpOAuthTokens tokens) {
    states.completeRefresh(connection, nonce, tokens);
  }

  @Transactional(propagation = Propagation.REQUIRES_NEW)
  public void releaseRefresh(McpConnectionData connection, String nonce, boolean invalid) {
    states.releaseRefresh(connection, nonce, invalid);
  }
}
