package com.donts.backend.asset.application.upload;

import com.donts.backend.asset.domain.model.Asset;
import com.donts.backend.asset.domain.model.DirectUpload;
import com.donts.backend.asset.domain.repository.DirectUploads;
import java.time.Instant;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

/**
 * 直传票据的短事务协调边界，确保票据准备、确认发布及过期认领在独立事务中快速提交，绝不占用外部对象存储 I/O 时长。
 */
@Component
@RequiredArgsConstructor
public class DirectUploadTransactions {
  /** 直传票据底层仓储。 */
  private final DirectUploads uploads;

  @Transactional(propagation = Propagation.REQUIRES_NEW)
  public DirectUpload reserve(String operationId, Asset candidate, Instant expiresAt, Instant now) {
    return uploads.reserve(operationId, candidate, expiresAt, now);
  }

  @Transactional(propagation = Propagation.REQUIRES_NEW)
  public DirectUpload complete(String ownerId, String assetId, Instant now) {
    return uploads.complete(ownerId, assetId, now);
  }

  @Transactional(propagation = Propagation.REQUIRES_NEW)
  public List<DirectUpload> claimExpired(Instant now, int limit) {
    return uploads.claimExpired(now, limit);
  }

  @Transactional(propagation = Propagation.REQUIRES_NEW)
  public void removeDeleting(String assetId) {
    uploads.removeDeleting(assetId);
  }
}
