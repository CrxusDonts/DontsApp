package com.donts.backend.blog.infrastructure.persistence.asset;

import com.donts.backend.asset.api.AssetReferenceContributor;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 声明发布与博客模块对私有附件的引用检查。 */
@Component
@RequiredArgsConstructor
public class BlogAssetReferenceContributor implements AssetReferenceContributor {
  /** 发布与博客附件引用持久化查询入口。 */
  private final BlogAssetReferenceMapper mapper;

  @Override
  public boolean isReferenced(String ownerId, String assetId) {
    return mapper.isReferenced(ownerId, assetId);
  }
}
