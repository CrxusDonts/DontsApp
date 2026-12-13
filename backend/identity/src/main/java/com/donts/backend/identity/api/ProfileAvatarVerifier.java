package com.donts.backend.identity.api;

/**
 * 校验账号个人头像引用的窄边界 SPI，由 {@code asset} 模块实现归属与图片媒体类型校验。
 */
public interface ProfileAvatarVerifier {
  /**
   * 校验指定附件归属于当前账号且属于允许的安全图片白名单。
   *
   * @param ownerId 所属账号标识
   * @param assetId 私有附件标识
   */
  void verifyOwnedImage(String ownerId, String assetId);
}
