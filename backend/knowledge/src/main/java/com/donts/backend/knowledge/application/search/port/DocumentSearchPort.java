package com.donts.backend.knowledge.application.search.port;

import com.donts.backend.common.dto.SearchAfter;
import com.donts.backend.knowledge.api.KnowledgeSearchApi.SearchHit;
import java.time.Instant;
import java.util.List;

/**
 * 知识库高级文档搜索持久化端口，隔离应用搜索用例与 MyBatis Mapper 实现。
 */
public interface DocumentSearchPort {
  /**
   * 校验指定根页面存在、归属当前账号且未进入回收站。
   *
   * @param ownerId 可信账号标识
   * @param root 根文档标识
   * @return 存在且活动返回 {@code true}
   */
  boolean activeOwnedRoot(String ownerId, String root);

  /**
   * 按关键词、标签、子树、更新时间及稳定游标执行高级搜索。
   *
   * @param ownerId 可信账号标识
   * @param q 归一化后的搜索关键词
   * @param pattern 已转义的包含匹配模式
   * @param tag 可选标签过滤名称
   * @param root 可选子树根文档标识
   * @param updatedAfter 可选更新时间下界
   * @param after 可选游标位置
   * @param limit 返回条目上限
   * @return 匹配的文档命中列表
   */
  List<SearchHit> detailed(
      String ownerId,
      String q,
      String pattern,
      String tag,
      String root,
      Instant updatedAfter,
      SearchAfter after,
      int limit);
}
