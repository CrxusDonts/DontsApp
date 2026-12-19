package com.donts.backend.capture.infrastructure.persistence.asset;

import com.donts.backend.asset.api.AssetReferenceContributor;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 声明收集模块对私有附件的引用检查。 */
@Component
@RequiredArgsConstructor
public class CaptureAssetReferenceContributor implements AssetReferenceContributor {
  /** 收集模块附件引用持久化查询入口。 */
  private final CaptureAssetReferenceMapper mapper;

  @Override
  public boolean isReferenced(String ownerId, String assetId) {
    return mapper.isReferenced(ownerId, assetId);
  }
}
