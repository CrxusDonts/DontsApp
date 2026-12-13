package com.donts.backend.asset.application;

import com.donts.backend.asset.api.AssetApi;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.validation.UuidValidator;
import com.donts.backend.identity.api.ProfileAvatarVerifier;
import java.util.List;
import java.util.Map;
import java.util.Set;
import lombok.RequiredArgsConstructor;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.stereotype.Component;

/** 基于私有附件服务的个人资料头像校验实现。 */
@Component
@RequiredArgsConstructor
public class AssetProfileAvatarVerifier implements ProfileAvatarVerifier {
  /** 允许作为工作区头像的安全图片 MIME 白名单（显式排除 SVG 等可执行类型）。 */
  private static final Set<String> ALLOWED_IMAGE_TYPES =
      Set.of("image/png", "image/jpeg", "image/webp", "image/gif", "image/avif");

  /** 仅在开启 {@code backend.asset.enabled=true} 时存在的附件公开服务。 */
  private final ObjectProvider<AssetApi> assetApiProvider;

  @Override
  public void verifyOwnedImage(String ownerId, String assetId) {
    AssetApi assetApi = assetApiProvider.getIfAvailable();
    if (assetApi == null) {
      throw new BusinessException(ErrorCode.DEPENDENCY_UNAVAILABLE);
    }
    String canonicalId = UuidValidator.requireCanonical(assetId);
    Map<String, AssetApi.AssetView> owned = assetApi.requireOwned(ownerId, List.of(canonicalId));
    AssetApi.AssetView asset = owned.get(canonicalId);
    if (asset == null
        || asset.contentType() == null
        || !ALLOWED_IMAGE_TYPES.contains(asset.contentType())) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
  }
}
