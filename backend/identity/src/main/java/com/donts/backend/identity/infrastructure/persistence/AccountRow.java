package com.donts.backend.identity.infrastructure.persistence;

import com.baomidou.mybatisplus.annotation.TableId;
import com.baomidou.mybatisplus.annotation.TableName;
import java.time.Instant;
import lombok.Getter;
import lombok.Setter;

@Getter
@Setter
@TableName("identity_accounts")
public class AccountRow {
  /**
   * 服务端生成的账号主键。
   */
  @TableId private String id;

  /**
   * 归一化后的唯一登录邮箱。
   */
  private String email;

  /**
   * BCrypt 密码摘要，仅用于验证，不参与日志输出。
   */
  private String passwordHash;

  /**
   * 可选工作区用户名。
   */
  private String displayName;

  /**
   * 可选私有头像附件标识。
   */
  private String avatarAssetId;

  /**
   * 账号创建时间（UTC）。
   */
  private Instant createdAt;
}
