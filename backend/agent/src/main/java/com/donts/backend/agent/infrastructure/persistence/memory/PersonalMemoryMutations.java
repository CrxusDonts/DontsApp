package com.donts.backend.agent.infrastructure.persistence.memory;

import com.donts.backend.agent.application.memory.dto.MemorySettings;
import com.donts.backend.agent.application.memory.dto.PendingPreferenceCandidate;
import com.donts.backend.agent.application.memory.dto.PersonalMemory;
import com.donts.backend.agent.application.memory.dto.PreferenceCandidate;
import com.donts.backend.agent.application.memory.dto.PreferenceEvidence;
import com.donts.backend.agent.application.memory.dto.PreferenceOutcome;
import com.donts.backend.agent.application.memory.dto.PreferenceReceipt;
import com.donts.backend.agent.application.memory.port.PersonalMemoryStore;
import com.donts.backend.agent.application.memory.preference.PreferenceChange;
import com.donts.backend.agent.application.memory.preference.PreferenceValidator;
import com.donts.backend.agent.application.memory.preference.PreparedPreference;
import com.donts.backend.agent.domain.memory.service.PersonalMemoryPolicy;
import com.donts.backend.agent.domain.memory.service.PreferenceTextSanitizer;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import com.donts.backend.common.validation.UuidValidator;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.List;
import java.util.Objects;
import java.util.UUID;

/** 个人长期记忆的任务与后台回顾写入引擎：承载配额、水位、幂等、修订检查及变更回执项组装（运行于调用方事务与锁内）。 */
final class PersonalMemoryMutations {
  /** 更正动作操作名。 */
  private static final String ACTION_CORRECT = "correct";

  /** 撤回动作操作名。 */
  private static final String ACTION_FORGET = "forget";

  /** 持久化访问 Mapper。 */
  private final PersonalMemoryMapper mapper;

  PersonalMemoryMutations(PersonalMemoryMapper mapper) {
    this.mapper = mapper;
  }

  /** 核验当前运行来源于用户亲自发出的对话消息（拒绝定时任务或系统合成任务写记忆）。 */
  private static PreferenceReceipt verifyUserAuthored(MemoryEvidenceSource source) {
    if (source == null || !source.userAuthored()) {
      return PreferenceReceipt.rejected("当前任务并非用户直接发出的消息，禁止写入或变更个人记忆。", "仅在用户直接对话请求时操作个人记忆。");
    }
    return null;
  }

  private static PreferenceValidator.Preparation verified(
      MemoryEvidenceSource source, PreferenceEvidence evidence) {
    PreferenceReceipt rejected = verifyUserAuthored(source);
    return rejected == null
        ? PreferenceValidator.prepare(evidence)
        : PreferenceValidator.Preparation.ofRejection(rejected);
  }

  /** @param mapper 原账号锁内的持久化查询
   * @param owner 已核对用户身份的账号
   */
  private record Account(PersonalMemoryMapper mapper, String owner)
      implements PersonalMemoryStore.Scope {
    @Override
    public PersonalMemory byTopic(String key) {
      return mapper.activePreference(owner, key);
    }

    @Override
    public boolean hasContent(String scope, String normalized, String except) {
      return mapper.hasSameQuote(owner, scope, normalized, except);
    }

    @Override
    public int activeCount() {
      return mapper.countActive(owner);
    }
  }

  MemorySettings settings(String owner) {
    MemorySettings settings = mapper.settings(owner);
    return settings == null ? new MemorySettings(true, 1) : settings;
  }

  /** 前台语义检索与最终写入共用同一份来源、字段和时效校验。 */
  PreferenceValidator.Preparation prepareSave(
      MemoryEvidenceSource source, PreferenceEvidence evidence) {
    String owner = source.ownerId();
    if (!settings(owner).enabled()) {
      return PreferenceValidator.Preparation.ofRejection(PreferenceReceipt.disabled());
    }
    PreferenceValidator.Preparation prepared = verified(source, evidence);
    if (prepared.rejection() != null) {
      return prepared;
    }
    if (!freshForOwner(source, owner)) {
      return PreferenceValidator.Preparation.rejected(
          "当前消息早于最近一次记忆清空或重置时间，不能重新写入。", "请基于用户最新的明确指令保存偏好。");
    }
    return prepared;
  }

  MemoryMutationResult observe(MemoryEvidenceSource source, PreferenceEvidence evidence) {
    PreferenceValidator.Preparation prepared = prepareSave(source, evidence);
    if (prepared.rejection() != null) {
      return MemoryMutationResult.withoutEvent(prepared.rejection());
    }
    PreparedPreference preference = prepared.preference();
    String key =
        PreferenceValidator.preferenceKey(
            preference.normalizedTopic(), preference.normalizedScope());
    PreferenceReceipt duplicate = checkDuplicateOrStale(source, source.ownerId(), key, preference);
    if (duplicate != null) {
      return MemoryMutationResult.withoutEvent(duplicate);
    }
    return save(source, key, preference.topic(), preference.scope(), preference.assertion());
  }

  MemoryMutationResult observePending(MemoryEvidenceSource source, PreferenceEvidence evidence) {
    String owner = source.ownerId();
    if (!settings(owner).enabled()) {
      return MemoryMutationResult.withoutEvent(PreferenceReceipt.disabled());
    }
    PreferenceValidator.Preparation prepared = verified(source, evidence);
    if (prepared.rejection() != null) {
      return MemoryMutationResult.withoutEvent(prepared.rejection());
    }
    if (!source.independent()) {
      return MemoryMutationResult.withoutEvent(
          PreferenceReceipt.rejected("当前非独立任务，暂不记录后台待印证观察。", null));
    }
    if (!freshForOwner(source, owner)) {
      return MemoryMutationResult.withoutEvent(
          PreferenceReceipt.rejected("当前消息早于最近一次记忆清空或重置时间，不能记录观察。", null));
    }
    PreparedPreference preference = prepared.preference();
    String key =
        PreferenceValidator.preferenceKey(
            preference.normalizedTopic(), preference.normalizedScope());
    PreferenceReceipt duplicate = checkDuplicateOrStale(source, owner, key, preference);
    if (duplicate != null) {
      return MemoryMutationResult.withoutEvent(duplicate);
    }
    mapper.pruneEvidence(owner);
    String assertionHash = DigestUtils.sha256Hex(preference.normalizedAssertion());
    PendingPreference prior = mapper.pendingPreference(owner, key);
    if (prior != null
        && (source.taskId().equals(prior.taskId()) || !fresh(source, prior.observedAt()))) {
      return MemoryMutationResult.withoutEvent(
          PreferenceReceipt.observed("本任务已记录该偏好观察；在另一独立任务再次出现或用户明确确认后将自动生效。"));
    }
    if (prior == null || !prior.assertionHash().equals(assertionHash)) {
      if (prior == null
          && mapper.evidenceCount(owner) >= MybatisPersonalMemoryStore.MAX_PENDING_OBSERVATIONS) {
        return MemoryMutationResult.withoutEvent(
            PreferenceReceipt.rejected(
                "待复核偏好观察已达上限（"
                    + MybatisPersonalMemoryStore.MAX_PENDING_OBSERVATIONS
                    + " 条），暂无法新增观察。",
                null));
      }
      mapper.recordEvidence(
          source,
          key,
          assertionHash,
          preference.topic(),
          preference.scope(),
          preference.assertion(),
          preference.quote());
      return MemoryMutationResult.withoutEvent(
          PreferenceReceipt.observed("已记录一次偏好观察；在另一独立任务再次出现或用户明确确认时将正式生效。"));
    }
    return save(source, key, preference.topic(), preference.scope(), preference.assertion());
  }

  MemoryMutationResult confirm(
      MemoryEvidenceSource source,
      PreferenceEvidence evidence,
      PendingPreferenceCandidate earlier) {
    String owner = source.ownerId();
    PreferenceValidator.Preparation prepared = verified(source, evidence);
    if (prepared.rejection() != null) {
      return MemoryMutationResult.withoutEvent(null);
    }
    PreparedPreference preference = prepared.preference();
    if (!source.independent()
        || !settings(owner).enabled()
        || !freshForOwner(source, owner)
        || !Objects.equals(earlier.scope(), preference.scope())) {
      return MemoryMutationResult.withoutEvent(null);
    }
    PendingPreference pending = mapper.pendingPreference(owner, earlier.key());
    if (pending == null
        || source.taskId().equals(pending.taskId())
        || !fresh(source, pending.observedAt())
        || !fresh(source, mapper.lastPreferenceChange(owner, earlier.key()))
        || mapper.activePreference(owner, earlier.key()) != null
        || mapper.hasSameQuote(
            owner,
            preference.scope(),
            PreferenceTextSanitizer.normalizeContent(preference.assertion()),
            null)) {
      return MemoryMutationResult.withoutEvent(null);
    }
    MemoryMutationResult saved =
        save(source, earlier.key(), earlier.topic(), earlier.scope(), preference.assertion());
    if (saved.receipt().outcome() == PreferenceOutcome.SAVED) {
      String current =
          PreferenceValidator.preferenceKey(
              preference.normalizedTopic(), preference.normalizedScope());
      if (!current.equals(earlier.key())) {
        mapper.clearTaskEvidence(owner, current, source.taskId());
      }
      return new MemoryMutationResult(
          saved.receipt(),
          PersonalMemoryEventPublisher.updatedItem(
              saved.receipt().memoryId(),
              earlier.topic(),
              preference.assertion(),
              saved.receipt().revision()));
    }
    return MemoryMutationResult.withoutEvent(saved.receipt());
  }

  MemoryMutationResult correct(
      MemoryEvidenceSource source, String id, long revision, PreferenceEvidence evidence) {
    String owner = source.ownerId();
    if (!settings(owner).enabled()) {
      return MemoryMutationResult.withoutEvent(PreferenceReceipt.disabled());
    }
    PreferenceReceipt authRejection = verifyUserAuthored(source);
    if (authRejection != null) {
      return MemoryMutationResult.withoutEvent(authRejection);
    }
    String assertion =
        PersonalMemoryPolicy.safeText(
            evidence == null ? null : evidence.assertion(), PersonalMemoryPolicy.ASSERTION_LIMIT);
    if (assertion == null) {
      return MemoryMutationResult.withoutEvent(
          PreferenceReceipt.rejected(
              "更新后的 assertion 缺失、超出 1000 字符或包含敏感凭据。", "请提供 1–1000 字符的清晰规则正文作为 assertion。"));
    }
    String target = UuidValidator.requireCanonical(id);
    String op = taskOperation(source, ACTION_CORRECT, target);
    String fingerprint = DigestUtils.sha256Hex(JsonUtils.toJson(List.of(revision, assertion)));
    PreferenceOutcome previous = result(owner, op, fingerprint, PreferenceOutcome.class);
    if (previous != null) {
      return MemoryMutationResult.withoutEvent(
          PreferenceReceipt.saved(target, revision + 1, "已更正指定个人记忆。"));
    }
    PreferenceChange change =
        PreferenceChange.correct(
            new Account(mapper, owner), editable(source, owner, target), revision, evidence);
    if (!change.applies()) {
      return MemoryMutationResult.withoutEvent(change.receipt());
    }
    PreferenceCandidate next = change.after();
    String topic = next.topic();
    String scope = next.scope();
    String key = PreferenceChange.topicKey(next);
    if (mapper.updatePreference(source, target, revision, assertion, key, topic, scope) != 1) {
      throw new BusinessException(ErrorCode.REVISION_CONFLICT);
    }
    PersonalMemory saved = mapper.get(owner, target);
    mapper.redact(owner, target, JsonUtils.toJson(saved));
    invalidateAllEvidence(owner, source);
    mapper.record(owner, op, fingerprint, JsonUtils.toJson(PreferenceOutcome.SAVED));
    return new MemoryMutationResult(
        change.receipt(),
        PersonalMemoryEventPublisher.updatedItem(target, topic, assertion, saved.revision()));
  }

  MemoryMutationResult forget(MemoryEvidenceSource source, String id, long revision) {
    String owner = source.ownerId();
    if (!settings(owner).enabled()) {
      return MemoryMutationResult.withoutEvent(PreferenceReceipt.disabled());
    }
    PreferenceReceipt authRejection = verifyUserAuthored(source);
    if (authRejection != null) {
      return MemoryMutationResult.withoutEvent(authRejection);
    }
    String target = UuidValidator.requireCanonical(id);
    String op = taskOperation(source, ACTION_FORGET, target);
    String fingerprint = DigestUtils.sha256Hex(JsonUtils.toJson(List.of(ACTION_FORGET, revision)));
    PreferenceOutcome previous = result(owner, op, fingerprint, PreferenceOutcome.class);
    if (previous != null) {
      return MemoryMutationResult.withoutEvent(PreferenceReceipt.forgotten(target, revision + 1));
    }
    PreferenceChange change = PreferenceChange.forget(editable(source, owner, target), revision);
    if (!change.applies()) {
      return MemoryMutationResult.withoutEvent(change.receipt());
    }
    String existingTopic = change.before().topic();
    invalidateAllEvidence(owner, source);
    if (mapper.revoke(owner, target, revision, source.createdAt()) != 1) {
      throw new BusinessException(ErrorCode.REVISION_CONFLICT);
    }
    PersonalMemory revoked = mapper.get(owner, target);
    mapper.redact(owner, target, JsonUtils.toJson(revoked));
    mapper.record(owner, op, fingerprint, JsonUtils.toJson(PreferenceOutcome.FORGOTTEN));
    return new MemoryMutationResult(
        change.receipt(),
        PersonalMemoryEventPublisher.forgottenItem(target, existingTopic, revoked.revision()));
  }

  void retireDuplicate(String owner, PersonalMemory memory) {
    String topic = mapper.preferenceTopic(owner, memory.id());
    if (mapper.revoke(owner, memory.id(), memory.revision(), null) != 1) {
      throw new BusinessException(ErrorCode.REVISION_CONFLICT);
    }
    mapper.redact(owner, memory.id(), JsonUtils.toJson(mapper.get(owner, memory.id())));
    String normalizedTopic = topic == null ? null : PreferenceTextSanitizer.normalizeKey(topic);
    String normalizedScope =
        memory.scope() == null ? null : PreferenceTextSanitizer.normalizeKey(memory.scope());
    mapper.clearPreferenceEvidence(
        owner, PreferenceValidator.preferenceKey(normalizedTopic, normalizedScope));
  }

  boolean alreadyHandled(MemoryEvidenceSource source, String action, String target) {
    return mapper.used(source.ownerId(), taskOperation(source, action, target)) > 0;
  }

  void invalidateAllEvidence(String owner, MemoryEvidenceSource source) {
    mapper.initialize(owner);
    Instant after = source == null ? null : source.createdAt();
    mapper.invalidateEvidence(owner, source == null ? null : source.id(), after);
    mapper.clearEvidence(owner, after);
  }

  <T> T result(String owner, String op, String hash, Class<T> type) {
    String previous = mapper.result(owner, op, hash);
    if (previous != null) {
      return JsonUtils.fromJson(previous, type);
    }
    if (mapper.used(owner, op) > 0) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    return null;
  }

  private PreferenceReceipt checkDuplicateOrStale(
      MemoryEvidenceSource source, String owner, String key, PreparedPreference preference) {
    PreferenceReceipt duplicate =
        PreferenceChange.duplicate(new Account(mapper, owner), preference);
    if (duplicate != null) {
      return duplicate;
    }
    if (!fresh(source, mapper.lastPreferenceChange(owner, key))) {
      return PreferenceReceipt.rejected("该主题存在更新的记忆变更记录，当前旧消息不能覆盖。", "请结合用户最新消息操作。");
    }
    return null;
  }

  private MemoryMutationResult save(
      MemoryEvidenceSource source, String key, String topic, String scope, String content) {
    PreferenceChange change =
        PreferenceChange.create(
            new Account(mapper, source.ownerId()),
            MybatisPersonalMemoryStore.MAX_ACTIVE_MEMORIES,
            topic,
            scope,
            content);
    if (!change.applies()) {
      return MemoryMutationResult.withoutEvent(change.receipt());
    }
    String id = change.after().id();
    mapper.insertPreference(source, id, content, key, topic, scope);
    mapper.clearPreferenceEvidence(source.ownerId(), key);
    return new MemoryMutationResult(
        change.receipt(), PersonalMemoryEventPublisher.savedItem(id, topic, content, 1L));
  }

  private PreferenceCandidate editable(MemoryEvidenceSource source, String owner, String id) {
    PersonalMemory memory = mapper.get(owner, id);
    if (memory == null
        || memory.revokedAt() != null
        || !fresh(source, mapper.evidenceAt(owner, memory.id()))
        || !freshForOwner(source, owner)) {
      return null;
    }
    return new PreferenceCandidate(
        id, memory.revision(), mapper.preferenceTopic(owner, id), memory.scope(), memory.content());
  }

  private boolean freshForOwner(MemoryEvidenceSource source, String owner) {
    MemoryEvidenceWatermark watermark = mapper.evidenceWatermark(owner);
    return watermark == null
        || source.id().equals(watermark.evidenceMessageId())
        || fresh(source, watermark.evidenceAfter());
  }

  private static boolean fresh(MemoryEvidenceSource source, Instant after) {
    return source.createdAt() != null && (after == null || source.createdAt().isAfter(after));
  }

  private static String taskOperation(MemoryEvidenceSource source, String action, String target) {
    return UUID.nameUUIDFromBytes(
            (source.id() + ":" + action + ":" + target).getBytes(StandardCharsets.UTF_8))
        .toString();
  }
}
