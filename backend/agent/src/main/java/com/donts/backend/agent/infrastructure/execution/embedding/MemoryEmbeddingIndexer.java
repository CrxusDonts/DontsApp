package com.donts.backend.agent.infrastructure.execution.embedding;

import com.donts.backend.agent.application.embedding.cloud.EmbeddingConfigResolver;
import com.donts.backend.agent.application.embedding.cloud.EmbeddingStatusRegistry;
import com.donts.backend.agent.application.embedding.cloud.dto.EmbeddingBatchResult;
import com.donts.backend.agent.application.embedding.cloud.dto.EmbeddingCallException;
import com.donts.backend.agent.application.embedding.cloud.dto.EmbeddingSettingsRecord;
import com.donts.backend.agent.application.embedding.cloud.dto.EmbeddingTaskType;
import com.donts.backend.agent.application.embedding.cloud.dto.ResolvedEmbeddingConfig;
import com.donts.backend.agent.application.embedding.cloud.port.EmbeddingClient;
import com.donts.backend.agent.application.embedding.cloud.port.EmbeddingSettingsStore;
import com.donts.backend.agent.domain.memory.service.PersonalMemoryPolicy;
import com.donts.backend.agent.infrastructure.engine.embedding.EmbeddingVectors;
import com.donts.backend.agent.infrastructure.persistence.embedding.EmbeddingUpsert;
import com.donts.backend.agent.infrastructure.persistence.embedding.EmbeddingWorkItem;
import com.donts.backend.agent.infrastructure.persistence.embedding.EmbeddingWorkItem.IndexScope;
import com.donts.backend.agent.infrastructure.persistence.embedding.MybatisMemoryEmbeddingStore;
import com.donts.backend.common.digest.DigestUtils;
import java.time.Duration;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Optional;
import java.util.function.BiFunction;
import java.util.function.Function;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.apache.commons.lang3.StringUtils;
import org.springframework.stereotype.Component;

/** 单账号个人记忆与历史情景任务的异步分批向量化执行器（外部 HTTP 调用不持有数据库事务）。 */
@Component
@RequiredArgsConstructor
@Slf4j
public class MemoryEmbeddingIndexer {
  /** 单批向量化上限（与 OpenAI / Gemini 批量接口及 Spec §6 对齐）。 */
  static final int BATCH_SIZE = 16;

  /** 个人记忆向量化文本长度上限。 */
  static final int MAX_MEMORY_TEXT_CHARS = 2_000;

  /** 历史情景任务目标摘要长度上限。 */
  static final int MAX_EPISODE_GOAL_CHARS = 500;

  /** 历史情景任务结论摘要长度上限。 */
  static final int MAX_EPISODE_ANSWER_CHARS = 1_500;

  /** 历史情景任务拼接文本总长度上限。 */
  static final int MAX_EPISODE_TEXT_CHARS = 3_000;

  /** 后台建索引单次上游调用超时上限。 */
  static final Duration INDEX_TIMEOUT = Duration.ofSeconds(20);

  /** 安全错误码：服务商已归档、缺失凭据或端点不合规。 */
  static final String ERR_PROVIDER_UNAVAILABLE = "provider_unavailable";

  /** 安全错误码：上游响应结构或数量非法。 */
  private static final String ERR_INVALID_RESPONSE = "invalid_response";

  /** 安全错误码：未预期内部异常。 */
  private static final String ERR_INTERNAL = "internal_error";

  /** 语义检索配置存储。 */
  private final EmbeddingSettingsStore settingsStore;

  /** 有效 Embedding 配置解析器。 */
  private final EmbeddingConfigResolver configResolver;

  /** 向量化 HTTP 客户端。 */
  private final EmbeddingClient embeddingClient;

  /** 进程内状态与退避注册表。 */
  private final EmbeddingStatusRegistry statusRegistry;

  /** 向量索引与进度持久化存储。 */
  private final MybatisMemoryEmbeddingStore embeddingStore;

  /**
   * 为指定账号消费最多一批（16 条）个人记忆与一批（16 条）历史情景任务。
   *
   * @param ownerId 可信账号标识
   * @return 本轮实际处理的记录总数（0 表示当前空闲、退避中或不可用）
   */
  public int processOwner(String ownerId) {
    if (StringUtils.isBlank(ownerId) || statusRegistry.isInBackoff(ownerId)) {
      return 0;
    }
    Optional<EmbeddingSettingsRecord> stored = settingsStore.find(ownerId);
    if (stored.isEmpty() || !stored.get().enabled()) {
      return 0;
    }
    IndexScope scope = embeddingStore.indexScope(ownerId);
    if (scope == null || scope.embeddingRevision() != stored.get().revision()) {
      return 0;
    }
    Optional<ResolvedEmbeddingConfig> resolved = configResolver.resolveActive(ownerId);
    if (resolved.isEmpty()) {
      String unavailableKey = "unavailable:" + StringUtils.defaultString(stored.get().providerId());
      statusRegistry.recordFailure(ownerId, unavailableKey, ERR_PROVIDER_UNAVAILABLE);
      return 0;
    }
    ResolvedEmbeddingConfig config = resolved.get();
    if (ERR_PROVIDER_UNAVAILABLE.equals(statusRegistry.lastErrorCode(ownerId))) {
      statusRegistry.resetBackoff(ownerId);
    }
    String activeFingerprint = resolveActiveFingerprint(ownerId, config);

    int processed = 0;
    try {
      BatchOutcome memoryOutcome = processMemories(scope, config, activeFingerprint);
      processed += memoryOutcome.processedCount();
      if (memoryOutcome.confirmedFingerprint() != null) {
        activeFingerprint = memoryOutcome.confirmedFingerprint();
      }
      BatchOutcome episodeOutcome = processEpisodes(scope, config, activeFingerprint);
      processed += episodeOutcome.processedCount();
      return processed;
    } catch (EmbeddingCallException failure) {
      log.warn("后台记忆向量化调用失败，owner={} errorCode={}", ownerId, failure.errorCode());
      statusRegistry.recordFailure(ownerId, config.configKey(), failure.errorCode());
      return processed;
    } catch (RuntimeException failure) {
      log.warn("后台记忆向量化执行异常，owner={} type={}", ownerId, failure.getClass().getSimpleName());
      statusRegistry.recordFailure(ownerId, config.configKey(), ERR_INTERNAL);
      return processed;
    }
  }

  /**
   * 清理已撤销个人记忆残留的旧向量索引行。
   *
   * @return 被删除的向量索引行数
   */
  public int cleanupRevokedMemoryEmbeddings() {
    return embeddingStore.deleteRevokedMemoryEmbeddings();
  }

  private BatchOutcome processMemories(
      IndexScope scope, ResolvedEmbeddingConfig config, String activeFingerprint) {
    String ownerId = scope.ownerId();
    List<Prepared<EmbeddingWorkItem.MemoryItem>> candidates =
        prepare(
            (limit, offset) ->
                embeddingStore.findMemoriesNeedingEmbedding(
                    ownerId, activeFingerprint, limit, offset),
            MemoryEmbeddingIndexer::formatMemoryText);
    if (candidates.isEmpty()) {
      return new BatchOutcome(0, activeFingerprint);
    }
    List<Prepared<EmbeddingWorkItem.MemoryItem>> toEmbed = new ArrayList<>(candidates.size());
    int touched = 0;
    for (Prepared<EmbeddingWorkItem.MemoryItem> candidate : candidates) {
      EmbeddingWorkItem.MemoryItem item = candidate.item();
      String contentHash = candidate.contentHash();
      if (isUnchanged(activeFingerprint, item, contentHash)) {
        touched +=
            embeddingStore.touchMemoryEmbedding(
                ownerId, item.id(), contentHash, activeFingerprint, item.sourceUpdatedAt());
      } else {
        toEmbed.add(candidate);
      }
    }
    if (toEmbed.isEmpty() || !embeddingStore.isCurrent(scope)) {
      return new BatchOutcome(touched, activeFingerprint);
    }
    List<String> texts = toEmbed.stream().map(Prepared::text).toList();
    EmbeddingBatchResult batch =
        embeddingClient.embed(config, texts, EmbeddingTaskType.RETRIEVAL_DOCUMENT, INDEX_TIMEOUT);
    validateBatchResult(batch, toEmbed.size());
    int actualDim = batch.dimensions();
    String confirmedFingerprint = config.fingerprintForDimension(actualDim);

    List<EmbeddingUpsert.MemoryWrite> writes = new ArrayList<>(toEmbed.size());
    for (int i = 0; i < toEmbed.size(); i++) {
      Prepared<EmbeddingWorkItem.MemoryItem> prepared = toEmbed.get(i);
      String vectorLiteral = EmbeddingVectors.toPgLiteral(batch.vectors().get(i));
      EmbeddingUpsert.MemoryWrite write =
          EmbeddingUpsert.MemoryWrite.builder()
              .ownerId(ownerId)
              .memoryId(prepared.item().id())
              .contentHash(prepared.contentHash())
              .embeddingFingerprint(confirmedFingerprint)
              .embeddingDim(actualDim)
              .vectorLiteral(vectorLiteral)
              .sourceUpdatedAt(prepared.item().sourceUpdatedAt())
              .build();
      writes.add(write);
    }
    int written = embeddingStore.upsertMemoryEmbeddings(scope, writes);
    if (written > 0) {
      statusRegistry.recordSuccess(ownerId, config, actualDim);
    }
    return new BatchOutcome(touched + written, confirmedFingerprint);
  }

  private BatchOutcome processEpisodes(
      IndexScope scope, ResolvedEmbeddingConfig config, String activeFingerprint) {
    String ownerId = scope.ownerId();
    List<Prepared<EmbeddingWorkItem.EpisodeItem>> candidates =
        prepare(
            (limit, offset) ->
                embeddingStore.findEpisodesNeedingEmbedding(
                    ownerId, activeFingerprint, limit, offset),
            MemoryEmbeddingIndexer::formatEpisodeText);
    if (candidates.isEmpty()) {
      return new BatchOutcome(0, activeFingerprint);
    }
    List<Prepared<EmbeddingWorkItem.EpisodeItem>> toEmbed = new ArrayList<>(candidates.size());
    int touched = 0;
    for (Prepared<EmbeddingWorkItem.EpisodeItem> candidate : candidates) {
      EmbeddingWorkItem.EpisodeItem item = candidate.item();
      String contentHash = candidate.contentHash();
      if (isUnchanged(activeFingerprint, item, contentHash)) {
        touched +=
            embeddingStore.touchEpisodeEmbedding(
                ownerId, item.id(), contentHash, activeFingerprint, item.sourceUpdatedAt());
      } else {
        toEmbed.add(candidate);
      }
    }
    if (toEmbed.isEmpty() || !embeddingStore.isCurrent(scope)) {
      return new BatchOutcome(touched, activeFingerprint);
    }
    List<String> texts = toEmbed.stream().map(Prepared::text).toList();
    EmbeddingBatchResult batch =
        embeddingClient.embed(config, texts, EmbeddingTaskType.RETRIEVAL_DOCUMENT, INDEX_TIMEOUT);
    validateBatchResult(batch, toEmbed.size());
    int actualDim = batch.dimensions();
    String confirmedFingerprint = config.fingerprintForDimension(actualDim);

    List<EmbeddingUpsert.EpisodeWrite> writes = new ArrayList<>(toEmbed.size());
    for (int i = 0; i < toEmbed.size(); i++) {
      Prepared<EmbeddingWorkItem.EpisodeItem> prepared = toEmbed.get(i);
      String vectorLiteral = EmbeddingVectors.toPgLiteral(batch.vectors().get(i));
      EmbeddingUpsert.EpisodeWrite write =
          EmbeddingUpsert.EpisodeWrite.builder()
              .ownerId(ownerId)
              .taskId(prepared.item().id())
              .conversationId(prepared.item().conversationId())
              .contentHash(prepared.contentHash())
              .embeddingFingerprint(confirmedFingerprint)
              .embeddingDim(actualDim)
              .vectorLiteral(vectorLiteral)
              .taskUpdatedAt(prepared.item().sourceUpdatedAt())
              .build();
      writes.add(write);
    }
    int written = embeddingStore.upsertEpisodeEmbeddings(scope, writes);
    if (written > 0) {
      statusRegistry.recordSuccess(ownerId, config, actualDim);
    }
    return new BatchOutcome(touched + written, confirmedFingerprint);
  }

  private String resolveActiveFingerprint(String ownerId, ResolvedEmbeddingConfig config) {
    Optional<String> known = statusRegistry.activeFingerprint(ownerId, config);
    if (known.isPresent()) {
      return known.get();
    }
    Integer dbDim = embeddingStore.findLatestActiveDimension(ownerId, null);
    if (dbDim == null) {
      return null;
    }
    String candidateFp = config.fingerprintForDimension(dbDim);
    boolean matches =
        embeddingStore.countIndexedMemories(ownerId, candidateFp) > 0
            || embeddingStore.countIndexedEpisodes(ownerId, candidateFp) > 0;
    if (matches) {
      statusRegistry.recordSuccess(ownerId, config, dbDim);
      return candidateFp;
    }
    return null;
  }

  private static boolean isUnchanged(
      String activeFingerprint, EmbeddingWorkItem item, String contentHash) {
    return activeFingerprint != null
        && activeFingerprint.equals(item.existingFingerprint())
        && contentHash.equals(item.existingContentHash());
  }

  private static void validateBatchResult(EmbeddingBatchResult batch, int expectedCount) {
    if (batch == null || batch.vectors() == null || batch.vectors().size() != expectedCount) {
      throw new EmbeddingCallException(ERR_INVALID_RESPONSE);
    }
  }

  /** 按 Spec §6 规范格式化个人长期记忆向量化文本（上限 2,000 字）。 */
  static String formatMemoryText(EmbeddingWorkItem.MemoryItem item) {
    String topic = StringUtils.trimToEmpty(item.topic());
    String scope = StringUtils.trimToNull(item.scope());
    String content = StringUtils.trimToEmpty(item.content());
    StringBuilder builder = new StringBuilder();
    builder.append("主题：").append(topic);
    if (scope != null) {
      builder.append("\n场景：").append(scope);
    }
    builder.append("\n内容：").append(content);
    return StringUtils.left(builder.toString(), MAX_MEMORY_TEXT_CHARS);
  }

  /** 按 Spec §6 规范格式化历史情景任务向量化文本（上限 3,000 字）。 */
  static String formatEpisodeText(EmbeddingWorkItem.EpisodeItem item) {
    String title = StringUtils.trimToEmpty(item.conversationTitle());
    String goal = StringUtils.left(StringUtils.trimToEmpty(item.goal()), MAX_EPISODE_GOAL_CHARS);
    String deliveries = StringUtils.trimToEmpty(item.deliveryLabels());
    String answer =
        StringUtils.left(StringUtils.trimToEmpty(item.answer()), MAX_EPISODE_ANSWER_CHARS);
    StringBuilder builder = new StringBuilder();
    if (!title.isEmpty()) {
      builder.append(title);
    }
    if (!goal.isEmpty()) {
      appendLine(builder, "目标：" + goal);
    }
    if (!deliveries.isEmpty()) {
      appendLine(builder, "交付：" + deliveries);
    }
    if (!answer.isEmpty()) {
      appendLine(builder, "结论：" + answer);
    }
    String formatted = StringUtils.left(builder.toString(), MAX_EPISODE_TEXT_CHARS);
    return formatted.isEmpty() ? item.id() : formatted;
  }

  private static void appendLine(StringBuilder builder, String line) {
    if (!builder.isEmpty()) {
      builder.append('\n');
    }
    builder.append(line);
  }

  /**
   * 单个批次处理结果。
   *
   * @param processedCount 本批处理条目数
   * @param confirmedFingerprint 本批确认的活跃向量空间指纹
   */
  private record BatchOutcome(int processedCount, String confirmedFingerprint) {}

  /**
   * 通过敏感内容检查、准备向量化的工作项。
   *
   * @param <T> 原始投影类型
   * @param item 待索引的个人记忆或历史任务
   * @param text 将发送至向量服务的完整文本
   * @param contentHash 用于判断内容是否变化的文本摘要
   */
  private record Prepared<T extends EmbeddingWorkItem>(T item, String text, String contentHash) {}

  /** 只对允许外发的内容计算索引。跳过敏感项后继续翻页，避免挡住较早的正常记录。 */
  private static <T extends EmbeddingWorkItem> List<Prepared<T>> prepare(
      BiFunction<Integer, Integer, List<T>> page, Function<T, String> format) {
    LinkedHashMap<String, Prepared<T>> batch = new LinkedHashMap<>();
    int offset = 0;
    while (offset < MybatisMemoryEmbeddingStore.MAX_RECENT_EPISODES) {
      int limit = offset == 0 ? BATCH_SIZE : 128;
      List<T> rows = page.apply(limit, offset);
      for (T item : rows) {
        String text = format.apply(item);
        if (PersonalMemoryPolicy.isSafeText(text)) {
          batch.put(item.id(), new Prepared<>(item, text, DigestUtils.sha256Hex(text)));
          if (batch.size() == BATCH_SIZE) {
            return List.copyOf(batch.values());
          }
        }
      }
      if (rows.size() < limit) {
        break;
      }
      offset += rows.size();
    }
    return List.copyOf(batch.values());
  }
}
