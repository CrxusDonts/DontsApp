package com.donts.backend.knowledge.infrastructure.persistence.search;

import com.donts.backend.common.dto.SearchAfter;
import com.donts.backend.knowledge.api.KnowledgeSearchApi.SearchHit;
import com.donts.backend.knowledge.application.search.port.DocumentSearchPort;
import java.time.Instant;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Repository;

/**
 * 基于 MyBatis {@link SearchMapper} 的知识库高级搜索端口适配器。
 */
@Repository
@RequiredArgsConstructor
public class MybatisDocumentSearchPort implements DocumentSearchPort {
  /**
   * 底层只读全文与块级匹配查询 Mapper。
   */
  private final SearchMapper mapper;

  @Override
  public boolean activeOwnedRoot(String ownerId, String root) {
    return mapper.activeOwnedRoot(ownerId, root);
  }

  @Override
  public List<SearchHit> detailed(
      String ownerId,
      String q,
      String pattern,
      String tag,
      String root,
      Instant updatedAfter,
      SearchAfter after,
      int limit) {
    return mapper.detailed(ownerId, q, pattern, tag, root, updatedAfter, after, limit);
  }
}
