package com.donts.backend.desktop.workspace;

import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.desktop.workspace.WorkspaceApproval.CommandReceipt;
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
        .shellAccess(access)
        .build();
  }

  Map<String, Object> run(WorkspaceRequest request, Operation operation)
      throws IOException, InterruptedException {
    files.requireActive();
    if (!seen.add(request.callId())) {
      throw new WorkspaceFailure(WorkspaceFailure.DENIED, "duplicate_call", "本轮已处理该调用，不会重新执行。");
    }
    if (!approval.confirm(request)) {
      throw new WorkspaceFailure(WorkspaceFailure.DENIED, "approval_denied", "用户未批准本次操作，请勿自行重试。");
    }

    // 等待审批期间不持有锁和目录句柄。拿到执行权后重新验证当前代次与提案中的目标版本。
    boolean unknown = false;
    boolean success = false;
    CommandReceipt command = null;
    try {
      Lock lock = LOCKS.get(files.getRootKey());
      lock.lockInterruptibly();
      try {
        files.requireActive();
        Map<String, Object> receipt = operation.run();
        success = !WorkspaceFailure.ERROR.equals(receipt.get(WorkspaceTools.STATUS));
        if (AgentToolNames.EXECUTE.equals(request.tool())) {
          command =
              new CommandReceipt(
                  (Integer) receipt.get("failedStage"),
                  (Integer) receipt.get("exitCode"),
                  (String) receipt.get("code"));
        }
        return receipt;
      } finally {
        lock.unlock();
      }
    } catch (WorkspaceFailure failure) {
      unknown = WorkspaceFailure.UNKNOWN.equals(failure.getStatus());
      if (AgentToolNames.EXECUTE.equals(request.tool())) {
        command = new CommandReceipt(null, null, failure.getCode());
      }
      throw failure;
    } finally {
      finish(request, success, unknown, command);
    }
  }

  private void finish(
      WorkspaceRequest request, boolean success, boolean unknown, CommandReceipt command)
      throws WorkspaceFailure {
    // 取消可能中断 NIO 写入。回执必须有机会落盘，再恢复工作线程的中断标记。
    boolean interrupted = Thread.interrupted();
    try {
      if (unknown) {
        approval.unknown(request, command);
      } else {
        try {
          approval.completed(request, success, command);
        } catch (RuntimeException unrecorded) {
          // 操作已经结束，若回执未能提交，不能把它误报为无副作用的失败。
          approval.unknown(request);
          throw WorkspaceFailure.unknown();
        }
      }
    } finally {
      if (interrupted) {
        Thread.currentThread().interrupt();
      }
    }
  }

  @FunctionalInterface
  interface Operation {
    Map<String, Object> run() throws IOException, InterruptedException;
  }
}
