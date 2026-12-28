package com.donts.backend.agent.local;

import com.donts.backend.agent.application.execution.dto.EngineRunResult;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.approval.ApprovalState;
import com.donts.backend.agent.domain.approval.ApprovalState.Outcome;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.infrastructure.engine.RunBindings;
import com.donts.backend.agent.infrastructure.engine.checkpoint.ApprovalRequiredException;
import com.donts.backend.agent.local.Conversation.Effect;
import com.donts.backend.agent.local.Conversation.Turn;
import com.donts.backend.agent.local.workspace.WorkspaceApproval;
import com.donts.backend.agent.local.workspace.WorkspaceRequest;
import com.donts.backend.common.json.JsonUtils;
import io.agentscope.core.message.ContentBlock;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolResultState;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.tool.AgentTool;
import io.agentscope.core.tool.ToolCallParam;
import io.agentscope.core.tool.ToolSuspendException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.UUID;
import java.util.function.BooleanSupplier;
import lombok.RequiredArgsConstructor;

/** AgentScope 冻结参数和挂起工具。本机只记录用户决定，在新执行权内核对原调用后派发一次。 */
@RequiredArgsConstructor
final class LocalApprovals implements WorkspaceApproval, RunBindings.Approvals {
  /** 本机审批状态变更事件与字段名。 */
  private static final String EFFECT = "effect";

  /** 回合账本与流输出共用一把写锁。外部 IO 和用户等待均不占用该锁。 */
  private final LocalRun run;

  /** 完整预览只保留在当前授权的进程内。冷启动后用冻结参数重新预检。 */
  private final Map<String, String> previews = new HashMap<>();

  /** 挂起已提交给 Durable 后才允许显示和决定。 */
  private String published;

  /** 只有 Durable 执行期间持有。读取时同时核对租约和停止请求。 */
  private BooleanSupplier stopping;

  /** 仅允许执行本次从受控检查点取出的调用。 */
  private String resolving;

  void acquire(BooleanSupplier control) {
    synchronized (run) {
      stopping = control;
      published = null;
    }
  }

  void release() {
    synchronized (run) {
      stopping = null;
      resolving = null;
    }
  }

  private void verify() {
    run.assertActive(run.lease());
    if (stopping == null || stopping.getAsBoolean()) {
      throw new LocalFailure(LocalFailure.EXPIRED);
    }
  }

  private Optional<Effect> undecided() {
    return run.turn().effects().stream()
        .filter(e -> e.approval() == ApprovalState.PENDING && e.approved() == null)
        .findFirst();
  }

  private Optional<Effect> effect(String callId) {
    return run.turn().effects().stream().filter(e -> callId.equals(e.callId())).findFirst();
  }

  @Override
  public String basis(String callId, String tool, String path) {
    synchronized (run) {
      return callId == null
          ? null
          : effect(callId)
              .filter(
                  e ->
                      e.approval() == ApprovalState.PENDING
                          && e.tool().equals(tool)
                          && e.path().equals(path))
              .map(Effect::basis)
              .orElse(null);
    }
  }

  @Override
  public boolean confirm(WorkspaceRequest request) {
    synchronized (run) {
      verify();
      Effect proposal = effect(request.callId()).orElse(null);
      if (proposal == null) {
        if (resolving != null) {
          throw new LocalFailure(LocalFailure.EXPIRED);
        }
        proposal = Effect.pending(UUID.randomUUID().toString(), request);
        List<Effect> effects = new ArrayList<>(run.turn().effects());
        effects.add(proposal);
        Turn paused =
            run.snapshot().toBuilder().status(Conversation.AWAITING).effects(effects).build();
        run.recordEffect(paused, null);
      } else if (proposal.approval() != ApprovalState.PENDING
          || !request.callId().equals(resolving)
          || !proposal.tool().equals(request.tool())
          || !proposal.digest().equals(request.digest())) {
        throw new LocalFailure(LocalFailure.EXPIRED);
      }
      if (proposal.approved() == null) {
        previews.put(proposal.id(), request.preview());
        throw new ToolSuspendException("approval:" + proposal.id());
      }
      ApprovalState.Decision decision =
          proposal.approval().decide(proposal.approved(), false, false);
      change(proposal, decision.next(), null, null);
      return decision == ApprovalState.Decision.EXECUTE;
    }
  }

  @Override
  public Optional<EngineRunResult.PausedForDecision> pending(
      RunLease lease, List<ToolUseBlock> calls) {
    synchronized (run) {
      run.assertActive(lease);
      Effect proposal =
          undecided()
              .filter(
                  effect -> calls.stream().anyMatch(call -> effect.callId().equals(call.getId())))
              .orElseThrow(() -> new LocalFailure(LocalFailure.EXPIRED));
      return Optional.of(
          new EngineRunResult.PausedForDecision(proposal.id(), proposal.tool(), "等待本机审批"));
    }
  }

  boolean parked() {
    synchronized (run) {
      return published != null;
    }
  }

  void publish() {
    synchronized (run) {
      if (run.keepRunning()) {
        published = undecided().map(Effect::id).orElse(null);
        visible().ifPresent(event -> run.emit("approval", event));
      }
    }
  }

  Optional<Map<String, Object>> visible() {
    synchronized (run) {
      return undecided()
          .filter(
              e -> run.keepRunning() && e.id().equals(published) && previews.containsKey(e.id()))
          .map(
              e -> {
                Map<String, Object> details = new LinkedHashMap<>();
                details.put("approvalId", e.id());
                details.put("tool", e.tool());
                details.put("path", e.path());
                details.put("preview", previews.get(e.id()));
                if (AgentToolNames.EXECUTE.equals(e.tool())) {
                  details.put(Conversation.COMMAND_MODE, run.turn().input().commandMode());
                  e.describeScope(details);
                }
                return Map.copyOf(details);
              });
    }
  }

  /** 唤醒受理和决定落盘都成功后才撤下预览。执行仍需持有租约并重新核对冻结参数。 */
  void decide(String id, boolean approved, BooleanSupplier wake) {
    synchronized (run) {
      Effect proposal =
          undecided()
              .filter(e -> e.id().equals(id) && id.equals(published) && run.keepRunning())
              .orElseThrow(() -> new LocalFailure(LocalFailure.EXPIRED));
      if (!wake.getAsBoolean()) {
        throw new LocalFailure(LocalFailure.EXPIRED);
      }
      Effect decision = proposal.toBuilder().approved(approved).build();
      run.recordDecision(replacing(decision));
      published = null;
      previews.remove(id);
    }
  }

  /** 重启时没有预览的请求只允许重新预检。整批决定收齐后按框架原始顺序返回工具结果。 */
  @Override
  public List<ContentBlock> receipts(
      RunLease lease, List<ToolUseBlock> calls, List<AgentTool> tools) {
    run.assertActive(lease);
    Map<String, ToolResultBlock> restored = new HashMap<>();
    for (ToolUseBlock call : calls) {
      Effect proposal = required(call);
      if (proposal.approval() == ApprovalState.PENDING && proposal.approved() == null) {
        if (!previews.containsKey(proposal.id())) {
          try {
            restored.put(call.getId(), invoke(call, tools));
          } catch (ToolSuspendException pending) {
            throw new ApprovalRequiredException();
          }
        } else {
          throw new ApprovalRequiredException();
        }
      }
    }
    List<ContentBlock> results = new ArrayList<>();
    for (ToolUseBlock call : calls) {
      Effect proposal = required(call);
      ToolResultBlock receipt = restored.get(call.getId());
      if (receipt == null) {
        receipt =
            proposal.approval() == ApprovalState.PENDING
                ? invoke(call, tools)
                : recorded(proposal, call);
      }
      results.add(receipt);
    }
    return List.copyOf(results);
  }

  private Effect required(ToolUseBlock call) {
    synchronized (run) {
      verify();
      return effect(call.getId())
          .filter(
              e ->
                  e.tool().equals(call.getName())
                      || ("mcp_discover".equals(e.tool())
                          && AgentToolNames.TOOL_SEARCH.equals(call.getName())))
          .orElseThrow(() -> new LocalFailure(LocalFailure.UNCERTAIN));
    }
  }

  private ToolResultBlock invoke(ToolUseBlock call, List<AgentTool> tools) {
    AgentTool tool =
        tools.stream()
            .filter(t -> t.getName().equals(call.getName()))
            .findFirst()
            .orElseThrow(() -> new LocalFailure(LocalFailure.EXPIRED));
    synchronized (run) {
      verify();
      resolving = call.getId();
    }
    try {
      ToolCallParam input =
          ToolCallParam.builder().toolUseBlock(call).input(call.getInput()).build();
      ToolResultBlock result = Objects.requireNonNull(tool.callAsync(input).block());
      synchronized (run) {
        Effect after = required(call);
        // 文件、记忆或远端目录版本已变化。工具在到达 confirm 前就能明确拒绝。
        if (after.approval() == ApprovalState.PENDING) {
          change(after, ApprovalState.CONFLICTED, null, null);
        }
      }
      return result.withIdAndName(call.getId(), call.getName());
    } finally {
      synchronized (run) {
        resolving = null;
      }
    }
  }

  private static ToolResultBlock recorded(Effect effect, ToolUseBlock call) {
    if (effect.approval().uncertain()) {
      throw new LocalFailure(LocalFailure.UNCERTAIN);
    }
    String status = effect.status() == null ? effect.state() : effect.status();
    String text = JsonUtils.toJson(Map.of("status", status, "message", "已记录本次操作结果，无完整输出。不得重复执行。"));
    ToolResultBlock result =
        effect.approval() == ApprovalState.APPLIED
            ? ToolResultBlock.text(text).withState(ToolResultState.SUCCESS)
            : ToolResultBlock.error(text);
    return result.withIdAndName(call.getId(), call.getName());
  }

  private Turn replacing(Effect changed) {
    List<Effect> effects =
        run.turn().effects().stream().map(e -> e.id().equals(changed.id()) ? changed : e).toList();
    String status =
        effects.stream().anyMatch(e -> e.approval() == ApprovalState.PENDING)
            ? Conversation.AWAITING
            : Conversation.RUNNING;
    return run.snapshot().toBuilder().status(status).effects(effects).build();
  }

  private void change(
      Effect proposal,
      ApprovalState state,
      CommandReceipt command,
      LocalDatabase.Work<Void> mutation) {
    Effect updated = proposal.toBuilder().approval(state).approved(null).command(command).build();
    run.execution().settleRead(proposal.callId(), state);
    run.recordEffect(replacing(updated), mutation);
    run.emit(EFFECT, Map.of(EFFECT, updated));
  }

  private Effect executing(WorkspaceRequest request) {
    if (stopping == null) {
      throw new LocalFailure(LocalFailure.EXPIRED);
    }
    // 派发后即使收到取消也应记录已知回执。丢失租约时 verifyControl 会抛错，禁止旧执行者写入。
    stopping.getAsBoolean();
    return effect(request.callId())
        .filter(e -> e.approval() == ApprovalState.EXECUTING && request.digest().equals(e.digest()))
        .orElseThrow(() -> new LocalFailure(LocalFailure.EXPIRED));
  }

  @Override
  public void recordResult(WorkspaceRequest request, Outcome outcome, CommandReceipt command) {
    synchronized (run) {
      Effect proposal = executing(request);
      change(proposal, proposal.approval().settle(outcome), command, null);
    }
  }

  void commitMemory(WorkspaceRequest request, LocalDatabase.Work<Void> mutation) {
    synchronized (run) {
      verify();
      Effect proposal = executing(request);
      if (!AgentToolNames.MEMORY.equals(proposal.tool())) {
        throw new LocalFailure(LocalFailure.INVALID);
      }
      try {
        change(proposal, proposal.approval().settle(Outcome.SUCCESS), null, mutation);
      } catch (RuntimeException failure) {
        recordResult(request, Outcome.FAILED, null);
        throw failure;
      }
    }
  }
}
