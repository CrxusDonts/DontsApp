package com.donts.backend.identity.application;

import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.identity.api.IdentityApi;
import com.donts.backend.identity.api.OwnerLockApi;
import com.donts.backend.identity.api.ProfileAvatarVerifier;
import com.donts.backend.identity.application.device.DeviceAuthorizationService;
import com.donts.backend.identity.application.port.LoginThrottle;
import com.donts.backend.identity.application.port.SessionGateway;
import com.donts.backend.identity.domain.model.Account;
import com.donts.backend.identity.domain.repository.AccountRepository;
import com.google.common.base.Utf8;
import java.nio.charset.StandardCharsets;
import java.time.Clock;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.regex.Pattern;
import org.apache.commons.lang3.StringUtils;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
public class IdentityService implements IdentityApi {
  /**
   * 活跃会话滑动续期后重置的目标有效期（30 天，单位秒）。
   */
  public static final long SESSION_TIMEOUT_SECONDS = DeviceAuthorizationService.SESSION_SECONDS;

  /**
   * 剩余有效期低于该阈值（15 天，单位秒）时触发服务端滑动续期，避免每次请求频繁写存储。
   */
  public static final long RENEW_THRESHOLD_SECONDS = SESSION_TIMEOUT_SECONDS / 2;

  /**
   * 远未到续期阈值时，单次进程内跳过 Redis PTTL 探活的最长窗口（10 分钟，单位秒）；绝不缓存鉴权结果。
   */
  public static final long MAX_RENEW_CHECK_SKIP_SECONDS = 600L;

  /**
   * 进程内续期探活节流表的最大条目数，防止海量短期令牌撑爆内存。
   */
  private static final int MAX_RENEW_CHECK_CACHE_SIZE = 4096;

  /**
   * 同令牌触发实际续期后的进程内短冷却期（秒），防止并发请求重复写 PG 与 Redis。
   */
  public static final long RENEW_COOLDOWN_SECONDS = 30L;

  /**
   * 仅记录令牌摘要对应的下次 PTTL 检查时刻，不缓存鉴权结果；续期或登出时清除。
   */
  private final ConcurrentHashMap<String, Instant> renewCheckAfter = new ConcurrentHashMap<>();

  /**
   * 令牌摘要维度的短冷却去重表，保证同一令牌在并发请求进入续期窗口时最多仅执行一次续期。
   */
  private final ConcurrentHashMap<String, RenewalClaim> renewCooldownUntil =
      new ConcurrentHashMap<>();

  /**
   * 账号持久化访问边界。
   */
  private final AccountRepository accounts;

  /**
   * 会话创建、读取与撤销能力。
   */
  private final SessionGateway sessions;

  /**
   * 共享登录速率限制，不依赖进程内计数。
   */
  private final LoginThrottle throttle;

  /**
   * 用于验证密码的摘要算法。
   */
  private final PasswordEncoder encoder;

  /**
   * 生成响应时间所用的可控业务时钟。
   */
  private final Clock clock;

  /**
   * 工作区用户名允许的最大 Unicode 码点数。
   */
  private static final int MAX_DISPLAY_NAME_CODE_POINTS = 50;

  /**
   * 邮箱标准化后允许的最短长度。
   */
  private static final int MIN_EMAIL_LENGTH = 3;

  /**
   * 邮箱标准化后允许的最大长度。
   */
  private static final int MAX_EMAIL_LENGTH = 254;

  /**
   * 邮箱本地部分允许的最大长度。
   */
  private static final int MAX_EMAIL_LOCAL_LENGTH = 64;

  /**
   * 邮箱域名部分与单个标签长度限制。
   */
  private static final int MIN_EMAIL_DOMAIN_LENGTH = 3;

  private static final int MAX_EMAIL_DOMAIN_LENGTH = 253;
  private static final int MAX_EMAIL_LABEL_LENGTH = 63;

  /**
   * 邮箱本地部分格式：首尾为 ASCII 小写字母或数字，中间允许 {@code . _ % + -}（连续 {@code ..} 单独拒绝）。
   */
  private static final Pattern EMAIL_LOCAL_PATTERN =
      Pattern.compile("^[a-z0-9](?:[a-z0-9._%+-]{0,62}[a-z0-9])?$");

  /**
   * 邮箱域名标签格式：首尾为 ASCII 小写字母或数字，中间允许连字符。
   */
  private static final Pattern EMAIL_LABEL_PATTERN =
      Pattern.compile("^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$");

  /**
   * 邮箱顶级域名格式：2..63 位字母或 {@code xn--} punycode 标签。
   */
  private static final Pattern EMAIL_TLD_ALPHA_PATTERN = Pattern.compile("^[a-z]{2,63}$");

  private static final Pattern EMAIL_TLD_PUNYCODE_PATTERN =
      Pattern.compile("^xn--[a-z0-9-]{1,59}[a-z0-9]$");

  /**
   * 账号资料更新使用的事务级咨询锁作用域。
   */
  private static final String ACCOUNT_LOCK_SCOPE = "identity.account";

  /**
   * 改密与设备会话发放共用的事务级咨询锁作用域，防止并发兑换新设备令牌。
   */
  private static final String DEVICE_LOCK_SCOPE = "identity.device";

  /**
   * 设备登出时撤销会话并记录撤销状态。
   */
  private final DeviceAuthorizationService devices;

  /**
   * 账号级事务咨询锁，串行化资料更新、改密与设备会话发放。
   */
  private final OwnerLockApi ownerLocks;

  /**
   * 可选头像附件校验 SPI；未启用附件服务时为 empty。
   */
  private final ObjectProvider<ProfileAvatarVerifier> avatarVerifierProvider;

  /**
   * 未知账号也执行相同成本的摘要验证，降低账号枚举的时序差异。
   */
  private final String dummyHash;

  public IdentityService(
      AccountRepository accounts,
      SessionGateway sessions,
      LoginThrottle throttle,
      PasswordEncoder encoder,
      Clock clock,
      DeviceAuthorizationService devices,
      OwnerLockApi ownerLocks,
      ObjectProvider<ProfileAvatarVerifier> avatarVerifierProvider) {
    this.accounts = accounts;
    this.sessions = sessions;
    this.throttle = throttle;
    this.encoder = encoder;
    this.clock = clock;
    this.devices = devices;
    this.ownerLocks = ownerLocks;
    this.avatarVerifierProvider = avatarVerifierProvider;
    this.dummyHash = encoder.encode(UUID.randomUUID().toString());
  }

  @Override
  public LoginResult login(String email, String password, String remoteAddress) {
    // 1. 归一化登录邮箱并执行共享限流，拒绝非法邮箱或超长输入，避免异常摘要开销。
    String normalized = normalizeEmail(email);
    throttle.check(normalized, remoteAddress);
    if (StringUtils.isEmpty(password) || Utf8.encodedLength(password) > 72) {
      throw new BusinessException(ErrorCode.INVALID_CREDENTIALS);
    }

    // 2. 对存在和不存在的账号都验证摘要；错误不暴露账号是否存在。
    Optional<Account> found = accounts.findByEmail(normalized);
    String passwordHash = found.map(Account::passwordHash).orElse(dummyHash);
    boolean matches = encoder.matches(password, passwordHash);
    if (found.isEmpty() || !matches) {
      throw new BusinessException(ErrorCode.INVALID_CREDENTIALS);
    }

    // 3. 摘要验证成功后才创建会话，令牌由 Sa-Token 生成并存入 Redis。
    Account account = found.orElseThrow();
    String token = sessions.login(account.id());
    Instant issuedAt = clock.instant();
    long remainingSeconds = sessions.remainingSeconds();
    Instant expiresAt = issuedAt.plusSeconds(remainingSeconds);
    UserView user = toUserView(account);
    return LoginResult.bearer(token, expiresAt, user);
  }

  @Override
  public UserView currentUser() {
    String userId = sessions.currentUserId();
    Account account =
        accounts
            .findById(userId)
            .orElseThrow(() -> new BusinessException(ErrorCode.UNAUTHENTICATED));
    return toUserView(account);
  }

  @Override
  @Transactional
  public UserView updateProfile(ProfileUpdate update) {
    if (update == null || (!update.displayNamePresent() && !update.avatarAssetIdPresent())) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    String userId = sessions.currentUserId();
    String normalizedDisplayName =
        update.displayNamePresent() ? normalizeDisplayName(update.displayName()) : null;
    if (update.avatarAssetIdPresent() && update.avatarAssetId() != null) {
      if (StringUtils.isBlank(update.avatarAssetId())) {
        throw new BusinessException(ErrorCode.INVALID_INPUT);
      }
      ProfileAvatarVerifier verifier = avatarVerifierProvider.getIfAvailable();
      if (verifier == null) {
        throw new BusinessException(ErrorCode.DEPENDENCY_UNAVAILABLE);
      }
      verifier.verifyOwnedImage(userId, update.avatarAssetId());
    }
    if (!ownerLocks.lockOwner(ACCOUNT_LOCK_SCOPE, userId)) {
      throw new BusinessException(ErrorCode.UNAUTHENTICATED);
    }
    Account current =
        accounts
            .findById(userId)
            .orElseThrow(() -> new BusinessException(ErrorCode.UNAUTHENTICATED));
    String nextDisplayName =
        update.displayNamePresent() ? normalizedDisplayName : current.displayName();
    String nextAvatarAssetId =
        update.avatarAssetIdPresent() ? update.avatarAssetId() : current.avatarAssetId();
    if (!accounts.updateProfile(userId, nextDisplayName, nextAvatarAssetId)) {
      throw new BusinessException(ErrorCode.UNAUTHENTICATED);
    }
    return new UserView(
        current.id(), current.email(), nextDisplayName, nextAvatarAssetId, current.createdAt());
  }

  @Override
  @Transactional(readOnly = true)
  public boolean isAvatarAssetReferenced(String ownerId, String assetId) {
    if (ownerId == null || assetId == null) {
      return false;
    }
    return accounts.isAvatarAssetReferenced(ownerId, assetId);
  }

  @Override
  @Transactional
  public void changePassword(String currentPassword, String newPassword, String remoteAddress) {
    if (currentPassword == null || newPassword == null) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    String userId = sessions.currentUserId();
    throttle.checkPasswordChange(userId, remoteAddress);
    if (!ownerLocks.lockOwner(DEVICE_LOCK_SCOPE, userId)) {
      throw new BusinessException(ErrorCode.UNAUTHENTICATED);
    }
    Account account =
        accounts
            .findById(userId)
            .orElseThrow(() -> new BusinessException(ErrorCode.UNAUTHENTICATED));
    if (StringUtils.isEmpty(currentPassword)
        || Utf8.encodedLength(currentPassword) > 72
        || !encoder.matches(currentPassword, account.passwordHash())) {
      throw new BusinessException(ErrorCode.INVALID_CREDENTIALS);
    }
    validateNewPassword(newPassword);
    if (newPassword.equals(currentPassword)) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    if (!accounts.updatePasswordHash(userId, encoder.encode(newPassword))) {
      throw new BusinessException(ErrorCode.UNAUTHENTICATED);
    }
    Instant now = clock.instant().truncatedTo(ChronoUnit.MICROS);
    devices.revokeOtherActiveSessionsOnPasswordChange(userId, sessions.currentDeviceId(), now);
    List<String> revokedDigests = sessions.logoutOtherSessions(userId);
    for (String digest : revokedDigests) {
      renewCheckAfter.remove(digest);
      renewCooldownUntil.remove(digest);
    }
  }

  @Override
  public void logout() {
    String tokenDigest = sessions.currentTokenDigest();
    try {
      String deviceId = sessions.currentDeviceId();
      if (deviceId == null) {
        sessions.logout();
      } else {
        // 从当前服务器会话取得设备绑定，不接受客户端自报设备或账号。
        devices.revoke(sessions.currentUserId(), deviceId);
      }
    } finally {
      if (tokenDigest != null) {
        renewCheckAfter.remove(tokenDigest);
        renewCooldownUntil.remove(tokenDigest);
      }
      sessions.clearCurrentRequestCache();
    }
  }

  @Override
  public Optional<Instant> renewCurrentSessionIfNeeded() {
    Instant now = clock.instant();
    String tokenDigest = sessions.currentTokenDigest();
    if (tokenDigest != null) {
      Instant nextCheckAt = renewCheckAfter.get(tokenDigest);
      if (nextCheckAt != null && now.isBefore(nextCheckAt)) {
        return Optional.empty();
      }
    }
    long remainingSeconds = sessions.remainingSeconds();
    if (remainingSeconds <= 0) {
      if (tokenDigest != null) {
        renewCheckAfter.remove(tokenDigest);
        renewCooldownUntil.remove(tokenDigest);
      }
      return Optional.empty();
    }
    if (remainingSeconds > RENEW_THRESHOLD_SECONDS) {
      if (tokenDigest != null) {
        long skipSeconds =
            Math.min(remainingSeconds - RENEW_THRESHOLD_SECONDS, MAX_RENEW_CHECK_SKIP_SECONDS);
        putRenewCheckAfter(tokenDigest, now.plusSeconds(skipSeconds), now);
      }
      return Optional.empty();
    }
    RenewalClaim claim = tokenDigest == null ? null : claimRenewalCooldown(tokenDigest, now);
    if (tokenDigest != null && claim == null) {
      return Optional.empty();
    }
    try {
      Instant newExpiresAt =
          now.truncatedTo(ChronoUnit.MICROS).plusSeconds(SESSION_TIMEOUT_SECONDS);
      String deviceId = sessions.currentDeviceId();
      if (deviceId != null) {
        Optional<Instant> extended =
            devices.extendSessionExpiry(sessions.currentUserId(), deviceId, newExpiresAt);
        if (extended.isEmpty()) {
          clearRenewalTrackingOnAbort(tokenDigest, claim);
          return Optional.empty();
        }
        newExpiresAt = extended.orElseThrow();
      }
      if (!sessions.renewCurrent(SESSION_TIMEOUT_SECONDS)) {
        clearRenewalTrackingOnAbort(tokenDigest, claim);
        return Optional.empty();
      }
      if (tokenDigest != null) {
        renewCheckAfter.remove(tokenDigest);
      }
      return Optional.of(newExpiresAt);
    } catch (RuntimeException error) {
      if (tokenDigest != null && claim != null) {
        renewCooldownUntil.remove(tokenDigest, claim);
      }
      throw error;
    }
  }

  private void clearRenewalTrackingOnAbort(String tokenDigest, RenewalClaim claim) {
    if (tokenDigest == null) {
      return;
    }
    renewCheckAfter.remove(tokenDigest);
    if (claim != null) {
      renewCooldownUntil.remove(tokenDigest, claim);
    }
  }

  private RenewalClaim claimRenewalCooldown(String tokenDigest, Instant now) {
    if (renewCooldownUntil.size() >= MAX_RENEW_CHECK_CACHE_SIZE
        && !renewCooldownUntil.containsKey(tokenDigest)) {
      renewCooldownUntil.entrySet().removeIf(entry -> !now.isBefore(entry.getValue().until()));
      if (renewCooldownUntil.size() >= MAX_RENEW_CHECK_CACHE_SIZE) {
        renewCooldownUntil.clear();
      }
    }
    Instant cooldownUntil = now.plusSeconds(RENEW_COOLDOWN_SECONDS);
    RenewalClaim candidate = new RenewalClaim(UUID.randomUUID().toString(), cooldownUntil);
    RenewalClaim[] acquired = new RenewalClaim[1];
    renewCooldownUntil.compute(
        tokenDigest,
        (key, existing) -> {
          if (existing != null && now.isBefore(existing.until())) {
            return existing;
          }
          acquired[0] = candidate;
          return candidate;
        });
    return acquired[0];
  }

  private record RenewalClaim(String attemptId, Instant until) {}

  private void putRenewCheckAfter(String tokenDigest, Instant nextCheckAt, Instant now) {
    if (renewCheckAfter.size() >= MAX_RENEW_CHECK_CACHE_SIZE
        && !renewCheckAfter.containsKey(tokenDigest)) {
      renewCheckAfter.entrySet().removeIf(entry -> !now.isBefore(entry.getValue()));
      if (renewCheckAfter.size() >= MAX_RENEW_CHECK_CACHE_SIZE) {
        renewCheckAfter.clear();
      }
    }
    renewCheckAfter.put(tokenDigest, nextCheckAt);
  }

  @Override
  @Transactional
  public UserView initialize(String email, String password) {
    // 本地维护入口只创建新账号，禁止覆盖已有摘要；数据库唯一约束处理并发初始化。
    String normalized = normalizeEmail(email);
    validateNewPassword(password);
    if (accounts.findByEmail(normalized).isPresent()) {
      throw new BusinessException(ErrorCode.ACCOUNT_EXISTS);
    }
    String accountId = UUID.randomUUID().toString();
    String passwordHash = encoder.encode(password);
    Instant createdAt = clock.instant().truncatedTo(ChronoUnit.MICROS);
    Account account = new Account(accountId, normalized, passwordHash, null, null, createdAt);
    accounts.insert(account);
    return toUserView(account);
  }

  private static UserView toUserView(Account account) {
    return new UserView(
        account.id(),
        account.email(),
        account.displayName(),
        account.avatarAssetId(),
        account.createdAt());
  }

  private static void validateNewPassword(String password) {
    if (password == null || password.length() < 12 || Utf8.encodedLength(password) > 72) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
  }

  private static String normalizeDisplayName(String raw) {
    if (raw == null) {
      return null;
    }
    String stripped = raw.strip();
    if (stripped.isEmpty()) {
      return null;
    }
    if (stripped.codePointCount(0, stripped.length()) > MAX_DISPLAY_NAME_CODE_POINTS
        || stripped.codePoints().anyMatch(cp -> cp == 0 || Character.isISOControl(cp))
        || !StandardCharsets.UTF_8.newEncoder().canEncode(stripped)) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    return stripped;
  }

  private static String normalizeEmail(String rawEmail) {
    if (rawEmail == null) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    String normalized = rawEmail.strip().toLowerCase(Locale.ROOT);
    int length = normalized.length();
    if (length < MIN_EMAIL_LENGTH || length > MAX_EMAIL_LENGTH || !isPrintableAscii(normalized)) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    int at = normalized.indexOf('@');
    if (at <= 0 || at != normalized.lastIndexOf('@')) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    String local = normalized.substring(0, at);
    String domain = normalized.substring(at + 1);
    if (!isValidEmailLocal(local) || !isValidEmailDomain(domain)) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    return normalized;
  }

  private static boolean isPrintableAscii(String value) {
    for (int index = 0; index < value.length(); index++) {
      char ch = value.charAt(index);
      if (ch <= 0x20 || ch >= 0x7F) {
        return false;
      }
    }
    return true;
  }

  private static boolean isValidEmailLocal(String local) {
    return local.length() <= MAX_EMAIL_LOCAL_LENGTH
        && !local.contains("..")
        && EMAIL_LOCAL_PATTERN.matcher(local).matches();
  }

  private static boolean isValidEmailDomain(String domain) {
    if (domain.length() < MIN_EMAIL_DOMAIN_LENGTH
        || domain.length() > MAX_EMAIL_DOMAIN_LENGTH
        || domain.startsWith(".")
        || domain.endsWith(".")
        || domain.contains("..")) {
      return false;
    }
    String[] labels = domain.split("\\.", -1);
    if (labels.length < 2) {
      return false;
    }
    for (String label : labels) {
      if (label.isEmpty()
          || label.length() > MAX_EMAIL_LABEL_LENGTH
          || !EMAIL_LABEL_PATTERN.matcher(label).matches()) {
        return false;
      }
    }
    String tld = labels[labels.length - 1];
    return EMAIL_TLD_ALPHA_PATTERN.matcher(tld).matches()
        || EMAIL_TLD_PUNYCODE_PATTERN.matcher(tld).matches();
  }
}
