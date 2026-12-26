package com.donts.backend.agent.infrastructure.engine.superagent;

import com.donts.backend.agent.application.task.dto.DelegatedAssignment;
import com.donts.backend.agent.infrastructure.engine.delegation.DelegatedScope;
import io.agentscope.core.model.Model;
import io.agentscope.core.tool.AgentTool;
import java.time.Instant;
import java.util.List;
import java.util.Objects;
import java.util.Set;
import lombok.Builder;
import reactor.util.context.Context;

/** 后台分工所需的业务能力。宿主按持久化归属重建权限与预算，不依赖主回合仍在执行。 */
public interface SuperAgentHost {
  /**
   * @param ownerId 来自认证上下文的账号或本机身份
   * @param conversationId 已绑定当前执行端的会话
   * @param taskId 发起这项分工的业务任务
   */
  record Task(String ownerId, String conversationId, String taskId) {}

  /**
   * @param childId 宿主批量准入时生成的稳定子任务标识
   * @param assignment 仅供此项分工读取的内容
   */
  record Assignment(String childId, DelegatedAssignment assignment) {}

  /**
   * @param task 原始业务归属
   * @param childId 宿主分工标识，跨追加指令保持不变
   * @param jobId 官方 start_job 执行标识，跨进程和追加指令保持不变
   */
  record Job(Task task, String childId, String jobId) {}

  /**
   * 每次框架领取一次执行都重新打开。模型和工具由宿主计入同一父预算，须预留主回答额度。
   *
   * @param model 已绑定本次分工预算、请求超时与用量回执的模型
   * @param scope 宿主决定的知识库或工作区只读范围
   * @param allowedTools 冻结授权与当前权限求交后无需审批的工具名
   * @param tools 宿主装配且已计量的只读工具候选
   * @param deadline 绝对截止时刻，重启后不得延长
   * @param release 释放本次领取占用的资源，包含失败、取消和失租路径
   * @param trace 当前执行的隔离追踪上下文，不携带主任务的可变状态
   */
  @Builder
  record Worker(
      Model model,
      DelegatedScope scope,
      Set<String> allowedTools,
      List<AgentTool> tools,
      Instant deadline,
      Runnable release,
      Context trace)
      implements AutoCloseable {
    public Worker {
      Objects.requireNonNull(model);
      Objects.requireNonNull(scope);
      allowedTools = Set.copyOf(allowedTools);
      tools = List.copyOf(tools);
      Objects.requireNonNull(deadline);
      trace = trace == null ? Context.empty() : trace;
    }

    public Worker(
        Model model,
        DelegatedScope scope,
        Set<String> allowedTools,
        List<AgentTool> tools,
        Instant deadline,
        Runnable release) {
      this(model, scope, allowedTools, tools, deadline, release, Context.empty());
    }

    public Worker(
        Model model,
        DelegatedScope scope,
        Set<String> allowedTools,
        List<AgentTool> tools,
        Instant deadline) {
      this(model, scope, allowedTools, tools, deadline, null);
    }

    @Override
    public void close() {
      if (release != null) {
        release.run();
      }
    }

    @Override
    public String toString() {
      return "Worker[redacted]";
    }
  }

  /**
   * @param job 业务归属和后台任务
   * @param turnId 当前这一次执行或追问的框架回合
   * @param status 已映射到既有分工状态
   * @param summary 脱敏后的有界最终正文，不含推理、协议或异常详情
   * @param truncated 最终正文是否经过截断
   */
  record Result(Job job, String turnId, String status, String summary, boolean truncated) {
    /** 宿主以此键幂等记录完成通知。一项分工可以接受多轮追问。 */
    public String wakeId() {
      return "background:" + job.childId() + ":" + turnId;
    }

    @Override
    public String toString() {
      return "Result[turnId=" + turnId + ", status=" + status + "]";
    }
  }

  /** 命令和查询入口复核账号、会话、原任务以及执行端归属。 */
  void authorize(Task task);

  /** 每次领取及请求模型前复核分工归属、停止意图和权限。不得依赖已写回 jobId。 */
  boolean active(Job job);

  /** 按原始业务身份打开一次执行所需的只读工作区及模型。 */
  Worker open(Job job, String turnId);

  /** 记录官方 Job 身份。相同 childId 和 jobId 的通知可以重入。 */
  void accepted(Job job);

  /** 模型轮次从 1 开始，可用 turnId 和 iteration 幂等更新。 */
  void progress(Job job, String turnId, int iteration);

  /** 记录指定子回合的终态，旧回合不得覆盖更新的回合。 */
  void completed(Result result);

  /** 仅在本次终态落库时提供脱敏的完整正文，不将超长内容写进主线程唤醒命令。 */
  default void completed(Result result, String fullText) {
    completed(result);
  }

  /** 以 wakeId 幂等向原会话投递完成事件。由宿主核对主回答许可和预算。 */
  void wake(Result result);
}
