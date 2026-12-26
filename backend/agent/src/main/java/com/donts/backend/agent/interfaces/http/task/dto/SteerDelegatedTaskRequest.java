package com.donts.backend.agent.interfaces.http.task.dto;

/**
 * @param operationId 追加指令的 UUID 幂等键
 * @param content 只发给该后台分工的用户指令，最多 4096 个码点
 */
public record SteerDelegatedTaskRequest(String operationId, String content) {
  @Override
  public String toString() {
    return "SteerDelegatedTaskRequest[redacted]";
  }
}
