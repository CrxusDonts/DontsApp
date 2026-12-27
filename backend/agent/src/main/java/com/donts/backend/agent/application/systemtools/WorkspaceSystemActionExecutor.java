package com.donts.backend.agent.application.systemtools;

import com.donts.backend.agent.application.approval.dto.OperationReceipt;
import com.donts.backend.agent.application.approval.dto.SystemActionDetail;
import com.donts.backend.agent.application.approval.dto.SystemActionPayload;
import com.donts.backend.agent.application.approval.dto.WorkspaceSystemCommand;
import com.donts.backend.agent.application.approval.port.SystemActionExecutor;
import com.donts.backend.agent.application.skill.cloud.AgentSkills;
import com.donts.backend.agent.application.skill.cloud.dto.CreateAgentSkillCommand;
import com.donts.backend.agent.application.skill.cloud.dto.UpdateAgentSkillCommand;
import com.donts.backend.agent.application.skill.dto.AgentSkillDetail;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.identity.api.AccountPreferencesApi;
import com.donts.backend.identity.api.AccountPreferencesApi.PreferencesUpdate;
import com.donts.backend.identity.api.AccountPreferencesApi.PreferencesView;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 工作区领域的 {@code system_action} 提案执行器（仅限外观偏好与自定义技能保存）。 */
@Component
@RequiredArgsConstructor
public class WorkspaceSystemActionExecutor implements SystemActionExecutor {
  /** 账号外观偏好公开接口。 */
  private final AccountPreferencesApi accountPreferences;

  /** Agent 技能管理服务。 */
  private final AgentSkills agentSkills;

  @Override
  public String domain() {
    return SystemActionDetail.DOMAIN_WORKSPACE;
  }

  @Override
  public OperationReceipt execute(String ownerId, String proposalId, SystemActionPayload payload) {
    if (!(payload.command() instanceof WorkspaceSystemCommand command)) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    return switch (command) {
      case WorkspaceSystemCommand.PreferencesUpdate prefs -> {
        PreferencesUpdate update =
            new PreferencesUpdate(prefs.theme(), prefs.documentFont(), prefs.documentWidth());
        PreferencesView saved = accountPreferences.updatePreferences(ownerId, update);
        yield SystemActionToolSupport.receipt("account-preferences", proposalId, 1L, saved);
      }
      case WorkspaceSystemCommand.SkillSave skillSave -> {
        if (skillSave.skillId() == null) {
          AgentSkillDetail created =
              agentSkills.create(
                  ownerId,
                  new CreateAgentSkillCommand(skillSave.skillMd(), List.of(), skillSave.enabled()));
          yield SystemActionToolSupport.receipt(
              created.id(), proposalId, created.revision(), created.summary());
        }
        AgentSkillDetail updated =
            agentSkills.update(
                ownerId,
                skillSave.skillId(),
                new UpdateAgentSkillCommand(
                    skillSave.baseRevision(),
                    skillSave.skillMd(),
                    skillSave.enabled(),
                    List.of(),
                    List.of()));
        yield SystemActionToolSupport.receipt(
            updated.id(), proposalId, updated.revision(), updated.summary());
      }
    };
  }
}
