package com.donts.backend.agent.application.approval.dto;

import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import org.apache.commons.lang3.StringUtils;

/**
 * 工作区领域冻结的强类型写操作命令集合。
 */
public sealed interface WorkspaceSystemCommand extends SystemActionCommand
    permits WorkspaceSystemCommand.PreferencesUpdate, WorkspaceSystemCommand.SkillSave {
  @Override
  default String domain() {
    return SystemActionDetail.DOMAIN_WORKSPACE;
  }

  /**
   * 更新账号工作区外观与阅读排版偏好命令。
   *
   * @param theme         可选外观主题
   * @param documentFont  可选正文字体
   * @param documentWidth 可选正文宽度
   */
  record PreferencesUpdate(String theme, String documentFont, String documentWidth)
      implements WorkspaceSystemCommand {
    public PreferencesUpdate {
      theme = SystemActionCommand.stripToNull(theme);
      documentFont = SystemActionCommand.stripToNull(documentFont);
      documentWidth = SystemActionCommand.stripToNull(documentWidth);
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_WORKSPACE_PREFERENCES_UPDATE;
    }
  }

  /**
   * 新建或更新个人自定义 Agent 技能命令。
   *
   * @param skillId      可选技能标识，null 表示新建
   * @param baseRevision 更新已有技能时的基准修订号（须 >= 1）
   * @param skillMd      技能 Markdown 正文（保留原始格式）
   * @param enabled      可选启用开关
   */
  record SkillSave(String skillId, Long baseRevision, String skillMd, Boolean enabled)
      implements WorkspaceSystemCommand {
    public SkillSave {
      skillId = SystemActionCommand.stripToNull(skillId);
      if (StringUtils.isBlank(skillMd)) {
        throw new BusinessException(ErrorCode.INVALID_INPUT);
      }
      if (skillId != null && (baseRevision == null || baseRevision < 1)) {
        throw new BusinessException(ErrorCode.INVALID_INPUT);
      }
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_WORKSPACE_SKILL_SAVE;
    }
  }
}
