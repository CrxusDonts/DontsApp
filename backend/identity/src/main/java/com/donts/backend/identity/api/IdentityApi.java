package com.donts.backend.identity.api;

import com.fasterxml.jackson.annotation.JsonInclude;
import java.time.Instant;
import java.util.Optional;

public interface IdentityApi {
  LoginResult login(String email, String password, String remoteAddress);

  UserView currentUser();

  default UserView updateProfile(ProfileUpdate update) {
    throw new UnsupportedOperationException("Profile updates are not configured");
  }

  default void changePassword(String currentPassword, String newPassword, String remoteAddress) {
    throw new UnsupportedOperationException("Password updates are not configured");
  }

  void logout();

  UserView initialize(String email, String password);

  /**
   * 在当前会话剩余有效期低于滑动续期阈值时延长过期时间，返回新的失效时刻；未触发续期时返回空。
   */
  default Optional<Instant> renewCurrentSessionIfNeeded() {
    return Optional.empty();
  }

  /**
   * 判断指定私有附件是否仍被该账号的个人资料头像引用。
   *
   * @param ownerId 可信账号标识
   * @param assetId 私有附件标识
   * @return 仍作为头像引用时返回 {@code true}
   */
  default boolean isAvatarAssetReferenced(String ownerId, String assetId) {
    return false;
  }

  /**
   * 个人资料局部更新命令，明确区分字段省略与显式 {@code null} 清空。
   *
   * @param displayNamePresent 是否传入 {@code displayName}
   * @param displayName 新的工作区用户名（可空）
   * @param avatarAssetIdPresent 是否传入 {@code avatarAssetId}
   * @param avatarAssetId 新的头像私有附件标识（可空）
   */
  record ProfileUpdate(
      boolean displayNamePresent,
      String displayName,
      boolean avatarAssetIdPresent,
      String avatarAssetId) {}

  /**
   * 可公开的账号信息。
   *
   * @param id 账号标识
   * @param email 登录邮箱
   * @param displayName 可选工作区用户名（未设置显式 {@code null}）
   * @param avatarAssetId 可选工作区头像附件标识（未设置显式 {@code null}）
   * @param createdAt 账号创建时间
   */
  record UserView(
      String id,
      String email,
      @JsonInclude(JsonInclude.Include.ALWAYS) String displayName,
      @JsonInclude(JsonInclude.Include.ALWAYS) String avatarAssetId,
      Instant createdAt) {
    /** 兼容仅含核心身份字段的测试构造。 */
    public UserView(String id, String email) {
      this(id, email, null, null, null);
    }
  }

  /**
   * 登录结果；令牌通过响应返回给调用方。
   *
   * @param token 不透明会话凭据
   * @param tokenType 提交凭据所需的认证方案
   * @param expiresAt 本次凭据过期时间
   * @param user 当前账号的公开信息
   */
  record LoginResult(String token, String tokenType, Instant expiresAt, UserView user) {
    /**
     * 业务接口统一使用的不透明 Bearer 认证方案标识。
     */
    public static final String BEARER_TOKEN_TYPE = "Bearer";

    /**
     * 使用默认 Bearer 认证方案构造登录凭据结果。
     *
     * @param token 不透明会话凭据
     * @param expiresAt 凭据失效时间
     * @param user 当前账号公开信息
     * @return 标准 Bearer 登录结果
     */
    public static LoginResult bearer(String token, Instant expiresAt, UserView user) {
      return new LoginResult(token, BEARER_TOKEN_TYPE, expiresAt, user);
    }

    @Override
    public String toString() {
      return "LoginResult[token=REDACTED, tokenType=" + tokenType + ", user=" + user + "]";
    }
  }
}
