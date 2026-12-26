package com.donts.backend.agent.infrastructure.engine.delegation.cloud;

import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentJobs;
import io.agentscope.durable.SessionBackend;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/** 向云端唯一 DurableRuntime 提供共享 Router 和只读 Worker，不另建线程池。 */
@Configuration(proxyBeanMethods = false)
class DelegationConfiguration {
  @Bean
  SuperAgentJobs backgroundJobs(SessionBackend backend, SuperAgentHost host) {
    return new SuperAgentJobs(backend, host);
  }
}
