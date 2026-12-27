package com.donts.backend.agent.application.model.dto;

import com.donts.backend.agent.application.execution.dto.IncompleteModelOutputException;
import java.util.List;

/**
 * 单次模型响应。只有完整结束事件才准许本机继续执行；断流不可充当成功。
 * @param type chunk、complete 或 error
 * @param chunk 输出片段
 * @param usage 终态时经供应商校验的用量
 * @param failure 可公开的失败类别
 */
public record ModelStreamEvent(String type, Chunk chunk, ModelTokenUsage usage, Failure failure) {
  /** 只携带合并输出需要的字段，不回传供应商的原始 HTTP 内容或元数据。
   * @param id 响应编号
   * @param content 有序输出片段
   * @param finishReason 模型的结束标记
   * @param responseStatus Responses 完成状态
   */
  public record Chunk(
      String id, List<ModelInvocation.Block> content, String finishReason, String responseStatus) {}

  /** 不包含上游异常信息的错误。
   * @param code 对外可见的失败类别
   * @param reason 被截断时的结束原因
   * @param toolOutput 是否已收到工具片段
   */
  public record Failure(
      String code, IncompleteModelOutputException.Reason reason, Boolean toolOutput) {}

  public static ModelStreamEvent complete(ModelTokenUsage usage) {
    return new ModelStreamEvent("complete", null, usage, null);
  }

  public static ModelStreamEvent error(String code) {
    return new ModelStreamEvent("error", null, null, new Failure(code, null, null));
  }

  @Override
  public String toString() {
    return "ModelStreamEvent[" + type + "]";
  }
}
