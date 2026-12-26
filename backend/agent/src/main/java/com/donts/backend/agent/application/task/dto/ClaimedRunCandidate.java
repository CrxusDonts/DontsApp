package com.donts.backend.agent.application.task.dto;

import com.donts.backend.agent.application.conversation.dto.ConversationMessageView;
import java.time.Instant;
import java.util.List;
import lombok.Builder;

/**
 * 调度器已通过 CAS 占领待运行任务后的运行登记候选信息（待应用层冻结上下文后写入运行记录）。
 *
 * @param ownerId           可信账号标识
 * @param conversationId    会话标识
 * @param taskId            任务标识
 * @param goalRevision      当前目标修订号
 * @param fencing           新签发的递增隔离令牌
 * @param sessionDigest     绑定的设备会话摘要
 * @param budgetEpoch       当前预算周期
 * @param runId             新生成的运行标识
 * @param expiresAt         框架已确认的租约到期时刻
 * @param archivedReply     本轮首次接续时归档的上一条助手答复，随新任务投影原子通知客户端
 * @param historyCandidates 同会话前序未替换任务视图列表（已填充最新流文本）
 */
@Builder
public record ClaimedRunCandidate(
    String ownerId,
    String conversationId,
    String taskId,
    long goalRevision,
    long fencing,
    String sessionDigest,
    int budgetEpoch,
    String runId,
    Instant expiresAt,
    ConversationMessageView archivedReply,
    List<TaskView> historyCandidates) {
  public ClaimedRunCandidate {
    historyCandidates = historyCandidates == null ? List.of() : List.copyOf(historyCandidates);
  }
}
