package com.donts.backend.agent.infrastructure.skill;

import com.donts.backend.agent.application.skill.BuiltInSkillCatalog;
import com.donts.backend.agent.application.skill.port.SkillMarkdownParser;
import com.donts.backend.agent.infrastructure.engine.skill.AgentScopeSkillMarkdownParser;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/** 云端内置技能和用户导入共用同一份 AgentScope 解析规则。 */
@Configuration(proxyBeanMethods = false)
public class AgentSkillConfiguration {
  @Bean
  AgentScopeSkillMarkdownParser agentScopeSkillMarkdownParser() {
    return new AgentScopeSkillMarkdownParser();
  }

  @Bean
  BuiltInSkillCatalog builtInSkillCatalog(SkillMarkdownParser parser) {
    return new BuiltInSkillCatalog(parser);
  }
}
