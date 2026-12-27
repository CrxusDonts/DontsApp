package com.donts.backend.agent.infrastructure.engine.observability.cloud;

import io.opentelemetry.api.trace.propagation.W3CTraceContextPropagator;
import io.opentelemetry.context.Context;
import io.opentelemetry.context.propagation.TextMapGetter;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import lombok.AccessLevel;
import lombok.NoArgsConstructor;

/** 只在后台交接记录中透传 W3C traceparent，不保存厂商状态、请求头、凭据或线程上下文。 */
@NoArgsConstructor(access = AccessLevel.PRIVATE)
public final class BackgroundTraceContext {
  /** 唯一允许持久化的跟踪字段。 */
  private static final String KEY = "traceparent";

  /** 官方 W3C 格式校验、编码与远程父级解析。 */
  private static final W3CTraceContextPropagator PROPAGATOR =
      W3CTraceContextPropagator.getInstance();

  /** 存储中只有 traceparent，一律不返回 tracestate。 */
  private static final TextMapGetter<String> STORED =
      new TextMapGetter<>() {
        @Override
        public Iterable<String> keys(String carrier) {
          return List.of(KEY);
        }

        @Override
        public String get(String carrier, String key) {
          return KEY.equals(key) ? carrier : null;
        }
      };

  /** 在准入事务中捕获调用工具的父级；未开启追踪时不产生伪造的父级。 */
  public static String capture() {
    Map<String, String> headers = new HashMap<>();
    PROPAGATOR.inject(Context.current(), headers, Map::put);
    return headers.get(KEY);
  }

  /** 从根上下文恢复指定父级，杜绝串接复用工作线程上已有的其他会话。 */
  public static Context restore(String traceParent) {
    return traceParent == null
        ? Context.root()
        : PROPAGATOR.extract(Context.root(), traceParent, STORED);
  }
}
