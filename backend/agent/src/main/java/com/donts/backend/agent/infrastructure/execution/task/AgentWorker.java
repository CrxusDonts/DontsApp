package com.donts.backend.agent.infrastructure.execution.task;

import com.donts.backend.agent.application.execution.cloud.TaskRunner;
import com.donts.backend.agent.application.execution.port.RunControl;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.TaskStreamStore;
import java.util.concurrent.atomic.AtomicReference;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;
import reactor.core.publisher.Mono;
import reactor.core.publisher.Sinks;

/** 在框架提供的执行线程中处理一次产品运行，提供有序流及可撤销的预算与会话控制。 */
@Component
@RequiredArgsConstructor
public class AgentWorker {
  /** 流式增量持久化端口。 */
  private final TaskStreamStore streams;

  /** 应用层唯一任务执行与交付编排入口。 */
  private final TaskRunner taskRunner;

  /** 阻塞模型调用期间独立检查撤权和预算。 */
  private final AgentRunGuard guard;

  public void execute(RunLease lease, Runnable control, Runnable verifyOwnership) {
    AtomicReference<String> stopReason = new AtomicReference<>();
    Sinks.One<Void> cancellation = Sinks.one();
    Thread worker = Thread.currentThread();
    AgentRunGuard.Handle stopGuard =
        guard.start(
            lease,
            control,
            reason -> {
              stopReason.compareAndSet(null, reason);
              cancellation.tryEmitEmpty();
              worker.interrupt();
            });
    BatchedStream stream = new BatchedStream(streams, lease);
    RunControl runControl =
        new RunControl() {
          @Override
          public boolean keepRunning() {
            return stopReason.get() == null && !worker.isInterrupted();
          }

          @Override
          public Mono<Void> cancelSignal() {
            return cancellation.asMono();
          }
        };
    try {
      taskRunner.run(
          lease,
          stream,
          runControl,
          () -> {
            stopGuard.close();
            // PostgreSQL 驱动不应在带中断标记的虚拟线程中提交。清除后重新读取框架权威状态。
            Thread.interrupted();
            verifyOwnership.run();
          },
          stream::close,
          stream::discard,
          stopReason::get);
    } finally {
      stopGuard.close();
      stream.discard();
    }
  }
}
