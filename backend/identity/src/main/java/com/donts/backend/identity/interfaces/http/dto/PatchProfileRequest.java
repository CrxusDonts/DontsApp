package com.donts.backend.identity.interfaces.http.dto;

import com.donts.backend.identity.api.IdentityApi.ProfileUpdate;
import com.fasterxml.jackson.annotation.JsonAutoDetect;
import com.fasterxml.jackson.annotation.JsonSetter;

/** 局部更新个人资料请求体，区分字段省略与显式 {@code null} 清空。 */
@JsonAutoDetect(
    fieldVisibility = JsonAutoDetect.Visibility.NONE,
    getterVisibility = JsonAutoDetect.Visibility.NONE,
    isGetterVisibility = JsonAutoDetect.Visibility.NONE,
    setterVisibility = JsonAutoDetect.Visibility.NONE)
public class PatchProfileRequest {
  /** 可选工作区展示昵称；显式传 {@code null} 或空白表示清空。 */
  private String displayName;

  /** 可选私有头像附件标识；显式传 {@code null} 表示清空。 */
  private String avatarAssetId;

  /** 是否在 JSON 请求体中传入了 {@code displayName}。 */
  private boolean displayNamePresent;

  /** 是否在 JSON 请求体中传入了 {@code avatarAssetId}。 */
  private boolean avatarAssetIdPresent;

  @JsonSetter("displayName")
  public void setDisplayName(String displayName) {
    this.displayName = displayName;
    this.displayNamePresent = true;
  }

  @JsonSetter("avatarAssetId")
  public void setAvatarAssetId(String avatarAssetId) {
    this.avatarAssetId = avatarAssetId;
    this.avatarAssetIdPresent = true;
  }

  /** 转换为应用层不可变局部更新命令。 */
  public ProfileUpdate toProfileUpdate() {
    return new ProfileUpdate(displayNamePresent, displayName, avatarAssetIdPresent, avatarAssetId);
  }
}
