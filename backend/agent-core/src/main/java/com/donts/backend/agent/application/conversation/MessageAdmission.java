package com.donts.backend.agent.application.conversation;

import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.util.Optional;
import java.util.function.Function;

/** 消息在账号和会话内按操作号接纳。实现使用不含凭据的不可变请求，完整比较首次冻结的输入。 */
public interface MessageAdmission {
  String operationId();

  /**
   * 重连先读取原回执，避免因任务已在运行而拒绝同一消息，或重新选模型和消耗预算。
   *
   * @param find 当前会话按操作号查询
   * @param frozen 原始受理内容，系统唤醒没有对应的用户消息
   * @param <T> 宿主的受理记录
   * @return 首次请求返回空，同一消息返回原记录。已占用的操作号不可改用于其他输入
   */
  default <T> Optional<T> replay(
      Function<String, Optional<T>> find, Function<T, ? extends MessageAdmission> frozen) {
    Optional<T> prior = find.apply(operationId());
    if (prior.isPresent() && !equals(frozen.apply(prior.get()))) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    return prior;
  }
}
