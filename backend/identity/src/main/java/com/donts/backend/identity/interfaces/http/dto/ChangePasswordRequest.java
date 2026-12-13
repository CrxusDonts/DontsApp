package com.donts.backend.identity.interfaces.http.dto;

/**
 * 修改密码请求体；两个原始密码字段均严格脱敏，禁止进入日志或诊断输出。
 *
 * @param currentPassword 当前登录密码
 * @param newPassword 新密码
 */
public record ChangePasswordRequest(String currentPassword, String newPassword) {
  @Override
  public String toString() {
    return "ChangePasswordRequest[currentPassword=REDACTED, newPassword=REDACTED]";
  }
}
