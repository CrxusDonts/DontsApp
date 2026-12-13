package com.donts.backend.capture.application.subscription;

import com.donts.backend.capture.application.subscription.port.SubscriptionCatalogStore;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionScope;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.identity.api.OwnerLockApi;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 短写事务共享订阅账号锁，确保分组引用、批次状态与后台提交一致。 */
@Component
@RequiredArgsConstructor
class SubscriptionOwnership {
  /** 核验可信账号的事务咨询锁。 */
  private final OwnerLockApi ownerLocks;

  /** 用于核验筛选或变更目标的订阅目录。 */
  private final SubscriptionCatalogStore catalog;

  void lock(String ownerId) {
    if (!ownerLocks.lockOwner("capture.subscription", ownerId)) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
  }

  void requireGroup(String ownerId, String groupId) {
    if (groupId != null && !catalog.hasGroup(ownerId, groupId)) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
  }

  void requireSource(String ownerId, String sourceId) {
    if (sourceId != null && !catalog.hasSource(ownerId, sourceId)) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
  }

  void requireScope(String ownerId, SubscriptionScope scope) {
    requireGroup(ownerId, scope.groupId());
    requireSource(ownerId, scope.sourceId());
  }
}
