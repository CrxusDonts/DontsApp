package com.donts.backend.agent.infrastructure.engine.superagent;

import com.donts.backend.agent.application.execution.TraceText;
import com.donts.backend.agent.domain.task.delegation.DelegatedAssignment;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Assignment;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Job;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Result;
import com.donts.backend.agent.infrastructure.engine.superagent.SuperAgentHost.Task;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import io.agentscope.durable.DelegatedJobExecutor;
import io.agentscope.durable.DurableException;
import io.agentscope.durable.DurableJson;
import io.agentscope.durable.DurableMessages;
import io.agentscope.durable.DurableMessages.Input;
import io.agentscope.durable.DurableRuntime.HarnessBundle;
import io.agentscope.durable.DurableRuntime.HarnessModule;
import io.agentscope.durable.DurableTypes.ExecutionRequest;
import io.agentscope.durable.DurableTypes.JobAction;
import io.agentscope.durable.DurableTypes.JobCommand;
import io.agentscope.durable.DurableTypes.JobView;
import io.agentscope.durable.DurableTypes.Lease;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.ThreadBinding;
import io.agentscope.durable.DurableTypes.ThreadKey;
import io.agentscope.durable.DurableTypes.ThreadSpec;
import io.agentscope.durable.DurableTypes.TurnReceipt;
import io.agentscope.durable.DurableTypes.WaitCondition;
import io.agentscope.durable.SessionBackend;
import io.agentscope.durable.TransactionalSessionBackend;
import io.agentscope.durable.codec.agentscope.AgentScopeCheckpointCodec;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.Supplier;
import java.util.stream.Collectors;
import lombok.RequiredArgsConstructor;
import org.apache.commons.lang3.StringUtils;

/** 两端共享一个宿主内的 DurableRuntime。主线程独立接收新消息，每个原任务使用专属后台路由线程。 */
@RequiredArgsConstructor
public final class SuperAgentJobs implements HarnessModule {
  /** 已取得可供主模型读取的成功结果。 */
  private static final String SUCCEEDED = "succeeded";

  /** 路由线程不与主会话或其他业务任务共用命令命名空间。 */
  private static final String THREAD_PREFIX = "jobs-";

  /** 对主模型和展示层公开的正文码点上限。 */
  private static final int MAX_SUMMARY = 4000;

  /** 已准入批次与持久化回执共用的操作键前缀。 */
  private static final String ADMISSION_PREFIX = "start:";

  /** 单次追加指令的码点上限。 */
  private static final int MAX_INSTRUCTION = 4096;

  /** 与当前宿主的主会话共用同一份持久化会话存储。 */
  private final SessionBackend backend;

  /** 原始任务归属、业务预算和最终消息的持有方。 */
  private final SuperAgentHost host;

  /** 仅在首次交接或只读回执投递失败时需要用持久化 Job 核对。 */
  private final AtomicBoolean readRecoveryNeeded = new AtomicBoolean(true);

  @Override
  public HarnessBundle bind(SessionBackend storage, boolean allowCompletionWakeups) {
    if (storage != backend || !allowCompletionWakeups) {
      throw new IllegalArgumentException("Background jobs require the host backend and wakeups");
    }
    return SuperAgentRouter.module(backend, host, this::afterWorker);
  }

  /** 只提交宿主已原子准入的分工，返回顺序与输入一致，不等待模型或阻塞调度槽位。 */
  public List<Job> start(Task task, String callId, List<Assignment> assigned) {
    host.authorize(task);
    if (StringUtils.isBlank(callId)
        || assigned == null
        || assigned.isEmpty()
        || assigned.size() > DelegatedAssignment.MAX_BATCH
        || assigned.stream()
            .anyMatch(
                item ->
                    item == null
                        || StringUtils.isBlank(item.childId())
                        || item.assignment() == null
                        || StringUtils.isBlank(item.assignment().goal()))
        || assigned.stream().map(Assignment::childId).distinct().count() != assigned.size()) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    ThreadKey key = thread(task);
    ThreadBinding binding =
        new ThreadBinding(
            SuperAgentRouter.NAME,
            SuperAgentRouter.VERSION,
            AgentScopeCheckpointCodec.STATE_VERSION);
    ThreadSpec spec = new ThreadSpec(key, binding);
    SuperAgentRouter.Batch batch = new SuperAgentRouter.Batch(assigned);
    TurnReceipt receipt =
        command(
            () -> {
              backend.createThread(spec);
              return backend.submit(
                  key,
                  ADMISSION_PREFIX + callId,
                  DurableJson.value(Input.text(JsonUtils.toJson(batch))));
            });
    return batch.items().stream().map(item -> job(key, receipt.turnId(), item.childId())).toList();
  }

  /** 本机从原分工的持久化标识重建已准入批次，缺失时不补造任务或操作。 */
  public Optional<List<Job>> admitted(Task task, String callId, List<String> childIds) {
    host.authorize(task);
    if (StringUtils.isBlank(callId)
        || childIds == null
        || childIds.isEmpty()
        || childIds.size() > DelegatedAssignment.MAX_BATCH
        || childIds.stream().anyMatch(StringUtils::isBlank)
        || childIds.stream().distinct().count() != childIds.size()) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    ThreadKey key = thread(task);
    try {
      return backend
          .admission(key, ADMISSION_PREFIX + callId)
          .map(receipt -> childIds.stream().map(id -> job(key, receipt.turnId(), id)).toList());
    } catch (DurableException error) {
      if (error.code() == DurableException.Code.NOT_FOUND) {
        return Optional.empty();
      }
      throw businessError(error);
    }
  }

  /** 框架已持久化等待条件时立即提交只读失败。数据库不可用时由宿主在原交接点补送。 */
  private void afterWorker(Lease lease) {
    try {
      SuperAgentWorker.reconcileRead(backend, lease.thread(), lease.turnId());
    } catch (RuntimeException failure) {
      readRecoveryNeeded.set(true);
      throw failure;
    }
  }

  /** 仅用于云端交接，既有任务重启或只读回执丢失时核对，平时不查询分工。 */
  public void recoverReads(Runnable reconcile) {
    if (!readRecoveryNeeded.getAndSet(false)) {
      return;
    }
    try {
      reconcile.run();
    } catch (RuntimeException failure) {
      readRecoveryNeeded.set(true);
      throw failure;
    }
  }

  /** 重启时补交已确认的读取中断，仅处理本模块注册的只读 Job。 */
  public void reconcileRead(Job job) {
    host.authorize(job.task());
    ThreadKey owner = thread(job.task());
    try {
      JobView view = backend.job(owner, job.jobId(), null);
      if (view.waiting() != null
          && WaitCondition.NATIVE_TOOL_RECONCILIATION.equals(view.waiting().key())) {
        requireMatch(job);
        SuperAgentWorker.reconcileRead(backend, view.child().thread(), view.child().turnId());
      }
    } catch (DurableException error) {
      if (error.code() != DurableException.Code.NOT_FOUND) {
        throw businessError(error);
      }
    }
  }

  static Job job(ThreadKey key, String turnId, String childId) {
    String id = TransactionalSessionBackend.executionId(key, turnId, childId);
    return new Job(task(key), childId, id);
  }

  /** 同时校验业务归属、子任务标识和官方 Job 身份。 */
  public Result get(Job job) {
    host.authorize(job.task());
    return command(
        () -> {
          requireMatch(job);
          return project(job, backend.job(thread(job.task()), job.jobId(), null));
        });
  }

  /** 仅向当前运行回合追加指令。完成争用返回操作冲突，不擅自再开一轮。 */
  public String steer(Job job, String requestId, String input) {
    host.authorize(job.task());
    if (StringUtils.isAnyBlank(requestId, input)
        || input.codePointCount(0, input.length()) > MAX_INSTRUCTION) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    return command(
        () -> {
          requireMatch(job);
          ThreadKey key = thread(job.task());
          String turnId = backend.job(key, job.jobId(), null).child().turnId();
          JobCommand instruction =
              new JobCommand(requestId, job.jobId(), JobAction.STEER, turnId, Input.text(input));
          return backend.commandJob(key, instruction).child().turnId();
        });
  }

  /** 先由宿主持久化停止意图，再请求框架中断已启动的模型。尚未领取的分工会在打开模型前复核。 */
  public void cancel(Job job, String requestId) {
    host.authorize(job.task());
    if (StringUtils.isBlank(requestId)) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    try {
      requireMatch(job);
      JobCommand stop = new JobCommand(requestId, job.jobId(), JobAction.CANCEL, null, null);
      backend.commandJob(thread(job.task()), stop);
      // 官方等待只读证据时取消也不能越过该屏障。
      reconcileRead(job);
    } catch (DurableException error) {
      if (error.code() != DurableException.Code.NOT_FOUND || host.active(job)) {
        throw businessError(error);
      }
    }
  }

  private void requireMatch(Job job) {
    if (!job.equals(identity(backend, thread(job.task()), job.jobId()))) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
  }

  static ThreadKey thread(Task task) {
    SessionKey session = new SessionKey(task.ownerId(), task.conversationId());
    return new ThreadKey(session, THREAD_PREFIX + task.taskId());
  }

  static Task task(ThreadKey key) {
    if (!key.threadId().startsWith(THREAD_PREFIX)) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
    return new Task(
        key.session().namespace(),
        key.session().sessionId(),
        key.threadId().substring(THREAD_PREFIX.length()));
  }

  static Job identity(SessionBackend backend, ThreadKey key, String id) {
    ExecutionRequest request = backend.execution(key, id).request();
    if (!key.equals(request.thread())
        || !DelegatedJobExecutor.START.equals(request.call().name())
        || !SuperAgentRouter.READER.equals(request.call().arguments().path("agent").asText())) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
    return new Job(task(key), request.call().callId(), id);
  }

  static Result result(SessionBackend backend, ThreadKey key, String id, String turnId) {
    Job job = identity(backend, key, id);
    return project(job, backend.job(key, id, turnId));
  }

  private static Result project(Job job, JobView view) {
    String status =
        switch (view.status()) {
          case CANCELLED -> "cancelled";
          case FAILED, CONVERTED -> "failed";
          case SUCCEEDED -> SUCCEEDED;
          default -> "running";
        };
    String text = SUCCEEDED.equals(status) ? outputText(view) : "";
    if (SUCCEEDED.equals(status) && (text.isBlank() || "(No response)".equals(text))) {
      status = "failed";
      text = "";
    }
    boolean truncated = text.codePointCount(0, text.length()) > MAX_SUMMARY;
    String summary = truncated ? text.substring(0, text.offsetByCodePoints(0, MAX_SUMMARY)) : text;
    return new Result(job, view.child().turnId(), status, summary, truncated);
  }

  static String outputText(JobView view) {
    String text = "";
    if (view.output() != null && !view.output().isNull()) {
      DurableMessages.Message message =
          DurableJson.convert(view.output(), DurableMessages.Message.class);
      text =
          TraceText.scrub(
                  message.content().stream()
                      .filter(DurableMessages.Text.class::isInstance)
                      .map(DurableMessages.Text.class::cast)
                      .map(DurableMessages.Text::text)
                      .collect(Collectors.joining()))
              .strip();
    }
    return text;
  }

  private static <T> T command(Supplier<T> operation) {
    try {
      return operation.get();
    } catch (DurableException error) {
      throw businessError(error);
    }
  }

  private static BusinessException businessError(DurableException error) {
    return new BusinessException(
        switch (error.code()) {
          case NOT_FOUND -> ErrorCode.NOT_FOUND;
          case INVALID -> ErrorCode.INVALID_INPUT;
          case CONFLICT, FENCED -> ErrorCode.OPERATION_CONFLICT;
          default -> ErrorCode.DEPENDENCY_UNAVAILABLE;
        });
  }
}
