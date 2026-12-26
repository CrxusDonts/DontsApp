package com.donts.backend.agent.application.approval.dto;

import com.donts.backend.agent.domain.approval.ApprovalState;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.util.Optional;
import lombok.Getter;

/**
 * 审批提案的权威生命周期状态。
 */
@Getter
public enum ProposalStatus {
  /**
   * 等待用户确认。
   */
  PENDING(ApprovalState.PENDING),
  /**
   * 外部操作执行中。
   */
  EXECUTING(ApprovalState.EXECUTING),
  /**
   * 外部结果待核实。
   */
  UNKNOWN(ApprovalState.UNKNOWN),
  /**
   * 已应用。
   */
  APPLIED(ApprovalState.APPLIED),
  /**
   * 已拒绝。
   */
  REJECTED(ApprovalState.REJECTED),
  /**
   * 文档修订冲突。
   */
  CONFLICTED(ApprovalState.CONFLICTED),
  /**
   * 已过期。
   */
  EXPIRED(ApprovalState.EXPIRED),
  /**
   * 已取消。
   */
  CANCELLED(ApprovalState.CANCELLED);

  /**
   * 持久化与公开协议沿用的稳定编码。
   */
  private final String code;

  /**
   * 提案状态的中文说明。
   */
  private final String desc;

  /** 执行规则由共享审批状态管理，云端仅投影公开提案状态。 */
  private final ApprovalState state;

  ProposalStatus(ApprovalState state) {
    this.state = state;
    this.code = state.getCode();
    this.desc = state.getDesc();
  }

  /** 云端的确定外部失败按公开提案协议记为拒绝。 */
  public static ProposalStatus fromState(ApprovalState state) {
    return state == ApprovalState.FAILED ? REJECTED : fromCode(state.getCode());
  }

  /**
   * 判断提案是否仍处于未落地的阻塞/进行态（待审批、执行中或结果待核实）。
   *
   * @return 仍未形成最终提案结果时返回 {@code true}
   */
  public boolean isUnresolved() {
    return this == PENDING || isInFlightExternalAction();
  }

  /** 外部写入正在执行，或其执行结果尚未核实。 */
  public boolean isInFlightExternalAction() {
    return state.uncertain();
  }

  /**
   * 将稳定编码解析为提案状态枚举。
   *
   * @param code 提案状态编码
   * @return 对应的提案状态
   */
  public static ProposalStatus fromCode(String code) {
    return findByCode(code).orElseThrow(() -> new BusinessException(ErrorCode.INVALID_INPUT));
  }

  /**
   * 按稳定编码查找匹配的提案状态枚举。
   *
   * @param code 提案状态编码
   * @return 匹配的提案状态枚举，未匹配时返回空
   */
  public static Optional<ProposalStatus> findByCode(String code) {
    for (ProposalStatus status : values()) {
      if (status.code.equals(code)) {
        return Optional.of(status);
      }
    }
    return Optional.empty();
  }
}
