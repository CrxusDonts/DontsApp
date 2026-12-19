package com.donts.backend.knowledge.infrastructure.persistence.asset;

import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Param;
import org.apache.ibatis.annotations.Select;

/** 知识库模块私有附件引用存在性查询。 */
@Mapper
public interface KnowledgeAssetReferenceMapper {
  /**
   * 检查指定私有附件是否仍被知识库正文、版本快照或附件列表引用。
   *
   * @param ownerId 所属账号标识
   * @param assetId 私有附件标识
   * @return 仍存在引用时返回 {@code true}
   */
  @Select(
      """
      SELECT (
        EXISTS (
          SELECT 1 FROM public.knowledge_document_attachments
          WHERE owner_id = #{ownerId} AND asset_id = #{assetId}
        )
        OR EXISTS (
          SELECT 1 FROM public.knowledge_document_content_assets
          WHERE owner_id = #{ownerId} AND asset_id = #{assetId}
        )
        OR EXISTS (
          SELECT 1 FROM public.knowledge_document_version_assets
          WHERE owner_id = #{ownerId} AND asset_id = #{assetId}
        )
      )
      """)
  boolean isReferenced(@Param("ownerId") String ownerId, @Param("assetId") String assetId);
}
