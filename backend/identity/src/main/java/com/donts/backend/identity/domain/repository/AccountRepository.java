package com.donts.backend.identity.domain.repository;

import com.donts.backend.identity.domain.model.Account;
import java.util.Optional;

public interface AccountRepository {
  Optional<Account> findByEmail(String email);

  Optional<Account> findById(String id);

  void insert(Account account);

  boolean updateProfile(String id, String displayName, String avatarAssetId);

  boolean updatePasswordHash(String id, String passwordHash);

  boolean isAvatarAssetReferenced(String ownerId, String assetId);
}
