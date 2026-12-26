package com.donts.backend.agent.infrastructure.engine.durable;

import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.agent.infrastructure.persistence.task.TaskHandoffRow;
import com.donts.backend.agent.infrastructure.persistence.task.TaskMapper;
import io.agentscope.durable.DurableJson;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.Signal;
import io.agentscope.durable.DurableTypes.ThreadBinding;
import io.agentscope.durable.DurableTypes.TurnReceipt;
import io.agentscope.durable.SessionBackend;
import java.util.List;
import java.util.Optional;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Component;

/** 同步已提交的业务意图。交接重试复用回合受理键，执行调度完全由框架持有。 */
@Component
@RequiredArgsConstructor
@Slf4j
public class CloudTaskHandoff implements CloudHandoff {
  /** 提案批次决断完成或外部回执到达的恢复信号。 */
  static final String DECISION = "x.donts.decision";

  /** 运行定义与检查点版本在首次创建会话时固定。 */
  static final ThreadBinding BINDING = new ThreadBinding("donts-cloud", "1", "donts-task-v1");

  /** 业务交接标记。 */
  private final TaskMapper tasks;

  /** 由本机所有云端回合共享的框架后端。 */
  private final SessionBackend backend;

  @Override
  public void flush() {
    String after = "";
    List<TaskHandoffRow> page;
    do {
      page = tasks.pendingHandoffs(after);
      String failed = null;
      for (TaskHandoffRow row : page) {
        after = row.conversationId();
        if (after.equals(failed)) {
          continue;
        }
        try {
          publishAndConfirm(row);
        } catch (RuntimeException unavailable) {
          // 只保留失败会话的后续输入。其他会话（包括下一页）继续使用各自的幂等键交接。
          failed = after;
          log.warn(
              "Agent 回合交接暂未确认，taskId={}, cause={}",
              row.id(),
              unavailable.getClass().getSimpleName());
        }
      }
    } while (page.size() >= TaskMapper.HANDOFF_PAGE_SIZE);
  }

  /** 调用方持有原会话锁。任何先入库的用户输入交接失败时，后台接续也由框架保留待重试。 */
  void wake(SessionKey session, CloudTaskInput input) {
    for (TaskHandoffRow row :
        tasks.pendingConversationHandoffs(session.namespace(), session.sessionId())) {
      publishAndConfirm(row);
    }
    DurableTurns.open(backend, session, BINDING).submit(input.wakeId(), input);
  }

  private void publishAndConfirm(TaskHandoffRow row) {
    publish(row);
    tasks.acknowledgeHandoff(row);
  }

  private void publish(TaskHandoffRow task) {
    // 1. 准入输入只带任务身份。模型、工具权限、会话及目标都在运行绑定时从业务库重读。
    SessionKey session = new SessionKey(task.ownerId(), task.conversationId());
    DurableTurns turns = DurableTurns.open(backend, session, BINDING);
    TaskStatus status = TaskStatus.fromCode(task.status());
    String requestId =
        task.wakeId() == null ? requestId(task.id(), task.budgetEpoch()) : task.wakeId();
    if (task.superseded() || status == TaskStatus.CANCELLED) {
      turns.cancel(requestId);
      return;
    }
    Optional<TurnReceipt> admitted = turns.admission(requestId);
    if (status == TaskStatus.BLOCKED || status == TaskStatus.COMPLETED) {
      admitted.ifPresent(receipt -> notifyDecision(task, receipt));
      return;
    }

    // 2. 显式恢复开启新预算周期。此前若恰好在待批终结与交接间崩溃，旧队首仍需唤醒收尾。
    if (task.budgetEpoch() > 1 && admitted.isEmpty()) {
      int previous = task.budgetEpoch() - 1;
      String lastWake = tasks.lastWake(task.ownerId(), task.id(), previous);
      turns
          .admission(lastWake == null ? requestId(task.id(), previous) : lastWake)
          .ifPresent(receipt -> notifyDecision(task, receipt));
    }
    if (admitted.isEmpty()) {
      if (task.wakeId() != null) {
        throw new IllegalStateException("Missing accepted background turn");
      }
      turns.submit(requestId, new CloudTaskInput(task.id(), task.budgetEpoch()));
    } else if (status == TaskStatus.STOPPING) {
      turns.cancel(requestId);
    } else if (status == TaskStatus.QUEUED && task.fence() > 0) {
      notifyDecision(task, admitted.get());
    }
  }

  private void notifyDecision(TaskHandoffRow task, TurnReceipt receipt) {
    if (backend.turn(receipt.thread(), receipt.turnId()).status().terminal()) {
      return;
    }
    String id = "decision:" + task.id() + ":" + task.fence() + ":" + task.goalRevision();
    Signal signal = new Signal(id, DECISION, DurableJson.value(task.goalRevision()));
    backend.signal(receipt.thread(), receipt.turnId(), signal);
  }

  static String requestId(String taskId, int budgetEpoch) {
    return taskId + ":" + budgetEpoch;
  }
}
