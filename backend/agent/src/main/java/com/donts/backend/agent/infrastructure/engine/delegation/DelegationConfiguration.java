package com.donts.backend.agent.infrastructure.engine.delegation;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/** 只有云端 HTTP 单停接口与运行引擎需要共享跨任务的进程级注册表。 */
@Configuration(proxyBeanMethods = false)
class DelegationConfiguration {
  @Bean
  ActiveDelegatedRunRegistry activeDelegatedRunRegistry() {
    return new ActiveDelegatedRunRegistry();
  }
}
