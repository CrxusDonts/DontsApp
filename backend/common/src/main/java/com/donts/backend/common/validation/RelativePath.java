package com.donts.backend.common.validation;

import java.text.Normalizer;

/** 资产放置与任务交付共用的有界相对路径规范，不提供宿主文件系统授权。 */
public final class RelativePath {
  private RelativePath() {}

  public static String normalize(String raw) {
    if (raw == null) {
      throw new IllegalArgumentException("Missing path");
    }
    String value = Normalizer.normalize(raw, Normalizer.Form.NFC);
    if (value.isBlank()
        || value.length() > 256
        || value.startsWith("/")
        || value.contains("\\")
        || value.contains(":")
        || value
            .codePoints()
            .anyMatch(c -> Character.isISOControl(c) || (c >= 0xD800 && c <= 0xDFFF))) {
      throw new IllegalArgumentException("Invalid relative path");
    }
    String[] parts = value.split("/", -1);
    if (parts.length > 8) {
      throw new IllegalArgumentException("Too many path segments");
    }
    for (String part : parts) {
      if (part.isEmpty() || part.equals(".") || part.equals("..")) {
        throw new IllegalArgumentException("Invalid path segment");
      }
    }
    return value;
  }
}
