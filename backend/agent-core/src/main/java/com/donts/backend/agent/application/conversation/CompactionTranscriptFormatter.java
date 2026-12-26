package com.donts.backend.agent.application.conversation;

import com.donts.backend.agent.application.conversation.dto.CompactableHistory;
import com.donts.backend.agent.application.execution.TraceText;
import com.donts.backend.agent.domain.task.model.ConversationExchange;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.util.ArrayDeque;
import java.util.Deque;
import java.util.Objects;
import org.apache.commons.lang3.StringUtils;

/** 会话手动压缩的指令校验、请求指纹计算、源历史计量与摘要正文格式化协作者。 */
public final class CompactionTranscriptFormatter {
  /** 可选用户指令的最大码点数。 */
  public static final int MAX_INSTRUCTION_CODE_POINTS = 500;

  /** 两端手动压缩的摘要字符上限。 */
  public static final int MAX_SUMMARY_CHARS = 8_000;

  /** 喂给摘要模型的历史文本最大字符数，防止超长历史触发模型自身超窗。 */
  private static final int MAX_TRANSCRIPT_CHARS = 200_000;

  /** 单条问答文本在摘要输入中的最大字符数。 */
  private static final int MAX_SINGLE_TURN_CHARS = 12_000;

  /** 终态完成状态编码。 */
  private static final String STATUS_COMPLETED = "completed";

  /** 前序有效摘要放在最近问答之前。 */
  private final String prefix;

  /** 先读取最新一轮，已选正文仍按原始顺序发送给模型。 */
  private final Deque<String> blocks = new ArrayDeque<>();

  /** 尚未加入原文的轮数。 */
  private int remainingTurns;

  /** 已收录的原文字符数，不把超限未发送的轮次计入节省量。 */
  private long sourceChars;

  /** 仍可使用的历史输入字符数。 */
  private int remainingChars;

  /**
   * @param summary 上一次压缩摘要，首次压缩时为空
   * @param turns 压缩锚点后的全部新增轮数
   */
  public CompactionTranscriptFormatter(String summary, int turns) {
    prefix = StringUtils.isBlank(summary) ? "" : "### 前序压缩摘要\n" + boundTurnText(summary) + "\n\n";
    remainingTurns = turns;
    sourceChars = StringUtils.length(summary);
    remainingChars = MAX_TRANSCRIPT_CHARS - prefix.length() - notice(turns).length();
  }

  /**
   * @param text 按时间正序送入模型的摘要源文本
   * @param sourceChars 实际纳入源窗口的原始字符数
   * @param omittedTurns 容量不足而未送入摘要请求的较早轮数
   */
  public record Transcript(String text, int sourceChars, int omittedTurns) {
    /**
     * 即使模型没有复述超限情况，也让下轮模型和读者知道摘要覆盖范围。
     *
     * @param raw 摘要模型返回正文
     * @return 可持久化的有界正文
     */
    public String summary(String raw) {
      String clean = normalizeSummary(raw);
      return TraceText.limit(notice(omittedTurns) + clean, MAX_SUMMARY_CHARS);
    }
  }

  private static String notice(int omitted) {
    return omitted == 0 ? "" : "［本次压缩因输入长度限制省略了较早的 " + omitted + " 轮原文］\n\n";
  }

  /**
   * 规范化可选保留重点说明，阻断超长或包含 NUL 字符的输入。
   *
   * @param raw 原始保留重点说明，可为空
   * @return 规范化后的说明，空白返回 null
   */
  public static String normalizeInstruction(String raw) {
    if (raw == null) {
      return null;
    }
    String stripped = raw.strip();
    if (stripped.isEmpty()) {
      return null;
    }
    if (stripped.codePointCount(0, stripped.length()) > MAX_INSTRUCTION_CODE_POINTS
        || stripped.indexOf('\u0000') >= 0) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    return stripped;
  }

  /**
   * 清洗并裁剪模型生成的交接摘要，确保满足落库长度上限且非空白。
   *
   * @param raw 模型返回的原始摘要文本
   * @return 清洗并截断后的有效摘要
   */
  private static String normalizeSummary(String raw) {
    if (raw == null) {
      throw new BusinessException(ErrorCode.DEPENDENCY_UNAVAILABLE);
    }
    String clean = TraceText.limit(TraceText.scrub(raw.strip()), MAX_SUMMARY_CHARS);
    if (StringUtils.isBlank(clean)) {
      throw new BusinessException(ErrorCode.DEPENDENCY_UNAVAILABLE);
    }
    return clean;
  }

  /**
   * 计算手动压缩请求的幂等指纹。
   *
   * @param ownerId 可信账号标识
   * @param conversationId 目标会话标识
   * @param operationId 幂等操作标识
   * @param instruction 规范化后的保留重点，可为空
   * @return SHA-256 十六进制请求指纹
   */
  public static String fingerprint(
      String ownerId, String conversationId, String operationId, String instruction) {
    String normalized = Objects.requireNonNullElse(instruction, "");
    return DigestUtils.sha256Hex(
        ownerId + ":" + conversationId + ":" + operationId + ":" + normalized);
  }

  /**
   * @param slice 会话级压缩窗口
   * @return 最新的一批完整问答，以及省略标识
   */
  public static Transcript formatSourceTranscript(CompactableHistory slice) {
    CompactionTranscriptFormatter formatter =
        new CompactionTranscriptFormatter(slice.priorSummary(), slice.exchanges().size());
    for (ConversationExchange exchange : slice.exchanges().reversed()) {
      if (!formatter.prepend(exchange)) {
        break;
      }
    }
    return formatter.finish();
  }

  /**
   * @param exchange 从最新一轮向前倒序读取的完整问答
   * @return 本轮是否装入，返回 false 后不再读取更早历史
   */
  public boolean prepend(ConversationExchange exchange) {
    StringBuilder block = new StringBuilder();
    block.append("### 第 ").append(remainingTurns).append(" 轮");
    if (exchange.status() != null && !STATUS_COMPLETED.equals(exchange.status())) {
      block.append("（状态：").append(exchange.status());
      if (StringUtils.isNotBlank(exchange.reason())) {
        block.append("，原因：").append(boundTurnText(exchange.reason()));
      }
      block.append("）");
    }
    block.append('\n');
    if (StringUtils.isNotBlank(exchange.question())) {
      block.append("用户：").append(boundTurnText(exchange.question())).append('\n');
    }
    if (StringUtils.isNotBlank(exchange.answer())) {
      block.append("助手：").append(boundTurnText(exchange.answer())).append('\n');
    }
    block.append('\n');
    if (block.length() > remainingChars) {
      return false;
    }
    blocks.addFirst(block.toString());
    remainingChars -= block.length();
    remainingTurns--;
    sourceChars += exchange.characters();
    return true;
  }

  /** @return 按原始顺序组织的压缩输入与统计。 */
  public Transcript finish() {
    String text = prefix + notice(remainingTurns) + String.join("", blocks);
    return new Transcript(
        text.strip(), (int) Math.min(Integer.MAX_VALUE, sourceChars), remainingTurns);
  }

  private static String boundTurnText(String text) {
    String safe = TraceText.scrub(text);
    if (safe.length() <= MAX_SINGLE_TURN_CHARS) {
      return safe;
    }
    return TraceText.limit(safe, MAX_SINGLE_TURN_CHARS) + "…[已截断]";
  }
}
