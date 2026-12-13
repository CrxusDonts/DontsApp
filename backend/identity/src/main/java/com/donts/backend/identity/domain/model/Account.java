package com.donts.backend.identity.domain.model;

import java.time.Instant;

/**
 * 认证与个人资料需要的账号快照。
 *
 * @param id 服务端生成的账号标识
 * @param email 归一化后的唯一登录邮箱
 * @param passwordHash BCrypt 密码摘要，禁止输出至日志或响应
 * @param displayName 可选工作区用户名
 * @param avatarAssetId 可选私有头像附件标识
 * @param createdAt 账号创建时刻
 */
public record Account(
    String id,
    String email,
    String passwordHash,
    String displayName,
    String avatarAssetId,
    Instant createdAt) {
  /** 兼容测试与仅含认证字段构造的简化工厂。 */
  public Account(String id, String email, String passwordHash) {
    this(id, email, passwordHash, null, null, null);
  }

  @Override
  public String toString() {
    return "Account[id="
        + id
        + ", email="
        + email
        + ", displayName="
        + displayName
        + ", avatarAssetId="
        + avatarAssetId
        + ", createdAt="
        + createdAt
        + ", passwordHash=REDACTED]";
  }
}
