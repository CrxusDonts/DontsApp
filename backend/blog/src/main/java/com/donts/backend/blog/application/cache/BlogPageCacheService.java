package com.donts.backend.blog.application.cache;

import com.donts.backend.blog.application.cache.port.BlogPageCache;
import java.util.Optional;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;

/**
 * 公开博客 HTML 页面缓存应用门面，隔离 HTTP 过滤器与底层缓存端口。
 */
@Service
@RequiredArgsConstructor
public class BlogPageCacheService {
  /** 底层有界博客页面缓存端口。 */
  private final BlogPageCache cache;

  /**
   * 读取当前博客页面缓存代际标识。
   *
   * @return 缓存代际令牌
   */
  public String generation() {
    return cache.generation();
  }

  /**
   * 按缓存键读取已渲染 HTML 页面。
   *
   * @param key 完整缓存键
   * @return 命中的 HTML 内容
   */
  public Optional<String> get(String key) {
    return cache.get(key);
  }

  /**
   * 写入已渲染的公开博客 HTML 页面。
   *
   * @param key 完整缓存键
   * @param html 页面 HTML 内容
   */
  public void put(String key, String html) {
    cache.put(key, html);
  }
}
