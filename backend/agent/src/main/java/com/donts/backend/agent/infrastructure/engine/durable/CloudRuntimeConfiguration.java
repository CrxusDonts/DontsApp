package com.donts.backend.agent.infrastructure.engine.durable;

import com.donts.backend.agent.infrastructure.persistence.task.TaskMapper;
import io.agentscope.durable.DurableRuntime;
import io.agentscope.durable.DurableTypes.ThreadBinding;
import io.agentscope.durable.SessionBackend;
import io.agentscope.extensions.durable.jdbc.PostgresBackend;
import java.time.Duration;
import java.util.List;
import javax.sql.DataSource;
import lombok.extern.slf4j.Slf4j;
import org.springframework.boot.sql.init.dependency.DependsOnDatabaseInitialization;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/** 主回合和后台工作共享同一持久后端，框架自主管理执行槽、续租与失效接管。 */
@Configuration
@Slf4j
public class CloudRuntimeConfiguration {
  @Bean
  CloudCheckpoint.Factory cloudCheckpointFactory(TaskMapper tasks) {
    return CloudCheckpoint.factory(tasks);
  }

  @Bean(destroyMethod = "close")
  @DependsOnDatabaseInitialization
  SessionBackend agentSessionBackend(DataSource dataSource) {
    return PostgresBackend.builder()
        .dataSource(dataSource)
        .onNotificationError(
            (session, error) -> log.warn("Agent 持久通知失败，cause={}", error.getClass().getSimpleName()))
        .build();
  }

  @Bean(destroyMethod = "close")
  DurableRuntime agentDurableRuntime(
      SessionBackend backend,
      CloudTaskAdapter adapter,
      List<DurableRuntime.HarnessModule> modules) {
    ThreadBinding binding = CloudTaskHandoff.BINDING;
    DurableRuntime.Builder builder =
        DurableRuntime.builder()
            .backend(backend)
            .harness(binding.harness(), binding.definitionVersion(), adapter)
            .allowCompletionWakeups(true)
            .parallelism(8)
            .pollInterval(Duration.ofSeconds(1))
            .leaseDuration(Duration.ofSeconds(30))
            .onError(
                (session, error) ->
                    log.warn("Agent 持久执行失败，cause={}", error.getClass().getSimpleName()));
    modules.forEach(builder::harness);
    return builder.build();
  }
}
