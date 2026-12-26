package com.donts.backend.desktop;

import com.donts.backend.agent.application.task.ParentRequestReservedException;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.util.Map;
import java.util.concurrent.TimeoutException;

/** 进程协议只传稳定错误码和固定文案。供应商异常、目录、模型输入和密钥不回显。 */
final class DesktopFailure extends RuntimeException {
  /** 客户端请求未通过验证。 */
  static final String INVALID = "invalid_request";

  /** 本机记录不可写或损坏。 */
  static final String STORAGE = "storage_error";

  /** 工作区已撤销或不可访问。 */
  static final String UNAVAILABLE = "workspace_unavailable";

  /** 当前任务或目录正被占用。 */
  static final String BUSY = "busy";

  /** 不可重放的副作用。 */
  static final String UNCERTAIN = "outcome_unknown";

  /** 等待超时。 */
  static final String TIMEOUT = "timeout";

  /** 本轮父任务和所有分工共用的模型请求或工具次数已用尽。 */
  static final String BUDGET_EXHAUSTED = "budget_exhausted";

  /** 用户已取消。 */
  static final String CANCELLED = "cancelled";

  /** 模型网络或接口异常。 */
  static final String MODEL = "model_unavailable";

  /** 模型身份校验失败。 */
  static final String AUTH = "model_auth";

  /** 失效或不匹配的审批。 */
  static final String EXPIRED = "approval_expired";

  DesktopFailure(String code) {
    super(code, null, false, false);
  }

  static Map<String, String> error(String code) {
    return Map.of(
        "code",
        code,
        "message",
        switch (code) {
          case INVALID -> "请检查请求参数";
          case STORAGE -> "无法读写本机会话";
          case UNAVAILABLE -> "请重新授权原工作区";
          case EXPIRED -> "这项操作已不再等待审批";
          case BUSY -> "任务正在执行";
          case "history_too_short" -> "还没有可压缩的对话内容";
          case "operation_conflict" -> "会话已变更，请重新打开后再试";
          case "mcp_changed" -> "请核对原 MCP 连接和授权范围";
          case AUTH -> "请检查本机模型凭据";
          case CANCELLED -> "任务已停止";
          case TIMEOUT -> "任务已超时";
          case BUDGET_EXHAUSTED -> "本轮模型请求或工具次数已用尽，请缩小任务范围后继续。";
          case "child_expired" -> "这项子任务已结束或不再属于当前任务。";
          case UNCERTAIN -> "请先核实上次操作的实际结果";
          default -> "本机任务未完成";
        });
  }

  static String modelError(Throwable error) {
    boolean auth = false;
    for (Throwable cause = error; cause != null; cause = cause.getCause()) {
      if (cause instanceof DesktopFailure known) {
        return known.getMessage();
      }
      if (cause instanceof ParentRequestReservedException
          || (cause instanceof BusinessException failure
              && failure.getCode() == ErrorCode.AGENT_BUDGET_EXHAUSTED)) {
        return BUDGET_EXHAUSTED;
      }
      if (cause instanceof TimeoutException) {
        return TIMEOUT;
      }
      String message = cause.getMessage();
      if (message != null
          && (message.contains("401")
              || message.contains("403")
              || message.contains("API_KEY_INVALID")
              || message.contains("invalid_api_key"))) {
        auth = true;
      }
    }
    return auth ? AUTH : MODEL;
  }
}
