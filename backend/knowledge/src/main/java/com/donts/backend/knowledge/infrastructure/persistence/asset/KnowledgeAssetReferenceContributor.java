package com.donts.backend.knowledge.infrastructure.persistence.asset;

import com.donts.backend.asset.api.AssetReferenceContributor;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 声明知识库模块对私有附件的引用检查。 */
@Component
@RequiredArgsConstructor
public class KnowledgeAssetReferenceContributor implements AssetReferenceContributor {
  /** 知识库附件引用持久化查询入口。 */
  private final KnowledgeAssetReferenceMapper mapper;

  @Override
  public boolean isReferenced(String ownerId, String assetId) {
    return mapper.isReferenced(ownerId, assetId);
  }
}
