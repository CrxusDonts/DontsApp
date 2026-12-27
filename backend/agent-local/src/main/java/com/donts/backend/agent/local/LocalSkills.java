package com.donts.backend.agent.local;

import com.donts.backend.agent.application.skill.BuiltInSkillCatalog;
import com.donts.backend.agent.application.skill.dto.FrozenSkill;
import com.donts.backend.agent.application.skill.port.SkillRuntimePort;
import com.donts.backend.agent.infrastructure.engine.skill.AgentScopeSkillMarkdownParser;
import java.util.List;
import java.util.Optional;
import lombok.Getter;
import lombok.experimental.Accessors;

/** 本机只开放不依赖云端知识库或沙箱的内置技能。 */
public final class LocalSkills implements SkillRuntimePort {
  /** 随应用打包的只读目录。 */
  private final BuiltInSkillCatalog catalog =
      new BuiltInSkillCatalog(new AgentScopeSkillMarkdownParser());

  /** 准入时与执行时使用同一份不可变清单，完整记录相等才能打开对应资源。 */
  @Getter
  @Accessors(fluent = true)
  private final List<FrozenSkill> frozen =
      List.of("technical-writing", "interactive-visual").stream()
          .map(name -> catalog.findByName(name).orElseThrow().freeze(false))
          .toList();

  @Override
  public Optional<String> readRuntimeFile(String ownerId, FrozenSkill skill, String relativePath) {
    if (skill == null || !frozen.contains(skill)) {
      return Optional.empty();
    }
    return catalog.readRuntimeFile(skill.id(), relativePath);
  }

  @Override
  public List<String> listRuntimeFiles(String ownerId, FrozenSkill skill) {
    if (skill == null || !frozen.contains(skill)) {
      return List.of();
    }
    return catalog.listRuntimeFiles(skill.id());
  }
}
