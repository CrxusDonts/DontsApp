package com.donts.backend.agent.application.skill.port;

import java.util.Optional;

/** 仅在宿主为技能提供执行工作区时按需挂载已冻结的资源。 */
@FunctionalInterface
public interface SkillMount {
  Optional<String> ensureSkillMounted(String skillName);
}
