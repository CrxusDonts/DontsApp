package com.donts.backend.capture.api.dto;

import java.util.List;

/**
 * 当前账号活跃收集标签集合响应体。
 *
 * @param items 按使用计数降序排列的标签列表
 */
public record CaptureTagListView(List<CaptureTagCountItem> items) {
  public CaptureTagListView {
    items = items == null ? List.of() : List.copyOf(items);
  }
}
