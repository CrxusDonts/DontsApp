package com.donts.backend.agent.application.memory.cloud.port;

import com.donts.backend.agent.application.memory.cloud.dto.MemoryReviewSource;
import com.donts.backend.agent.application.memory.cloud.dto.SemanticDuplicateMatch;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.memory.model.PreferenceEvidence;
import java.util.Optional;

/** 基于 pgvector 稠密向量的个人长期记忆写时语义去重门控端口；所有外部向量调用必须在数据库写锁与事务之外执行。 */
public interface PersonalMemorySemanticGuard {
  /** 语义近重复判定余弦距离上限（对应余弦相似度 >= 0.84）。 */
  double MAX_DEDUP_COSINE_DISTANCE = 0.16d;

  /**
   * 检索与候选记忆语义高度相近的既有生效个人记忆（排除相同 {@code preferenceKey}）。
   * 当向量化未启用、未配置或外部调用失败时必须安全降级返回 {@link Optional#empty()}，不阻塞记忆写入。
   *
   * @param lease 当前任务的可信租约，用于核对用户消息、记忆设置和访问权限
   * @param evidence 待保存或待观察的偏好证据
   * @return 命中最相近的既有生效记忆摘要，未命中或向量化不可用时返回空
   */
  Optional<SemanticDuplicateMatch> findNearDuplicate(RunLease lease, PreferenceEvidence evidence);

  /** 后台归并仅判断是否重复，使用来源消息而非已经结束的任务租约。 */
  boolean isDuplicate(MemoryReviewSource source, PreferenceEvidence evidence);
}
