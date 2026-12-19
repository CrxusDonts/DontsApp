package com.donts.backend.identity.infrastructure.persistence;

import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.identity.domain.model.Account;
import com.donts.backend.identity.domain.repository.AccountRepository;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.Optional;
import lombok.RequiredArgsConstructor;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.stereotype.Repository;

@Repository
@RequiredArgsConstructor
public class MybatisAccounts implements AccountRepository {
  /**
   * 账号表的 MyBatis-Plus 数据访问入口。
   */
  private final AccountMapper mapper;

  @Override
  public Optional<Account> findByEmail(String email) {
    AccountRow row = mapper.findByEmail(email);
    return Optional.ofNullable(row).map(this::toAccount);
  }

  @Override
  public Optional<Account> findById(String id) {
    AccountRow row = mapper.selectById(id);
    return Optional.ofNullable(row).map(this::toAccount);
  }

  @Override
  public void insert(Account account) {
    AccountRow row = new AccountRow();
    row.setId(account.id());
    row.setEmail(account.email());
    row.setPasswordHash(account.passwordHash());
    row.setDisplayName(account.displayName());
    row.setAvatarAssetId(account.avatarAssetId());
    row.setCreatedAt(
        account.createdAt() != null
            ? account.createdAt()
            : Instant.now().truncatedTo(ChronoUnit.MICROS));
    try {
      mapper.insert(row);
    } catch (DuplicateKeyException _) {
      throw new BusinessException(ErrorCode.ACCOUNT_EXISTS);
    }
  }

  @Override
  public boolean updateProfile(String id, String displayName, String avatarAssetId) {
    return mapper.updateProfile(id, displayName, avatarAssetId) == 1;
  }

  @Override
  public boolean updatePasswordHash(String id, String passwordHash) {
    return mapper.updatePasswordHash(id, passwordHash) == 1;
  }

  @Override
  public boolean isAvatarAssetReferenced(String ownerId, String assetId) {
    return mapper.existsAvatarReference(ownerId, assetId);
  }

  private Account toAccount(AccountRow row) {
    return new Account(
        row.getId(),
        row.getEmail(),
        row.getPasswordHash(),
        row.getDisplayName(),
        row.getAvatarAssetId(),
        row.getCreatedAt());
  }
}
