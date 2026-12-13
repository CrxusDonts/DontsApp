package com.donts.backend.capture.interfaces.http.subscription.dto;

import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.fasterxml.jackson.annotation.JsonCreator;
import java.util.Map;
import lombok.AccessLevel;
import lombok.NoArgsConstructor;

/** 订阅管理、条目状态和批次操作的 HTTP 输入。 */
@NoArgsConstructor(access = AccessLevel.PRIVATE)
public final class SubscriptionRequests {
  public record Discover(String url) {}

  public record Create(String feedUrl, String groupId) {}

  /** 只能修改一个属性。显式 groupId:null 表示移到未分组，省略属性则决不能清空分组。 */
  public record Source(String groupId, Boolean active) {
    @JsonCreator(mode = JsonCreator.Mode.DELEGATING)
    public static Source parse(Map<String, Object> input) {
      if (input != null && input.size() == 1) {
        if (input.get("active") instanceof Boolean active) {
          return new Source(null, active);
        }
        if (input.containsKey("groupId")) {
          Object group = input.get("groupId");
          if (group == null || group instanceof String) {
            return new Source((String) group, null);
          }
        }
      }
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
  }

  public record Group(String name) {}

  public record Refresh(String sourceId) {}

  public record State(Boolean read, Boolean starred) {}

  public record Save(String version, String contentSource, String excerpt) {}

  public record Batch(String view, String sourceId, String groupId, Boolean archived) {}
}
