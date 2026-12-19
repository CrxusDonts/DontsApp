package com.donts.backend.application.asset;

import com.donts.backend.asset.api.AssetReferenceChecker;
import com.donts.backend.asset.api.AssetReferenceContributor;
import com.donts.backend.identity.api.IdentityApi;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 跨模块附件引用检查实现，通过各业务模块声明的只读贡献者汇总，防止误删仍被引用的私有附件。 */
@Component
@RequiredArgsConstructor
public class CrossModuleAssetReferenceChecker implements AssetReferenceChecker {
  /** 依赖 asset 模块的各业务模块引用贡献者。 */
  private final List<AssetReferenceContributor> contributors;

  /** 身份模块公开接口（asset 依赖 identity，因此头像引用经由 identity API 查询）。 */
  private final IdentityApi identity;

  @Override
  public boolean isReferenced(String ownerId, String assetId) {
    if (identity != null && identity.isAvatarAssetReferenced(ownerId, assetId)) {
      return true;
    }
    return contributors.stream()
        .anyMatch(contributor -> contributor.isReferenced(ownerId, assetId));
  }
}
