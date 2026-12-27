package com.donts.backend.agent.infrastructure.persistence.mcp;

import com.donts.backend.agent.application.mcp.cloud.dto.McpConnectionData;
import com.donts.backend.agent.application.mcp.cloud.dto.McpOAuthPending;
import com.donts.backend.agent.application.mcp.cloud.dto.McpOAuthTokens;
import com.donts.backend.agent.application.mcp.cloud.port.McpOAuthStatePort;
import com.donts.backend.agent.infrastructure.persistence.mcp.McpMapper.OAuthConsumedRow;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.annotation.Transactional;

/** Short database transactions for OAuth attempts and credential replacement. */
@Repository
@RequiredArgsConstructor
public class McpOAuthStates implements McpOAuthStatePort {
  /** Existing connection and authorization attempt data. */
  private final McpMapper mapper;

  public McpConnectionData connection(String owner, String id) {
    McpConnectionData data = mapper.get(owner, id);
    if (data == null || data.revokedAt() != null || !"oauth".equals(data.authMode())) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
    return data;
  }

  @Transactional
  public void save(McpOAuthPending pending) {
    McpConnectionData current = mapper.lock(pending.ownerId(), pending.connectionId());
    if (current == null
        || current.revokedAt() != null
        || current.revision() + 1 != pending.revision()
        || !"oauth".equals(current.authMode())) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    if (mapper.advanceOAuth(pending.ownerId(), pending.connectionId(), current.revision()) != 1) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    mapper.clearOAuth(pending.ownerId(), pending.connectionId());
    McpOAuthStateValue state =
        McpOAuthStateValue.builder()
            .sessionDigest(pending.sessionDigest())
            .revision(pending.revision())
            .issuer(pending.issuer())
            .tokenEndpoint(pending.tokenEndpoint())
            .verifierCiphertext(pending.verifierCiphertext())
            .expiresAt(pending.expiresAt())
            .consumedAt(null)
            .build();
    String stateJson = JsonUtils.toJson(state);
    mapper.createOAuth(pending.ownerId(), pending.connectionId(), pending.stateHash(), stateJson);
  }

  @Transactional
  public McpOAuthPending consume(String stateHash) {
    OAuthConsumedRow row = mapper.consumeOAuth(stateHash);
    if (row == null) {
      return null;
    }
    McpOAuthStateValue state = JsonUtils.fromJson(row.stateJson(), McpOAuthStateValue.class);
    return McpOAuthPending.builder()
        .stateHash(row.stateHash())
        .ownerId(row.ownerId())
        .connectionId(row.connectionId())
        .sessionDigest(state.sessionDigest())
        .revision(state.revision())
        .issuer(state.issuer())
        .tokenEndpoint(state.tokenEndpoint())
        .verifierCiphertext(state.verifierCiphertext())
        .expiresAt(state.expiresAt())
        .build();
  }

  @Transactional
  public void complete(McpOAuthPending pending, McpOAuthTokens tokens) {
    if (mapper.finishOAuth(pending, tokens) != 1) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    mapper.removeOAuthAttempt(pending.stateHash());
  }

  public void release(McpOAuthPending pending) {
    mapper.removeOAuthAttempt(pending.stateHash());
  }

  @Override
  @Transactional
  public boolean claimRefresh(McpConnectionData connection, String nonce) {
    return mapper.claimRefresh(connection.ownerId(), connection.id(), connection.revision(), nonce)
        == 1;
  }

  @Override
  @Transactional
  public void completeRefresh(McpConnectionData connection, String nonce, McpOAuthTokens tokens) {
    if (mapper.finishRefresh(
            connection.ownerId(), connection.id(), connection.revision(), nonce, tokens)
        != 1) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
  }

  @Override
  @Transactional
  public void releaseRefresh(McpConnectionData connection, String nonce, boolean invalid) {
    mapper.releaseRefresh(
        connection.ownerId(), connection.id(), connection.revision(), nonce, invalid);
  }
}
