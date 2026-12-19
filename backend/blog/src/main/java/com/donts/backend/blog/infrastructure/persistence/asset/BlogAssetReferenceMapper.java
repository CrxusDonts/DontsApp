package com.donts.backend.blog.infrastructure.persistence.asset;

import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Param;
import org.apache.ibatis.annotations.Select;

/** 发布与博客模块私有附件引用存在性查询。 */
@Mapper
public interface BlogAssetReferenceMapper {
  /**
   * 检查指定私有附件是否仍被预览或已发布版本资产列表引用。
   *
   * @param ownerId 所属账号标识
   * @param assetId 私有附件标识
   * @return 仍存在引用时返回 {@code true}
   */
  @Select(
      """
      SELECT (
        EXISTS (
          SELECT 1 FROM public.publishing_preview_assets
          WHERE owner_id = #{ownerId} AND asset_id = #{assetId}
        )
        OR EXISTS (
          SELECT 1 FROM public.publishing_version_assets
          WHERE owner_id = #{ownerId} AND asset_id = #{assetId}
        )
      )
      """)
  boolean isReferenced(@Param("ownerId") String ownerId, @Param("assetId") String assetId);
}
