package com.donts.backend.agent.infrastructure.persistence.asset;

import com.donts.backend.asset.api.AssetReferenceContributor;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 声明 Agent 模块对私有附件的引用检查。 */
@Component
@RequiredArgsConstructor
public class AgentAssetReferenceContributor implements AssetReferenceContributor {
  /** Agent 附件引用持久化查询入口。 */
  private final AgentAssetReferenceMapper mapper;

  @Override
  public boolean isReferenced(String ownerId, String assetId) {
    return mapper.isReferenced(ownerId, assetId);
  }
}
