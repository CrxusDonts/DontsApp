package com.donts.backend.asset.api.placement;

import com.donts.backend.common.validation.RelativePath;
import com.donts.backend.common.validation.UuidValidator;
import java.util.Locale;

/** 位置值只依赖JDK，非法值在业务/存储边界统一映射。 */
public final class PlacementPaths {
  private PlacementPaths() {}

  public static String id(String value) {
    if (!UuidValidator.isCanonical(value) || !value.equals(value.toLowerCase(Locale.ROOT))) {
      throw new IllegalArgumentException("Invalid placement identity");
    }
    return value;
  }

  public static String path(String raw) {
    return RelativePath.normalize(raw);
  }
}
