package com.donts.backend.agent.domain.task.delegation;

import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import org.apache.commons.lang3.StringUtils;

/**
 * 从父任务发起的独立调研分工。
 *
 * @param goal 本项分工的可展示目标
 * @param context 仅供派生执行使用的背景材料，可为空
 * @param role 子 Agent 角色短标签（1～40 字符），可为空
 */
public record DelegatedAssignment(String goal, String context, String role) {
  /** 准入时只需要已登记分工的指纹和状态，不需要宿主提供原始问题或完整结果。 */
  public interface Existing {
    String fingerprint();

    String status();
  }

  /** 独立目标的最大码点数。 */
  public static final int MAX_GOAL = 2000;

  /** 单项背景材料的最大码点数。 */
  public static final int MAX_CONTEXT = 12000;

  /** 角色标签的最大码点数。 */
  public static final int MAX_ROLE = 40;

  /** 同一批次允许并行执行的最多分工数。 */
  public static final int MAX_BATCH = 3;

  /** 同一目标修订内累计最多分工数，含失败和取消。 */
  public static final int MAX_PER_GOAL = 9;

  /** 每个独立只读 Agent 的模型迭代上限。 */
  public static final int MAX_ITERATIONS = 12;

  public DelegatedAssignment {
    goal = checked(goal, MAX_GOAL);
    context = context == null ? null : StringUtils.stripToNull(checked(context, MAX_CONTEXT));
    role = role == null ? null : checked(role, MAX_ROLE);
    if (goal.isBlank() || (role != null && role.isBlank())) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
  }

  /** 字段已排除 NUL，空白的可选字段也已规范化。分工身份只取决于三项输入及其顺序。 */
  public String fingerprint() {
    return DigestUtils.sha256Hex(
        String.join(
            "\0", goal, StringUtils.defaultString(context), StringUtils.defaultString(role)));
  }

  private static String checked(String text, int max) {
    if (text == null
        || text.codePointCount(0, text.length()) > max
        || text.codePoints()
            .anyMatch(
                c -> c == 0 || (c >= Character.MIN_SURROGATE && c <= Character.MAX_SURROGATE))) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    return text.strip();
  }

  @Override
  public String toString() {
    return "DelegatedAssignment[redacted]";
  }
}
