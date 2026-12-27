package com.donts.backend.agent.infrastructure.engine.durable.cloud;

import com.donts.backend.agent.application.task.cloud.TaskCoordinator;
import com.donts.backend.agent.application.task.cloud.dto.TaskQueueWakeRequestedEvent;
import io.agentscope.durable.DurableRuntime;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.concurrent.atomic.AtomicBoolean;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.boot.autoconfigure.condition.ConditionalOnWebApplication;
import org.springframework.context.SmartLifecycle;
import org.springframework.scheduling.TaskScheduler;
import org.springframework.scheduling.annotation.EnableScheduling;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.transaction.event.TransactionalEventListener;

/** Spring 只负责框架启停、业务交接补送及审批到期，不领取执行任务。 */
@Component
@ConditionalOnWebApplication
@ConditionalOnProperty(name = "backend.agent.worker-enabled", matchIfMissing = true)
@EnableScheduling
@RequiredArgsConstructor
@Slf4j
public class CloudRuntimeLifecycle implements SmartLifecycle {
  /** 框架唯一的主调度器。 */
  private final DurableRuntime runtime;

  /** 业务交接补送。 */
  private final List<CloudHandoff> handoffs;

  /** 用户审批有效期。 */
  private final TaskCoordinator tasks;

  /** 脱离刚提交的 Spring 事务再向框架交接。 */
  private final TaskScheduler scheduler;

  /** 合并同一批业务提交产生的唤醒。 */
  private final AtomicBoolean scheduled = new AtomicBoolean();

  /** 停机后不再提交新输入。 */
  private volatile boolean running;

  @Override
  public void start() {
    runtime.start();
    running = true;
  }

  @TransactionalEventListener(fallbackExecution = true)
  public void wake(TaskQueueWakeRequestedEvent event) {
    if (running && scheduled.compareAndSet(false, true)) {
      scheduler.schedule(
          () -> {
            scheduled.set(false);
            if (running) {
              handoffs.forEach(CloudHandoff::flush);
            }
          },
          Instant.now());
    }
  }

  @Scheduled(fixedDelay = 1000)
  public void reconcile() {
    if (running) {
      tasks.expireProposals();
      handoffs.forEach(CloudHandoff::flush);
    }
  }

  @Override
  public boolean isRunning() {
    return running;
  }

  @Override
  public void stop() {
    running = false;
    try {
      if (!runtime.drain(Duration.ofSeconds(15))) {
        log.warn("Agent 停机等待超时，未完成回合将从最近的持久检查点恢复");
      }
    } catch (InterruptedException interrupted) {
      Thread.currentThread().interrupt();
    } finally {
      runtime.close();
    }
  }
}
