package com.donts.backend.agent.infrastructure.engine.cloud;

import com.donts.backend.agent.application.embedding.port.ToolSemanticSearch;
import com.donts.backend.agent.application.execution.LoopProgressGuard;
import com.donts.backend.agent.application.execution.port.ExecutionHistoryStore;
import com.donts.backend.agent.application.memory.port.PersonalMemoryStore;
import com.donts.backend.agent.application.model.port.ModelAccess;
import com.donts.backend.agent.application.task.port.TaskBudgetStore;
import com.donts.backend.agent.application.task.port.TaskFence;
import com.donts.backend.agent.application.task.port.TaskStreamStore;
import com.donts.backend.agent.infrastructure.engine.EnginePersistencePorts;
import com.donts.backend.agent.infrastructure.engine.ToolSearch;
import com.donts.backend.agent.infrastructure.engine.context.AgentConversationCompactionSummarizer;
import com.donts.backend.agent.infrastructure.engine.mcp.cloud.McpToolDirectory;
import com.donts.backend.agent.infrastructure.engine.model.AgentModelGate;
import com.donts.backend.agent.infrastructure.engine.model.provider.AgentModelFactory;
import com.donts.backend.agent.infrastructure.engine.observability.AgentTracer;
import com.donts.backend.agent.infrastructure.execution.task.BoundedAgentIo;
import com.donts.backend.common.net.OutboundProxyResolver;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import reactor.core.scheduler.Scheduler;
import reactor.core.scheduler.Schedulers;

/** 启动时装配云端共享依赖，模型会话、工具箱和沙箱仍由每次执行单独持有。 */
@Configuration(proxyBeanMethods = false)
public class AgentEngineConfiguration {
  @Bean
  EnginePersistencePorts agentPersistence(
      PersonalMemoryStore memory,
      TaskFence fence,
      TaskBudgetStore budgets,
      TaskStreamStore streams,
      ExecutionHistoryStore history,
      Scheduler agentBlockingScheduler,
      AgentTracer tracer) {
    return EnginePersistencePorts.builder()
        .personalMemory(memory)
        .fence(fence)
        .budgets(budgets)
        .streams(streams)
        .history(history)
        .agentBlockingScheduler(agentBlockingScheduler)
        .tracer(tracer)
        .build();
  }

  @Bean
  ToolSearch toolSearch(
      McpToolDirectory remote, ToolSemanticSearch semantic, Scheduler agentBlockingScheduler) {
    return new ToolSearch(remote, semantic, agentBlockingScheduler);
  }

  @Bean(destroyMethod = "close")
  BoundedAgentIo agentIoExecutor() {
    return new BoundedAgentIo();
  }

  @Bean(destroyMethod = "dispose")
  Scheduler agentBlockingScheduler(BoundedAgentIo executor) {
    return Schedulers.fromExecutorService(executor);
  }

  @Bean
  AgentModelFactory agentModelFactory(ModelAccess access, OutboundProxyResolver proxy) {
    return new AgentModelFactory(access, proxy);
  }

  @Bean
  AgentConversationCompactionSummarizer conversationCompactionSummarizer(
      AgentModelFactory models,
      AgentModelGate gate,
      Scheduler agentBlockingScheduler,
      AgentTracer tracer) {
    return new AgentConversationCompactionSummarizer(models, gate, agentBlockingScheduler, tracer);
  }

  @Bean
  AgentModelGate agentModelGate() {
    return new AgentModelGate();
  }

  @Bean
  LoopProgressGuard loopProgressGuard() {
    return new LoopProgressGuard();
  }
}
