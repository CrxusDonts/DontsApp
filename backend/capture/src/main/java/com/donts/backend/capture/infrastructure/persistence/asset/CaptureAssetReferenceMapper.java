package com.donts.backend.capture.infrastructure.persistence.asset;

import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Param;
import org.apache.ibatis.annotations.Select;

/** 收集模块私有附件引用存在性查询。 */
@Mapper
public interface CaptureAssetReferenceMapper {
  /**
   * 检查指定私有附件是否仍被收集正文附件或链接快照封面引用。
   *
   * @param ownerId 所属账号标识
   * @param assetId 私有附件标识
   * @return 仍存在引用时返回 {@code true}
   */
  @Select(
      """
      SELECT (
        EXISTS (
          SELECT 1 FROM public.capture_assets
          WHERE owner_id = #{ownerId} AND asset_id = #{assetId}
        )
        OR EXISTS (
          SELECT 1 FROM public.capture_snapshots
          WHERE owner_id = #{ownerId} AND cover_asset_id = #{assetId}
        )
      )
      """)
  boolean isReferenced(@Param("ownerId") String ownerId, @Param("assetId") String assetId);
}
