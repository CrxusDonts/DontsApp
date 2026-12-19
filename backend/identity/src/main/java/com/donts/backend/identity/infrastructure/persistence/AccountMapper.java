package com.donts.backend.identity.infrastructure.persistence;

import com.baomidou.mybatisplus.core.mapper.BaseMapper;
import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Param;
import org.apache.ibatis.annotations.Select;
import org.apache.ibatis.annotations.Update;

@Mapper
public interface AccountMapper extends BaseMapper<AccountRow> {
  @Select(
      """
      SELECT id, email, password_hash, display_name, avatar_asset_id, created_at
      FROM identity_accounts
      WHERE email = #{email}
      """)
  AccountRow findByEmail(@Param("email") String email);

  @Update(
      """
      UPDATE identity_accounts
      SET display_name = #{displayName}, avatar_asset_id = #{avatarAssetId}
      WHERE id = #{id}
      """)
  int updateProfile(
      @Param("id") String id,
      @Param("displayName") String displayName,
      @Param("avatarAssetId") String avatarAssetId);

  @Update(
      """
      UPDATE identity_accounts
      SET password_hash = #{passwordHash}
      WHERE id = #{id}
      """)
  int updatePasswordHash(@Param("id") String id, @Param("passwordHash") String passwordHash);

  @Select(
      """
      SELECT EXISTS (
        SELECT 1 FROM public.identity_accounts
        WHERE id = #{ownerId} AND avatar_asset_id = #{assetId}
      )
      """)
  boolean existsAvatarReference(@Param("ownerId") String ownerId, @Param("assetId") String assetId);
}
