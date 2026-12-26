package com.donts.backend.agent.infrastructure.engine.superagent;

import com.donts.backend.agent.application.execution.TraceText;
import com.donts.backend.agent.application.task.dto.DelegatedAssignment;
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
import io.agentscope.durable.DurableTypes.JobPage;
import io.agentscope.durable.DurableTypes.JobView;
import io.agentscope.durable.DurableTypes.SessionKey;
import io.agentscope.durable.DurableTypes.ThreadBinding;
import io.agentscope.durable.DurableTypes.ThreadKey;
import io.agentscope.durable.DurableTypes.ThreadSpec;
import io.agentscope.durable.DurableTypes.TurnReceipt;
import io.agentscope.durable.SessionBackend;
import io.agentscope.durable.TransactionalSessionBackend;
import java.util.ArrayList;
import java.util.List;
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

  /** 单次追加指令的码点上限。 */
  private static final int MAX_INSTRUCTION = 4096;

  /** 与当前宿主的主会话共用同一份持久化会话存储。 */
  private final SessionBackend backend;

  /** 原始任务归属、业务预算和最终消息的持有方。 */
  private final SuperAgentHost host;

  @Override
  public HarnessBundle bind(SessionBackend storage, boolean allowCompletionWakeups) {
    if (storage != backend || !allowCompletionWakeups) {
      throw new IllegalArgumentException("Background jobs require the host backend and wakeups");
    }
    return SuperAgentRouter.module(backend, host);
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
        new ThreadBinding(SuperAgentRouter.NAME, SuperAgentRouter.VERSION, SuperAgentRouter.STATE);
    ThreadSpec spec = new ThreadSpec(key, binding);
    SuperAgentRouter.Batch batch = new SuperAgentRouter.Batch(assigned);
    TurnReceipt receipt =
        command(
            () -> {
              backend.createThread(spec);
              return backend.submit(
                  key, "start:" + callId, DurableJson.parse(JsonUtils.toJson(batch)));
            });
    return batch.items().stream()
        .map(
            item ->
                new Job(
                    task,
                    item.childId(),
                    TransactionalSessionBackend.executionId(key, receipt.turnId(), item.childId())))
        .toList();
  }

  /** 列举本任务的官方 Job 最新回合。公开数据不包含工具载荷和原始异常。 */
  public List<Result> list(Task task) {
    host.authorize(task);
    ThreadKey key = thread(task);
    List<Result> results = new ArrayList<>();
    String cursor = null;
    do {
      JobPage page;
      try {
        page = backend.jobs(key, null, cursor, 32);
      } catch (DurableException error) {
        if (error.code() == DurableException.Code.NOT_FOUND && results.isEmpty()) {
          return List.of();
        }
        throw businessError(error);
      }
      for (JobView job : page.items()) {
        results.add(command(() -> result(backend, key, job.jobId(), job.child().turnId())));
      }
      cursor = page.cursor();
    } while (cursor != null);
    return List.copyOf(results);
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
    return update(job, requestId, input, JobAction.STEER);
  }

  /** 显式在同一只读上下文内追问，保留原任务身份和预算限制。 */
  public String enqueue(Job job, String requestId, String input) {
    return update(job, requestId, input, JobAction.ENQUEUE);
  }

  private String update(Job job, String requestId, String input, JobAction action) {
    host.authorize(job.task());
    if (StringUtils.isAnyBlank(requestId, input)
        || input.codePointCount(0, input.length()) > MAX_INSTRUCTION) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    return command(
        () -> {
          requireMatch(job);
          ThreadKey key = thread(job.task());
          String turnId =
              action == JobAction.STEER
                  ? backend.job(key, job.jobId(), null).child().turnId()
                  : null;
          JobCommand instruction =
              new JobCommand(requestId, job.jobId(), action, turnId, Input.text(input));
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
        || !DelegatedJobExecutor.START.equals(request.call().name())) {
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
