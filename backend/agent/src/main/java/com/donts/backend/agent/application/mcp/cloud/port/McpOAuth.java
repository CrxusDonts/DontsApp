package com.donts.backend.agent.application.mcp.cloud.port;

import com.donts.backend.agent.application.mcp.cloud.dto.McpOAuthStart;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;

/** Starts a user's remote connection authorization and consumes its browser callback. */
public interface McpOAuth {
  McpOAuthStart start(SessionReference session, String connectionId);

  void callback(String state, String code, String issuer, String error);
}
