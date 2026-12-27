package com.donts.backend.agent.infrastructure.persistence.embedding;

import com.donts.backend.agent.application.embedding.cloud.port.EmbeddingProgressReader;
import com.donts.backend.agent.infrastructure.persistence.embedding.EmbeddingWorkItem.IndexScope;
import java.time.Instant;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.apache.commons.lang3.StringUtils;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.annotation.Transactional;

/** 基于 MyBatis 的个人记忆与历史情景向量索引持久化与进度统计实现。 */
@Repository
@RequiredArgsConstructor
public class MybatisMemoryEmbeddingStore implements EmbeddingProgressReader {
  /** 历史情景任务纳入语义索引与进度统计的最近条数上限。 */
  public static final int MAX_RECENT_EPISODES = 2_000;

  /** 记忆与情景向量表 Mapper。 */
  private final MemoryEmbeddingMapper mapper;

  /** 两个开关都有效时才允许索引。关闭再重新打开也会使在途的请求失效。 */
  public IndexScope indexScope(String ownerId) {
    return mapper.indexScope(ownerId);
  }

  public boolean isCurrent(IndexScope scope) {
    return scope.equals(indexScope(scope.ownerId()));
  }

  /** 查询待建索引或需按新内容/新指纹重算的个人记忆批次。 */
  @Transactional(readOnly = true)
  public List<EmbeddingWorkItem.MemoryItem> findMemoriesNeedingEmbedding(
      String ownerId, String activeFingerprint, int limit, int offset) {
    return mapper.findMemoriesNeedingEmbedding(ownerId, activeFingerprint, limit, offset);
  }

  /** 查询待建索引或需按新状态/新指纹重算的历史情景任务批次（覆盖最近 2,000 条终态任务）。 */
  @Transactional(readOnly = true)
  public List<EmbeddingWorkItem.EpisodeItem> findEpisodesNeedingEmbedding(
      String ownerId, String activeFingerprint, int limit, int offset) {
    return mapper.findEpisodesNeedingEmbedding(
        ownerId, activeFingerprint, MAX_RECENT_EPISODES, limit, offset);
  }

  /** 在短事务内批量写入个人记忆向量索引。 */
  @Transactional
  public int upsertMemoryEmbeddings(IndexScope scope, List<EmbeddingUpsert.MemoryWrite> writes) {
    if (!isCurrent(scope)) {
      return 0;
    }
    int total = 0;
    for (EmbeddingUpsert.MemoryWrite write : writes) {
      total += mapper.upsertMemoryEmbedding(write);
    }
    return total;
  }

  /** 在短事务内批量写入历史情景任务向量索引。 */
  @Transactional
  public int upsertEpisodeEmbeddings(IndexScope scope, List<EmbeddingUpsert.EpisodeWrite> writes) {
    if (!isCurrent(scope)) {
      return 0;
    }
    int total = 0;
    for (EmbeddingUpsert.EpisodeWrite write : writes) {
      total += mapper.upsertEpisodeEmbedding(write);
    }
    return total;
  }

  /** 在内容哈希与指纹均未变化时推进个人记忆向量索引更新时间，避免重复调用上游。 */
  @Transactional
  public int touchMemoryEmbedding(
      String ownerId,
      String memoryId,
      String contentHash,
      String embeddingFingerprint,
      Instant sourceUpdatedAt) {
    return mapper.touchMemoryEmbeddingUpdatedAt(
        ownerId, memoryId, contentHash, embeddingFingerprint, sourceUpdatedAt);
  }

  /** 在内容哈希与指纹均未变化时推进历史情景向量索引任务更新时间，避免重复调用上游。 */
  @Transactional
  public int touchEpisodeEmbedding(
      String ownerId,
      String taskId,
      String contentHash,
      String embeddingFingerprint,
      Instant taskUpdatedAt) {
    return mapper.touchEpisodeEmbeddingUpdatedAt(
        ownerId, taskId, contentHash, embeddingFingerprint, taskUpdatedAt);
  }

  /** 清理已撤销个人记忆残留的旧向量索引行。 */
  @Transactional
  public int deleteRevokedMemoryEmbeddings() {
    return mapper.deleteRevokedMemoryEmbeddings();
  }

  @Override
  @Transactional(readOnly = true)
  public int countTotalMemories(String ownerId) {
    return mapper.countTotalMemories(ownerId);
  }

  @Override
  @Transactional(readOnly = true)
  public int countIndexedMemories(String ownerId, String fingerprint) {
    return mapper.countIndexedMemories(ownerId, fingerprint);
  }

  @Override
  @Transactional(readOnly = true)
  public int countTotalEpisodes(String ownerId) {
    return mapper.countTotalEpisodes(ownerId, MAX_RECENT_EPISODES);
  }

  @Override
  @Transactional(readOnly = true)
  public int countIndexedEpisodes(String ownerId, String fingerprint) {
    return mapper.countIndexedEpisodes(ownerId, fingerprint, MAX_RECENT_EPISODES);
  }

  @Override
  @Transactional(readOnly = true)
  public Integer findLatestActiveDimension(String ownerId, String fingerprintPrefixHint) {
    return mapper.findLatestActiveDimension(ownerId, StringUtils.trimToNull(fingerprintPrefixHint));
  }
}
