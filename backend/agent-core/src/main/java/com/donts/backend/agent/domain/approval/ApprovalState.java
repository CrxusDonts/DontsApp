package com.donts.backend.agent.domain.approval;

import lombok.Getter;
import lombok.RequiredArgsConstructor;

/** 每次审批只授予一次执行权。宿主负责原子读取和写回，并核验身份、提案内容和操作键。 */
@Getter
@RequiredArgsConstructor
public enum ApprovalState {
  /** 等待用户决定。 */
  PENDING("pending", "等待用户确认"),
  /** 已授予执行权，尚无回执。 */
  EXECUTING("executing", "外部操作执行中"),
  /** 回执确认成功。 */
  APPLIED("applied", "已应用"),
  /** 已取得明确的失败结果。 */
  FAILED("failed", "操作失败"),
  /** 用户或外部系统拒绝执行。 */
  REJECTED("rejected", "已拒绝"),
  /** 提案依据已经变化。 */
  CONFLICTED("conflicted", "文档修订冲突"),
  /** 等待期间授权失效。 */
  EXPIRED("expired", "已过期"),
  /** 所属任务取消了待审提案。 */
  CANCELLED("cancelled", "已取消"),
  /** 可能已生效但缺少可信回执，不能自动重放。 */
  UNKNOWN("unknown", "外部结果待核实");

  /** 审批状态编码。 */
  private final String code;

  /** 审批状态说明。 */
  private final String desc;

  /** 对一次决定请求的处理方式。只有 EXECUTE 授予新的执行权。 */
  @Getter
  @RequiredArgsConstructor
  public enum Decision {
    /** 允许执行本次操作。 */
    EXECUTE("execute", "批准"),
    /** 记录拒绝，不执行操作。 */
    REJECT("reject", "拒绝"),
    /** 记录审批过期。 */
    EXPIRE("expire", "过期"),
    /** 读取原决定，不能重复创建回执。 */
    REPLAY("replay", "已处理"),
    /** 拒绝旧决定或冲突的操作。 */
    CONFLICT("conflict", "决定冲突");

    /** 决定编码。 */
    private final String code;

    /** 决定说明。 */
    private final String desc;

    /** 决定生效后的状态。重复或冲突的决定不得改写原状态。 */
    public ApprovalState next() {
      return switch (this) {
        case EXECUTE -> EXECUTING;
        case REJECT -> REJECTED;
        case EXPIRE -> EXPIRED;
        case REPLAY, CONFLICT -> throw new IllegalStateException("该决定不能改变审批状态");
      };
    }
  }

  /** 宿主依据是否真正派发以及权威结果分类。 */
  @Getter
  @RequiredArgsConstructor
  public enum Outcome {
    /** 已取得成功回执。 */
    SUCCESS("success", "成功"),
    /** 明确未执行或回执确认失败。 */
    FAILED("failed", "失败"),
    /** 可能已派发且没有可信回执。 */
    UNKNOWN("unknown", "结果待核实");

    /** 回执结果编码。 */
    private final String code;

    /** 回执结果说明。 */
    private final String desc;
  }

  /**
   * @param approved 用户是否同意执行
   * @param sameDecision 宿主已核实当前请求与此前决定属于同一审批且内容一致
   * @param expired 原授权已到期
   * @return 已处理的相同决定只返回原结果，不重新校验过期时间或授予执行权
   */
  public Decision decide(boolean approved, boolean sameDecision, boolean expired) {
    if (sameDecision) {
      return this == PENDING ? Decision.CONFLICT : Decision.REPLAY;
    }
    if (this != PENDING) {
      return Decision.CONFLICT;
    }
    if (expired) {
      return Decision.EXPIRE;
    }
    return approved ? Decision.EXECUTE : Decision.REJECT;
  }

  /** 只有本次获准执行的操作能接收一次回执。 */
  public ApprovalState settle(Outcome outcome) {
    if (this != EXECUTING) {
      throw new IllegalStateException("操作未获执行权或已经结算");
    }
    return switch (outcome) {
      case SUCCESS -> APPLIED;
      case FAILED -> FAILED;
      case UNKNOWN -> UNKNOWN;
    };
  }

  /** 持有执行权的宿主丢失，不能凭中断推断副作用没有发生。 */
  public ApprovalState interrupted() {
    return switch (this) {
      case PENDING -> EXPIRED;
      case EXECUTING -> UNKNOWN;
      default -> this;
    };
  }

  /** 仍可能产生副作用，或结果尚未核实。 */
  public boolean uncertain() {
    return this == EXECUTING || this == UNKNOWN;
  }

  /** 缺少权威结果时不允许向恢复中的模型提交成功回执。 */
  public boolean requiresVerification(boolean hasReceipt) {
    return this == UNKNOWN || (this == APPLIED && !hasReceipt);
  }
}
