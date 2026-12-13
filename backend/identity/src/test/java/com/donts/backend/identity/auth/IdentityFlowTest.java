package com.donts.backend.identity.auth;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.*;

import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.identity.api.IdentityApi.ProfileUpdate;
import com.donts.backend.identity.api.IdentityApi.UserView;
import com.donts.backend.identity.api.OwnerLockApi;
import com.donts.backend.identity.api.ProfileAvatarVerifier;
import com.donts.backend.identity.application.IdentityService;
import com.donts.backend.identity.application.device.DeviceAuthorizationService;
import com.donts.backend.identity.application.port.LoginThrottle;
import com.donts.backend.identity.application.port.SessionGateway;
import com.donts.backend.identity.domain.model.Account;
import com.donts.backend.identity.domain.repository.AccountRepository;
import com.donts.backend.identity.interfaces.http.dto.LoginRequest;
import java.time.Clock;
import java.time.Instant;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.beans.factory.support.StaticListableBeanFactory;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.crypto.password.PasswordEncoder;

class IdentityFlowTest {
  /**
   * 模拟账号读写。
   */
  private final AccountRepository accounts = mock(AccountRepository.class);

  /**
   * 模拟会话，快速测试无需连接 Redis。
   */
  private final SessionGateway sessions = mock(SessionGateway.class);

  /**
   * 模拟登录限流。
   */
  private final LoginThrottle throttle = mock(LoginThrottle.class);

  /**
   * 测试使用真实 BCrypt 算法，降低成本参数以加快本地回归。
   */
  private final PasswordEncoder encoder = new BCryptPasswordEncoder(4);

  /**
   * 模拟设备撤销；数据库和 Redis 的协作另有集成测试。
   */
  private final DeviceAuthorizationService devices = mock(DeviceAuthorizationService.class);

  /**
   * 模拟账号级咨询锁。
   */
  private final OwnerLockApi ownerLocks = mock(OwnerLockApi.class);

  /**
   * 模拟头像归属与安全图片校验 SPI。
   */
  private final ProfileAvatarVerifier avatarVerifier = mock(ProfileAvatarVerifier.class);

  /**
   * 默认提供头像校验 Bean 的 Spring ObjectProvider。
   */
  private final ObjectProvider<ProfileAvatarVerifier> avatarProvider = providerOf(avatarVerifier);

  /**
   * 被测认证服务。
   */
  private final IdentityService service =
      new IdentityService(
          accounts,
          sessions,
          throttle,
          encoder,
          Clock.systemUTC(),
          devices,
          ownerLocks,
          avatarProvider);

  @Test
  void loginRequestPreservesItsWireFieldsAndHidesThePasswordInDiagnostics() {
    String json = "{\"email\":\"alice@example.test\",\"password\":\"test-only-login-secret\"}";
    LoginRequest request = JsonUtils.fromJson(json, LoginRequest.class);
    assertThat(JsonUtils.toJson(request)).isEqualTo(json);
    assertThat(request.toString()).contains("REDACTED").doesNotContain(request.password());
  }

  @Test
  void authenticatesNormalizedEmailAndIssuesServerSession() {
    Account account =
        new Account("alice-id", "alice@example.test", encoder.encode("a-long-test-password"));
    when(accounts.findByEmail("alice@example.test")).thenReturn(Optional.of(account));
    when(sessions.login("alice-id")).thenReturn("opaque-token");
    assertThat(service.login(" ALICE@EXAMPLE.TEST ", "a-long-test-password", "127.0.0.1").token())
        .isEqualTo("opaque-token");
  }

  @Test
  void initializesAndAuthenticatesStandardEmailVariants() {
    String password = "test-only-email-password";
    for (String rawEmail :
        new String[] {" Owner@Example.Test ", "a@b.co", "a+b@example.test", "u@sub.xn--p1ai"}) {
      String normalized = rawEmail.strip().toLowerCase(java.util.Locale.ROOT);
      var user = service.initialize(rawEmail, password);
      assertThat(user.email()).isEqualTo(normalized);
      var inserted = ArgumentCaptor.forClass(Account.class);
      verify(accounts, atLeastOnce()).insert(inserted.capture());
      Account account = inserted.getValue();
      assertThat(account.email()).isEqualTo(normalized);
      assertThat(encoder.matches(password, account.passwordHash())).isTrue();
      when(accounts.findByEmail(normalized)).thenReturn(Optional.of(account));
      when(sessions.login(account.id())).thenReturn("token-" + normalized);
      assertThat(
              service
                  .login(rawEmail.toUpperCase(java.util.Locale.ROOT), password, "127.0.0.1")
                  .token())
          .isEqualTo("token-" + normalized);
      assertThatThrownBy(() -> service.initialize(normalized, password))
          .isInstanceOfSatisfying(
              BusinessException.class,
              error -> assertThat(error.getCode()).isEqualTo(ErrorCode.ACCOUNT_EXISTS));
    }
  }

  @Test
  void rejectsMalformedEmailsBeforeThrottleOrAccountLookupAndChecksPasswordRules() {
    String maxLocal = "a".repeat(64);
    String maxDomain = "b".repeat(63) + "." + "c".repeat(63) + "." + "d".repeat(57) + ".com";
    assertThat(maxLocal.length() + 1 + maxDomain.length()).isEqualTo(254);
    var validBoundary = service.initialize(maxLocal + "@" + maxDomain, "test-only-email-password");
    assertThat(validBoundary.email()).hasSize(254);

    for (String malformed :
        new String[] {
          null,
          "",
          "   ",
          "plainuser",
          "@owner.test",
          "owner@",
          "a@@example.test",
          "a@b@example.test",
          ".a@example.test",
          "a.@example.test",
          "a..b@example.test",
          "a@localhost",
          "a@.example.test",
          "a@example.test.",
          "a@ex..test",
          "a@-example.test",
          "a@example-.test",
          "a@example.123",
          "a@example.t",
          "a b@example.test",
          "üser@example.test",
          "a\n@example.test",
          "a".repeat(65) + "@example.test",
          "a@" + "b".repeat(64) + ".test",
          "a@"
              + "b".repeat(63)
              + "."
              + "c".repeat(63)
              + "."
              + "d".repeat(63)
              + "."
              + "e".repeat(62)
              + ".com",
        }) {
      assertThatThrownBy(() -> service.initialize(malformed, "test-only-email-password"))
          .as("initialize should reject %s", malformed)
          .isInstanceOfSatisfying(
              BusinessException.class,
              error -> assertThat(error.getCode()).isEqualTo(ErrorCode.INVALID_INPUT));
      assertThatThrownBy(() -> service.login(malformed, "test-only-email-password", "127.0.0.1"))
          .as("login should reject %s", malformed)
          .isInstanceOfSatisfying(
              BusinessException.class,
              error -> assertThat(error.getCode()).isEqualTo(ErrorCode.INVALID_INPUT));
    }
    verify(throttle, never()).check(any(), any());
    assertThatThrownBy(() -> service.initialize("owner@example.test", "short-test"))
        .isInstanceOfSatisfying(
            BusinessException.class,
            error -> assertThat(error.getCode()).isEqualTo(ErrorCode.INVALID_INPUT));
  }

  @Test
  void wrongPasswordNeverCreatesSession() {
    assertThat(ErrorCode.INVALID_CREDENTIALS.getDesc()).isEqualTo("邮箱或密码错误");
    when(accounts.findByEmail("alice@example.test"))
        .thenReturn(
            Optional.of(
                new Account(
                    "alice-id", "alice@example.test", encoder.encode("a-long-test-password"))));
    assertThatThrownBy(() -> service.login("alice@example.test", "wrong-password", "127.0.0.1"))
        .isInstanceOfSatisfying(
            BusinessException.class,
            error -> assertThat(error.getCode()).isEqualTo(ErrorCode.INVALID_CREDENTIALS));
    verify(sessions, never()).login(anyString());
  }

  @Test
  void unknownAccountUsesSamePublicCredentialError() {
    when(accounts.findByEmail("nobody@example.test")).thenReturn(Optional.empty());
    assertThatThrownBy(
            () -> service.login("nobody@example.test", "a-long-test-password", "127.0.0.1"))
        .isInstanceOfSatisfying(
            BusinessException.class,
            error -> assertThat(error.getCode()).isEqualTo(ErrorCode.INVALID_CREDENTIALS));
    verify(sessions, never()).login(anyString());
  }

  @Test
  void initialAccountNeverOverwritesExistingCredentials() {
    when(accounts.findByEmail("alice@example.test"))
        .thenReturn(Optional.of(new Account("a", "alice@example.test", "hash")));
    assertThatThrownBy(() -> service.initialize("alice@example.test", "a-long-test-password"))
        .isInstanceOfSatisfying(
            BusinessException.class,
            error -> assertThat(error.getCode()).isEqualTo(ErrorCode.ACCOUNT_EXISTS));
    verify(accounts, never()).insert(any());
  }

  @Test
  void slidingRenewalExtendsWebSessionOnlyBelowThreshold() {
    Instant now = Instant.parse("2026-11-21T00:00:00Z");
    IdentityService fixedService =
        new IdentityService(
            accounts,
            sessions,
            throttle,
            encoder,
            Clock.fixed(now, ZoneOffset.UTC),
            devices,
            ownerLocks,
            avatarProvider);

    when(sessions.remainingSeconds()).thenReturn(IdentityService.RENEW_THRESHOLD_SECONDS + 1);
    assertThat(fixedService.renewCurrentSessionIfNeeded()).isEmpty();
    verify(sessions, never()).renewCurrent(anyLong());

    when(sessions.remainingSeconds()).thenReturn(IdentityService.RENEW_THRESHOLD_SECONDS);
    when(sessions.currentDeviceId()).thenReturn(null);
    when(sessions.renewCurrent(IdentityService.SESSION_TIMEOUT_SECONDS)).thenReturn(true);
    Optional<Instant> renewed = fixedService.renewCurrentSessionIfNeeded();
    assertThat(renewed).contains(now.plusSeconds(IdentityService.SESSION_TIMEOUT_SECONDS));
    verify(sessions).renewCurrent(IdentityService.SESSION_TIMEOUT_SECONDS);
  }

  @Test
  void slidingRenewalExtendsActiveDeviceSessionAndSkipsRevokedDevice() {
    Instant now = Instant.parse("2026-11-21T00:00:00Z");
    Instant expectedExpiry = now.plusSeconds(IdentityService.SESSION_TIMEOUT_SECONDS);
    IdentityService fixedService =
        new IdentityService(
            accounts,
            sessions,
            throttle,
            encoder,
            Clock.fixed(now, ZoneOffset.UTC),
            devices,
            ownerLocks,
            avatarProvider);

    when(sessions.remainingSeconds()).thenReturn(600L);
    when(sessions.currentUserId()).thenReturn("owner");
    when(sessions.currentDeviceId()).thenReturn("dev-1");
    when(devices.extendSessionExpiry("owner", "dev-1", expectedExpiry))
        .thenReturn(Optional.of(expectedExpiry));
    when(sessions.renewCurrent(IdentityService.SESSION_TIMEOUT_SECONDS)).thenReturn(true);

    assertThat(fixedService.renewCurrentSessionIfNeeded()).contains(expectedExpiry);
    verify(sessions).renewCurrent(IdentityService.SESSION_TIMEOUT_SECONDS);

    clearInvocations(sessions);
    when(sessions.remainingSeconds()).thenReturn(600L);
    when(sessions.currentDeviceId()).thenReturn("dev-revoked");
    when(devices.extendSessionExpiry("owner", "dev-revoked", expectedExpiry))
        .thenReturn(Optional.empty());

    assertThat(fixedService.renewCurrentSessionIfNeeded()).isEmpty();
    verify(sessions, never()).renewCurrent(anyLong());
  }

  @Test
  void slidingRenewalSkipsPttlInsideShortWindowAndResumesAtThreshold() {
    AtomicReference<Instant> current = new AtomicReference<>(Instant.parse("2026-11-21T00:00:00Z"));
    Clock mutableClock = mutableClock(current);
    IdentityService timedService =
        new IdentityService(
            accounts,
            sessions,
            throttle,
            encoder,
            mutableClock,
            devices,
            ownerLocks,
            avatarProvider);

    when(sessions.currentTokenDigest()).thenReturn("token-digest-1");
    when(sessions.remainingSeconds()).thenReturn(IdentityService.RENEW_THRESHOLD_SECONDS + 3600);
    assertThat(timedService.renewCurrentSessionIfNeeded()).isEmpty();
    verify(sessions, times(1)).remainingSeconds();

    // 10 分钟窗口内跳过 Redis PTTL 探活。
    current.set(current.get().plusSeconds(IdentityService.MAX_RENEW_CHECK_SKIP_SECONDS - 1));
    assertThat(timedService.renewCurrentSessionIfNeeded()).isEmpty();
    verify(sessions, times(1)).remainingSeconds();

    // 到达窗口后重新探活；距离阈值仅剩 120 秒时，下次跳过窗口不得超过 120 秒。
    current.set(current.get().plusSeconds(1));
    when(sessions.remainingSeconds()).thenReturn(IdentityService.RENEW_THRESHOLD_SECONDS + 120);
    assertThat(timedService.renewCurrentSessionIfNeeded()).isEmpty();
    verify(sessions, times(2)).remainingSeconds();

    current.set(current.get().plusSeconds(119));
    assertThat(timedService.renewCurrentSessionIfNeeded()).isEmpty();
    verify(sessions, times(2)).remainingSeconds();

    // 到达续期阈值后立即触发 30 天滑动续期，并清除节流项。
    current.set(current.get().plusSeconds(1));
    when(sessions.remainingSeconds()).thenReturn(IdentityService.RENEW_THRESHOLD_SECONDS);
    when(sessions.currentDeviceId()).thenReturn(null);
    when(sessions.renewCurrent(IdentityService.SESSION_TIMEOUT_SECONDS)).thenReturn(true);
    Optional<Instant> renewed = timedService.renewCurrentSessionIfNeeded();
    assertThat(renewed)
        .contains(current.get().plusSeconds(IdentityService.SESSION_TIMEOUT_SECONDS));
    verify(sessions, times(3)).remainingSeconds();
    verify(sessions).renewCurrent(IdentityService.SESSION_TIMEOUT_SECONDS);

    // 续期后已清除节流项，下一次调用再次读取真实 TTL。
    when(sessions.remainingSeconds()).thenReturn(IdentityService.SESSION_TIMEOUT_SECONDS);
    assertThat(timedService.renewCurrentSessionIfNeeded()).isEmpty();
    verify(sessions, times(4)).remainingSeconds();
  }

  @Test
  void logoutClearsRenewalCheckCacheAndRequestCacheForWebAndDeviceSessions() {
    Instant now = Instant.parse("2026-11-21T00:00:00Z");
    IdentityService fixedService =
        new IdentityService(
            accounts,
            sessions,
            throttle,
            encoder,
            Clock.fixed(now, ZoneOffset.UTC),
            devices,
            ownerLocks,
            avatarProvider);

    when(sessions.currentTokenDigest()).thenReturn("web-digest");
    when(sessions.remainingSeconds()).thenReturn(IdentityService.RENEW_THRESHOLD_SECONDS + 3600);
    assertThat(fixedService.renewCurrentSessionIfNeeded()).isEmpty();
    verify(sessions, times(1)).remainingSeconds();

    when(sessions.currentDeviceId()).thenReturn(null);
    fixedService.logout();
    verify(sessions).logout();
    verify(sessions).clearCurrentRequestCache();

    // 登出清除了续期节流表，后续调用不会命中旧缓存。
    assertThat(fixedService.renewCurrentSessionIfNeeded()).isEmpty();
    verify(sessions, times(2)).remainingSeconds();

    when(sessions.currentTokenDigest()).thenReturn("device-digest");
    when(sessions.currentUserId()).thenReturn("owner");
    when(sessions.currentDeviceId()).thenReturn("dev-1");
    assertThat(fixedService.renewCurrentSessionIfNeeded()).isEmpty();
    verify(sessions, times(3)).remainingSeconds();

    fixedService.logout();
    verify(devices).revoke("owner", "dev-1");
    verify(sessions, times(2)).clearCurrentRequestCache();

    assertThat(fixedService.renewCurrentSessionIfNeeded()).isEmpty();
    verify(sessions, times(4)).remainingSeconds();
  }

  @Test
  void slidingRenewalDeduplicatesPerTokenDigestWithinCooldownAndTreatsStaleSessionAsUnrenewed() {
    AtomicReference<Instant> current = new AtomicReference<>(Instant.parse("2026-11-21T00:00:00Z"));
    Clock mutableClock = mutableClock(current);
    IdentityService timedService =
        new IdentityService(
            accounts,
            sessions,
            throttle,
            encoder,
            mutableClock,
            devices,
            ownerLocks,
            avatarProvider);

    when(sessions.currentTokenDigest()).thenReturn("digest-cooldown");
    when(sessions.remainingSeconds()).thenReturn(IdentityService.RENEW_THRESHOLD_SECONDS);
    when(sessions.currentDeviceId()).thenReturn(null);
    when(sessions.renewCurrent(IdentityService.SESSION_TIMEOUT_SECONDS)).thenReturn(true);

    // 冷却窗口内同令牌重复续期应去重：仅执行一次 renewCurrent。
    assertThat(timedService.renewCurrentSessionIfNeeded())
        .contains(current.get().plusSeconds(IdentityService.SESSION_TIMEOUT_SECONDS));
    current.set(current.get().plusSeconds(IdentityService.RENEW_COOLDOWN_SECONDS - 1));
    assertThat(timedService.renewCurrentSessionIfNeeded()).isEmpty();
    verify(sessions, times(1)).renewCurrent(IdentityService.SESSION_TIMEOUT_SECONDS);

    // 超过冷却窗口后再次续期，若会话在并发竞态中已失效返回 false，则返回 empty 且不锁死重试。
    current.set(current.get().plusSeconds(1));
    when(sessions.renewCurrent(IdentityService.SESSION_TIMEOUT_SECONDS)).thenReturn(false);
    assertThat(timedService.renewCurrentSessionIfNeeded()).isEmpty();
    verify(sessions, times(2)).renewCurrent(IdentityService.SESSION_TIMEOUT_SECONDS);

    when(sessions.renewCurrent(IdentityService.SESSION_TIMEOUT_SECONDS)).thenReturn(true);
    assertThat(timedService.renewCurrentSessionIfNeeded())
        .contains(current.get().plusSeconds(IdentityService.SESSION_TIMEOUT_SECONDS));
    verify(sessions, times(3)).renewCurrent(IdentityService.SESSION_TIMEOUT_SECONDS);
  }

  @Test
  void updateProfileHandlesPartialUpdatesValidationClearingAndMissingAvatarService() {
    Instant createdAt = Instant.parse("2026-11-01T08:00:00Z");
    String avatarId = "11111111-1111-4111-8111-111111111111";
    Account existing =
        new Account("alice-id", "alice@example.test", "hash", "旧用户名", avatarId, createdAt);
    when(sessions.currentUserId()).thenReturn("alice-id");
    when(ownerLocks.lockOwner("identity.account", "alice-id")).thenReturn(true);
    when(accounts.findById("alice-id")).thenReturn(Optional.of(existing));
    when(accounts.updateProfile(eq("alice-id"), any(), any())).thenReturn(true);

    // 1. 空更新被拒绝
    assertThatThrownBy(() -> service.updateProfile(new ProfileUpdate(false, null, false, null)))
        .isInstanceOfSatisfying(
            BusinessException.class,
            e -> assertThat(e.getCode()).isEqualTo(ErrorCode.INVALID_INPUT));

    // 2. 仅更新昵称（保留原头像），并自动修剪首尾空白、允许恰好 50 个 Unicode 码点（含 emoji）
    String fiftyEmoji = "😀".repeat(50);
    UserView updatedName =
        service.updateProfile(new ProfileUpdate(true, "  " + fiftyEmoji + "  ", false, null));
    assertThat(updatedName.displayName()).isEqualTo(fiftyEmoji);
    assertThat(updatedName.avatarAssetId()).isEqualTo(avatarId);
    assertThat(updatedName.createdAt()).isEqualTo(createdAt);
    verify(accounts).updateProfile("alice-id", fiftyEmoji, avatarId);

    // 3. 超过 50 码点、控制字符、U+0000、孤立 surrogate 均拒绝
    for (String bad : List.of("a".repeat(51), "bad\nname", "bad\u0000name", "bad\uD800name")) {
      assertThatThrownBy(() -> service.updateProfile(new ProfileUpdate(true, bad, false, null)))
          .isInstanceOfSatisfying(
              BusinessException.class,
              e -> assertThat(e.getCode()).isEqualTo(ErrorCode.INVALID_INPUT));
    }

    // 4. 空白字符串规范化为 null 清空昵称，显式 null 清空头像（保留原昵称）
    UserView clearedName = service.updateProfile(new ProfileUpdate(true, "   ", false, null));
    assertThat(clearedName.displayName()).isNull();
    assertThat(clearedName.avatarAssetId()).isEqualTo(avatarId);

    UserView clearedAvatar = service.updateProfile(new ProfileUpdate(false, null, true, null));
    assertThat(clearedAvatar.displayName()).isEqualTo("旧用户名");
    assertThat(clearedAvatar.avatarAssetId()).isNull();

    // 5. 空白非 null avatarAssetId 拒绝 400；合法非 null 调用 SPI 校验
    assertThatThrownBy(() -> service.updateProfile(new ProfileUpdate(false, null, true, "  ")))
        .isInstanceOfSatisfying(
            BusinessException.class,
            e -> assertThat(e.getCode()).isEqualTo(ErrorCode.INVALID_INPUT));
    String nextAvatar = "22222222-2222-4222-8222-222222222222";
    UserView updatedAvatar =
        service.updateProfile(new ProfileUpdate(false, null, true, nextAvatar));
    verify(avatarVerifier).verifyOwnedImage("alice-id", nextAvatar);
    assertThat(updatedAvatar.avatarAssetId()).isEqualTo(nextAvatar);

    // 6. 未注册头像校验 SPI Bean 时，设置非空头像返回 503，但改昵称与清空头像仍正常
    IdentityService withoutAsset =
        new IdentityService(
            accounts,
            sessions,
            throttle,
            encoder,
            Clock.systemUTC(),
            devices,
            ownerLocks,
            new StaticListableBeanFactory().getBeanProvider(ProfileAvatarVerifier.class));
    assertThatThrownBy(
            () -> withoutAsset.updateProfile(new ProfileUpdate(false, null, true, nextAvatar)))
        .isInstanceOfSatisfying(
            BusinessException.class,
            e -> assertThat(e.getCode()).isEqualTo(ErrorCode.DEPENDENCY_UNAVAILABLE));
    assertThat(
            withoutAsset.updateProfile(new ProfileUpdate(true, "无附件昵称", true, null)).displayName())
        .isEqualTo("无附件昵称");
  }

  @Test
  void changePasswordValidatesCredentialsRulesThrottleAndRevokesOtherSessions() {
    Instant now = Instant.parse("2026-11-22T09:30:00Z");
    IdentityService fixedService =
        new IdentityService(
            accounts,
            sessions,
            throttle,
            encoder,
            Clock.fixed(now, ZoneOffset.UTC),
            devices,
            ownerLocks,
            avatarProvider);
    Account account =
        new Account(
            "alice-id", "alice@example.test", encoder.encode("current-valid-password-2026"));
    when(sessions.currentUserId()).thenReturn("alice-id");
    when(sessions.currentDeviceId()).thenReturn("dev-current");
    when(ownerLocks.lockOwner("identity.device", "alice-id")).thenReturn(true);
    when(accounts.findById("alice-id")).thenReturn(Optional.of(account));
    when(accounts.updatePasswordHash(eq("alice-id"), anyString())).thenReturn(true);
    when(sessions.logoutOtherSessions("alice-id")).thenReturn(List.of("other-digest-1"));

    // 先触发续期缓存填充，改密后需清掉被吊销会话的缓存
    when(sessions.currentTokenDigest()).thenReturn("other-digest-1");
    when(sessions.remainingSeconds()).thenReturn(IdentityService.RENEW_THRESHOLD_SECONDS + 3600);
    fixedService.renewCurrentSessionIfNeeded();

    // 错误当前密码 -> 401 invalid_credentials，不修改密码、不撤销任何会话
    assertThatThrownBy(
            () ->
                fixedService.changePassword(
                    "wrong-current-password", "new-valid-password-2026", "127.0.0.1"))
        .isInstanceOfSatisfying(
            BusinessException.class,
            e -> assertThat(e.getCode()).isEqualTo(ErrorCode.INVALID_CREDENTIALS));
    verify(accounts, never()).updatePasswordHash(anyString(), anyString());
    verify(sessions, never()).logoutOtherSessions(anyString());

    // 新密码非法（过短 / 超 72 UTF-8 字节 / 与当前密码相同）-> 400 invalid_input
    for (String badNew : List.of("too-short", "汉".repeat(25), "current-valid-password-2026")) {
      assertThatThrownBy(
              () -> fixedService.changePassword("current-valid-password-2026", badNew, "127.0.0.1"))
          .isInstanceOfSatisfying(
              BusinessException.class,
              e -> assertThat(e.getCode()).isEqualTo(ErrorCode.INVALID_INPUT));
    }

    // 正常改密 -> 校验限流、锁、更新 hash、撤销除当前设备外的设备会话与其余全部会话
    fixedService.changePassword(
        "current-valid-password-2026", "next-strong-password-2026", "203.0.113.5");
    verify(throttle, atLeastOnce()).checkPasswordChange("alice-id", "203.0.113.5");
    verify(ownerLocks, atLeastOnce()).lockOwner("identity.device", "alice-id");
    ArgumentCaptor<String> hashCaptor = ArgumentCaptor.forClass(String.class);
    verify(accounts).updatePasswordHash(eq("alice-id"), hashCaptor.capture());
    assertThat(encoder.matches("next-strong-password-2026", hashCaptor.getValue())).isTrue();
    verify(devices).revokeOtherActiveSessionsOnPasswordChange("alice-id", "dev-current", now);
    verify(sessions).logoutOtherSessions("alice-id");

    // 限流超限返 429
    doThrow(new BusinessException(ErrorCode.RATE_LIMITED))
        .when(throttle)
        .checkPasswordChange("alice-id", "203.0.113.9");
    assertThatThrownBy(
            () ->
                fixedService.changePassword(
                    "next-strong-password-2026", "third-strong-password-2026", "203.0.113.9"))
        .isInstanceOfSatisfying(
            BusinessException.class,
            e -> assertThat(e.getCode()).isEqualTo(ErrorCode.RATE_LIMITED));
  }

  private static ObjectProvider<ProfileAvatarVerifier> providerOf(ProfileAvatarVerifier verifier) {
    StaticListableBeanFactory factory = new StaticListableBeanFactory();
    factory.addBean("avatarVerifier", verifier);
    return factory.getBeanProvider(ProfileAvatarVerifier.class);
  }

  private static Clock mutableClock(AtomicReference<Instant> current) {
    return new Clock() {
      @Override
      public ZoneId getZone() {
        return ZoneOffset.UTC;
      }

      @Override
      public Clock withZone(ZoneId zone) {
        return this;
      }

      @Override
      public Instant instant() {
        return current.get();
      }
    };
  }
}
