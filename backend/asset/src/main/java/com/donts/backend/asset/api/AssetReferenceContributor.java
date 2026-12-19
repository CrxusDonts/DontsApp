package com.donts.backend.asset.api;

/**
 * 跨模块私有附件引用声明边界。各业务模块仅检查本模块自有物理表，避免在组合根手写跨模块 SQL。
 */
public interface AssetReferenceContributor {
  /**
   * 判断指定账号下某私有附件是否仍被当前模块引用。
   *
   * @param ownerId 可信服务端归属账号标识
   * @param assetId 私有附件标识
   * @return 仍被引用时返回 {@code true}
   */
  boolean isReferenced(String ownerId, String assetId);
}
