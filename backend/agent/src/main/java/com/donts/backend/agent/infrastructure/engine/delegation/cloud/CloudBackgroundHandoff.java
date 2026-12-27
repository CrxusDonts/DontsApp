package com.donts.backend.agent.infrastructure.engine.delegation.cloud;

import com.donts.backend.agent.application.task.cloud.port.DelegatedInstructions;
import com.donts.backend.agent.application.task.dto.DelegatedTaskView;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.DelegatedRunCancellation;
import com.donts.backend.agent.domain.task.delegation.DelegatedAssignment;
import com.donts.backend.agent.infrastructure.engine.durable.cloud.CloudHandoff;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Assignment;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Job;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Task;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentJobs;
import com.donts.backend.agent.infrastructure.persistence.task.BackgroundJobMapper;
import com.donts.backend.agent.infrastructure.persistence.task.BackgroundJobRow;
import com.donts.backend.agent.infrastructure.persistence.task.DelegatedTaskMapper;
import com.donts.backend.agent.infrastructure.persistence.task.DelegatedTaskRow;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.identity.api.ExecutionIdentity;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Component;

/** 跨业务事务与官方 Job 的幂等交接。只补交尚未确认的消息，不接管排队、重试或租约。 */
@Component
@RequiredArgsConstructor
@Slf4j
public class CloudBackgroundHandoff
    implements CloudHandoff, DelegatedRunCancellation, DelegatedInstructions {
  /** 分工身份和持久化交接标记。 */
  private final BackgroundJobMapper bindings;

  /** 读取分工的用户可见状态。 */
  private final DelegatedTaskMapper delegated;

  /** 与主模型共用同一运行时的 Job 入口。 */
  private final SuperAgentJobs jobs;

  /** 原执行设备仍有权调用该会话的模型。 */
  private final ExecutionIdentity identity;

  void start(RunLease lease, List<DelegatedTaskView> views) {
    // 新分工可能与上次仍待交接的分工混合，按各自原始批次幂等提交。
    Set<String> submitted = new HashSet<>();
    for (DelegatedTaskView view : views) {
      BackgroundJobRow row = bindings.owned(lease.ownerId(), lease.taskId(), view.id());
      if (row != null
          && row.jobId() == null
          && "running".equals(row.status())
          && submitted.add(row.dispatchId())) {
        submit(row);
      }
    }
  }

  @Override
  public void flush() {
    String after = "";
    List<String> stops;
    do {
      stops = bindings.pendingStops(after);
      for (String childId : stops) {
        after = childId;
        cancel(childId);
      }
    } while (stops.size() == BackgroundJobMapper.PAGE_SIZE);
    after = "";
    List<BackgroundJobRow> page;
    do {
      page = bindings.pending(after);
      for (BackgroundJobRow row : page) {
        // 即便同批成员跨页，按交接号读取原批次即可恢复全部成员。
        if (!after.equals(row.dispatchId())) {
          after = row.dispatchId();
          submit(row);
        }
      }
    } while (page.size() == BackgroundJobMapper.PAGE_SIZE);
    try {
      jobs.recoverReads(this::recoverReads);
    } catch (RuntimeException unavailable) {
      log.warn("只读中断回执待补送，错误类型={}", unavailable.getClass().getSimpleName());
    }
  }

  private void recoverReads() {
    String after = "";
    RuntimeException unavailable = null;
    List<BackgroundJobRow> page;
    do {
      page = bindings.confirmed(after);
      for (BackgroundJobRow row : page) {
        after = row.childId();
        try {
          jobs.reconcileRead(new Job(task(row), row.childId(), row.jobId()));
        } catch (RuntimeException failure) {
          // 任一会话暂时不可读时仍推进到下一页，最终由同一交接点重试。
          unavailable = failure;
        }
      }
    } while (page.size() == BackgroundJobMapper.PAGE_SIZE);
    if (unavailable != null) {
      throw unavailable;
    }
  }

  private void submit(BackgroundJobRow row) {
    try {
      // 无论已有多少项先行领取或停止，重放都必须保持同一操作键首次提交的完整正文与顺序。
      List<Assignment> batch =
          bindings.batch(row.ownerId(), row.taskId(), row.dispatchId()).stream()
              .map(
                  item ->
                      new Assignment(
                          item.id(),
                          new DelegatedAssignment(item.goal(), item.contextText(), item.role())))
              .toList();
      jobs.start(task(row), row.dispatchId(), batch);
    } catch (RuntimeException failure) {
      log.warn("分工交接待补送，批次={}，错误类型={}", row.dispatchId(), failure.getClass().getSimpleName());
    }
  }

  @Override
  public void cancel(String childId) {
    BackgroundJobRow row = bindings.stopping(childId);
    if (row == null || row.jobId() == null) {
      return;
    }
    try {
      Job job = new Job(task(row), childId, row.jobId());
      jobs.cancel(job, "stop:" + childId);
      bindings.stopped(childId, row.jobId());
    } catch (RuntimeException failure) {
      log.warn("分工停止待补送，分工={}，错误类型={}", childId, failure.getClass().getSimpleName());
    }
  }

  @Override
  public DelegatedTaskView steer(
      String ownerId, String taskId, String childId, String operationId, String content) {
    BackgroundJobRow row = bindings.owned(ownerId, taskId, childId);
    if (row == null) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
    // 已成功时只可能命中相同操作的官方回执。框架会在接收新指令前原子拒绝任何终态回合。
    if (row.jobId() == null || !row.acceptsSteerReceipt(identity)) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    Job job = new Job(task(row), childId, row.jobId());
    try {
      jobs.steer(job, "steer:" + childId + ":" + operationId, content);
    } catch (BusinessException failure) {
      if (failure.getCode() == ErrorCode.NOT_FOUND) {
        throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
      }
      throw failure;
    }
    DelegatedTaskRow latest = delegated.findOwned(ownerId, taskId, childId);
    if (latest == null) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
    return latest.view();
  }

  private Task task(BackgroundJobRow row) {
    return new Task(row.ownerId(), row.conversationId(), row.taskId());
  }
}
