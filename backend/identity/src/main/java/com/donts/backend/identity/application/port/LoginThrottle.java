package com.donts.backend.identity.application.port;

/**
 * 登录与改密入口的共享限流边界。
 */
public interface LoginThrottle {
  void check(String email, String remoteAddress);

  default void checkPasswordChange(String accountId, String remoteAddress) {}
}
