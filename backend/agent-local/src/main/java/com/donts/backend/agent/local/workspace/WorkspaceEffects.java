package com.donts.backend.agent.local.workspace;

import com.donts.backend.agent.domain.approval.ApprovalState.Outcome;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.local.workspace.WorkspaceApproval.CommandReceipt;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.json.JsonUtils;
import com.google.common.util.concurrent.Striped;
import java.io.IOException;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.locks.Lock;
import lombok.RequiredArgsConstructor;

/** 每个调用号只允许一次确认。不同对话操作同一目录时，仅将执行阶段串行化。 */
@RequiredArgsConstructor
final class WorkspaceEffects {
  /** 以真实目录标识分段加锁，不保留已结束会话的引用。 */
  private static final Striped<Lock> LOCKS = Striped.lock(64);

  /** 当前任务的目录与授权。 */
  private final WorkspaceFiles files;

  /** 宿主持久化决定，保留跨重启的去重与恢复能力。 */
  private final WorkspaceApproval approval;

  /** 拒绝同一轮内重复订阅、重复生成或改参重放的调用。 */
  private final Set<String> seen = ConcurrentHashMap.newKeySet();

  WorkspaceRequest request(String id, String tool, String path, String preview, String version) {
    return request(id, tool, path, preview, version, null);
  }

  WorkspaceRequest request(
      String id, String tool, String path, String preview, String version, ShellAccess access) {
    if (id == null || id.isBlank()) {
      throw new IllegalArgumentException("审批需要工具调用标识。");
    }
    List<String> binding =
        List.of(
            files.getRoot().toString(),
            files.getRootKey().toString(),
            id,
            tool,
            path,
            version,
            access == null ? "" : access.name(),
            preview);
    String digest = DigestUtils.sha256Hex(JsonUtils.toJson(binding));
    return WorkspaceRequest.builder()
        .callId(id)
        .tool(tool)
        .path(path)
        .preview(preview)
        .digest(digest)
        .basis(AgentToolNames.EDIT_FILE.equals(tool) ? version : null)
        .shellAccess(access)
        .build();
  }

  void verifyEdit(String id, java.nio.file.Path path, Object directoryKey, WorkspaceFile file)
      throws IOException {
    String basis = approval.basis(id, AgentToolNames.EDIT_FILE, path.toString());
    if (basis == null) {
      files.verifyReadVersion(path, file);
    } else if (!basis.equals(directoryKey + "/" + file.version())) {
      throw WorkspaceFailure.changed();
    }
  }

  Map<String, Object> run(WorkspaceRequest request, Operation operation)
      throws IOException, InterruptedException {
    files.requireActive();
    if (!seen.add(request.callId())) {
      throw new WorkspaceFailure(WorkspaceFailure.DENIED, "duplicate_call", "本轮已处理该调用，不会重新执行。");
    }
    try {
      if (!approval.confirm(request)) {
        throw new WorkspaceFailure(WorkspaceFailure.DENIED, "approval_denied", "用户未批准本次操作，请勿自行重试。");
      }
    } catch (io.agentscope.core.tool.ToolSuspendException parked) {
      seen.remove(request.callId());
      throw parked;
    }

    // 等待审批期间不持有锁和目录句柄。拿到执行权后重新验证当前代次与提案中的目标版本。
    Outcome outcome = Outcome.FAILED;
    CommandReceipt command = null;
    try {
      Lock lock = LOCKS.get(files.getRootKey());
      lock.lockInterruptibly();
      try {
        files.requireActive();
        Map<String, Object> receipt = operation.run();
        if (!WorkspaceFailure.ERROR.equals(receipt.get(WorkspaceTools.STATUS))) {
          outcome = Outcome.SUCCESS;
        }
        if (AgentToolNames.EXECUTE.equals(request.tool())) {
          command =
              new CommandReceipt((Integer) receipt.get("exitCode"), (String) receipt.get("code"));
        }
        return receipt;
      } finally {
        lock.unlock();
      }
    } catch (WorkspaceFailure failure) {
      if (WorkspaceFailure.UNKNOWN.equals(failure.getStatus())) {
        outcome = Outcome.UNKNOWN;
      }
      if (AgentToolNames.EXECUTE.equals(request.tool())) {
        command = new CommandReceipt(null, failure.getCode());
      }
      throw failure;
    } finally {
      try {
        approval.settle(request, outcome, command);
      } catch (RuntimeException unrecorded) {
        throw WorkspaceFailure.unknown();
      }
    }
  }

  @FunctionalInterface
  interface Operation {
    Map<String, Object> run() throws IOException, InterruptedException;
  }
}
