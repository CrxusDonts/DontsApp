package com.donts.backend.asset.application;

import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.Mockito.doReturn;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.donts.backend.asset.api.AssetApi;
import com.donts.backend.asset.api.AssetApi.AssetView;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.support.StaticListableBeanFactory;

class AssetProfileAvatarVerifierTest {
  private static final String OWNER = "owner-1";
  private static final String ASSET_ID = "11111111-1111-4111-8111-111111111111";

  @Test
  void returnsDependencyUnavailableWhenAssetApiBeanIsAbsent() {
    var emptyFactory = new StaticListableBeanFactory();
    var verifier = new AssetProfileAvatarVerifier(emptyFactory.getBeanProvider(AssetApi.class));

    assertThatThrownBy(() -> verifier.verifyOwnedImage(OWNER, ASSET_ID))
        .isInstanceOfSatisfying(
            BusinessException.class,
            error ->
                org.assertj.core.api.Assertions.assertThat(error.getCode())
                    .isEqualTo(ErrorCode.DEPENDENCY_UNAVAILABLE));
  }

  @Test
  void validatesUuidOwnershipAndSafeImageWhitelist() {
    AssetApi assetApi = mock(AssetApi.class);
    var factory = new StaticListableBeanFactory();
    factory.addBean("assetApi", assetApi);
    var verifier = new AssetProfileAvatarVerifier(factory.getBeanProvider(AssetApi.class));

    // 非法 UUID
    assertThatThrownBy(() -> verifier.verifyOwnedImage(OWNER, "not-a-uuid"))
        .isInstanceOfSatisfying(
            BusinessException.class,
            error ->
                org.assertj.core.api.Assertions.assertThat(error.getCode())
                    .isEqualTo(ErrorCode.INVALID_INPUT));

    // 缺失或越权资产返 404
    when(assetApi.requireOwned(OWNER, List.of(ASSET_ID)))
        .thenThrow(new BusinessException(ErrorCode.NOT_FOUND));
    assertThatThrownBy(() -> verifier.verifyOwnedImage(OWNER, ASSET_ID))
        .isInstanceOfSatisfying(
            BusinessException.class,
            error ->
                org.assertj.core.api.Assertions.assertThat(error.getCode())
                    .isEqualTo(ErrorCode.NOT_FOUND));

    // 允许的 5 种安全图片 MIME 全部通过
    for (String mime :
        List.of("image/png", "image/jpeg", "image/webp", "image/gif", "image/avif")) {
      AssetView view =
          AssetView.builder()
              .id(ASSET_ID)
              .fileName("avatar")
              .contentType(mime)
              .size(128)
              .sha256("a".repeat(64))
              .createdAt(Instant.parse("2026-12-01T00:00:00Z"))
              .build();
      doReturn(Map.of(ASSET_ID, view)).when(assetApi).requireOwned(OWNER, List.of(ASSET_ID));
      verifier.verifyOwnedImage(OWNER, ASSET_ID);
      verify(assetApi, org.mockito.Mockito.atLeastOnce()).requireOwned(OWNER, List.of(ASSET_ID));
    }

    // 拒绝 SVG、PDF、纯文本等非安全图片类型
    for (String dangerous :
        List.of("image/svg+xml", "application/pdf", "text/html", "text/plain")) {
      AssetView view =
          AssetView.builder()
              .id(ASSET_ID)
              .fileName("bad")
              .contentType(dangerous)
              .size(128)
              .sha256("b".repeat(64))
              .createdAt(Instant.parse("2026-12-01T00:00:00Z"))
              .build();
      when(assetApi.requireOwned(OWNER, List.of(ASSET_ID))).thenReturn(Map.of(ASSET_ID, view));
      assertThatThrownBy(() -> verifier.verifyOwnedImage(OWNER, ASSET_ID))
          .isInstanceOfSatisfying(
              BusinessException.class,
              error ->
                  org.assertj.core.api.Assertions.assertThat(error.getCode())
                      .isEqualTo(ErrorCode.INVALID_INPUT));
    }
  }
}
