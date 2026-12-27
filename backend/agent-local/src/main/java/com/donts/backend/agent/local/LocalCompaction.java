package com.donts.backend.agent.local;

import com.donts.backend.agent.application.conversation.CompactionTranscriptFormatter;
import com.donts.backend.agent.application.conversation.dto.CompactionSummaryRequest;
import com.donts.backend.agent.application.model.dto.ModelConfiguration;
import com.donts.backend.agent.application.model.port.ModelAccess;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutionException;
import lombok.AccessLevel;
import lombok.RequiredArgsConstructor;
import org.apache.commons.lang3.StringUtils;

/** 仅响应用户显式压缩。绑定当前模型，不绑定项目工具、外部连接或个人偏好。 */
@RequiredArgsConstructor(access = AccessLevel.PRIVATE)
final class LocalCompaction implements ModelAccess {
  /** 本机模型版本仅在此次操作的生命周期内有效。 */
  private final ModelConfiguration configuration;

  /** 本次来自私有管道的凭据，不进入指纹、摘要或数据库。 */
  private final String credential;

  static Map<String, ?> compact(
      LocalStore store,
      LocalEngine engine,
      Conversation current,
      String provider,
      String model,
      String key,
      String operation,
      String instruction) {
    try {
      String focus = CompactionTranscriptFormatter.normalizeInstruction(instruction);
      String fingerprint =
          DigestUtils.sha256Hex(
              JsonUtils.toCanonicalJson(
                  List.of(provider, model, StringUtils.defaultString(focus))));
      LocalDatabase database = store.database();
      SqliteSummaries summaries = new SqliteSummaries(current, operation, fingerprint);
      Map<String, ?> replay = database.read(summaries::receipt);
      if (replay != null) {
        return withUsage(store, current, replay);
      }
      SqliteSummaries.Source source = database.read(summaries::prepare);
      ModelConfiguration config =
          LocalModels.configuration(Conversation.OWNER_ID, operation, provider, model);
      LocalCompaction access = new LocalCompaction(config, key);
      CompactionSummaryRequest request =
          CompactionSummaryRequest.builder()
              .ownerId(config.ownerId())
              .conversationId(current.id())
              .modelVersion(config.id())
              .options(LocalModels.OPTIONS)
              .instruction(focus)
              .sourceTranscript(source.history().text())
              .build();
      String result = await(engine.summarizer(access).summarize(request));
      String summary = source.history().summary(result);
      Map<String, ?> receipt = database.write(db -> summaries.save(db, source, summary));
      return withUsage(store, current, receipt);
    } catch (BusinessException failure) {
      throw new LocalFailure(
          failure.getCode() == ErrorCode.INVALID_INPUT
              ? LocalFailure.INVALID
              : LocalFailure.modelError(failure));
    }
  }

  private static Map<String, ?> withUsage(
      LocalStore store, Conversation current, Map<String, ?> receipt) {
    Map<String, Object> response = new LinkedHashMap<>(receipt);
    response.put("contextUsage", LocalContext.usage(store, current));
    return response;
  }

  private static String await(CompletableFuture<String> pending) {
    try {
      return pending.get();
    } catch (InterruptedException interrupted) {
      pending.cancel(true);
      Thread.currentThread().interrupt();
      throw new LocalFailure(LocalFailure.CANCELLED);
    } catch (ExecutionException failure) {
      throw new LocalFailure(LocalFailure.modelError(failure));
    }
  }

  @Override
  public Optional<ModelConfiguration> pinned(String owner, String version) {
    return configuration.ownerId().equals(owner) && configuration.id().equals(version)
        ? Optional.of(configuration)
        : Optional.empty();
  }

  @Override
  public String key(ModelConfiguration value) {
    if (configuration != value) {
      throw new LocalFailure(LocalFailure.AUTH);
    }
    return credential;
  }
}
