package com.donts.backend.agent.infrastructure.persistence.asset;

import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Param;
import org.apache.ibatis.annotations.Select;

/** Agent 模块私有附件引用存在性查询。 */
@Mapper
public interface AgentAssetReferenceMapper {
  /**
   * 检查指定私有附件是否仍被提案、技能包、任务材料或工作区产物引用。
   *
   * @param ownerId 所属账号标识
   * @param assetId 私有附件标识
   * @return 仍存在引用时返回 {@code true}
   */
  @Select(
      """
      SELECT (
        EXISTS (SELECT 1 FROM public.agent_proposals WHERE asset_id = #{assetId})
        OR EXISTS (
          SELECT 1 FROM public.agent_skills
          WHERE owner_id = #{ownerId} AND bundle_asset_id = #{assetId}
        )
        OR EXISTS (SELECT 1 FROM public.agent_task_materials WHERE asset_id = #{assetId})
        OR EXISTS (
          SELECT 1 FROM public.agent_workspace_output_versions
          WHERE owner_id = #{ownerId} AND asset_id = #{assetId}
        )
        OR EXISTS (
          SELECT 1 FROM public.agent_workspace_outputs
          WHERE owner_id = #{ownerId} AND asset_id = #{assetId}
        )
      )
      """)
  boolean isReferenced(@Param("ownerId") String ownerId, @Param("assetId") String assetId);
}
