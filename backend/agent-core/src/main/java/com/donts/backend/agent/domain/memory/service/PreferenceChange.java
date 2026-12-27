package com.donts.backend.agent.domain.memory.service;

import com.donts.backend.agent.domain.memory.model.PreferenceCandidate;
import com.donts.backend.agent.domain.memory.model.PreferenceEvidence;
import com.donts.backend.agent.domain.memory.model.PreferenceOutcome;
import com.donts.backend.agent.domain.memory.model.PreferenceReceipt;
import com.donts.backend.agent.domain.memory.model.PreparedPreference;
import java.util.List;
import java.util.UUID;
import org.apache.commons.lang3.StringUtils;

/**
 * 两端的偏好变更规则。宿主提供已授权的记忆范围，负责在提交前再次核对执行权和修订。
 *
 * @param before 被替换或撤回的有效条目
 * @param after 新增或更正后的有效条目
 * @param receipt 仅在允许的变更提交后才对外确认，拒绝与重复不写库
 */
public record PreferenceChange(
    PreferenceCandidate before, PreferenceCandidate after, PreferenceReceipt receipt) {
  /** 按账号和目录授权限定的现有记忆。宿主负责把规范化的主题和范围映射到持久化索引。 */
  public interface Scope {
    PreferenceCandidate byTopic(String normalizedTopic, String normalizedScope);

    List<PreferenceCandidate> items();

    /** 同一范围的相同正文不能靠改变主题重复写入。更正时排除正在修改的记录。 */
    default boolean hasContent(String scope, String content, String except) {
      List<String> key = PreferenceTextSanitizer.contentKey(scope, content);
      return items().stream()
          .filter(item -> !item.id().equals(except))
          .anyMatch(
              item -> key.equals(PreferenceTextSanitizer.contentKey(item.scope(), item.content())));
    }

    int activeCount();
  }

  public boolean applies() {
    return receipt.outcome() == PreferenceOutcome.SAVED
        || receipt.outcome() == PreferenceOutcome.FORGOTTEN;
  }

  public static PreferenceChange save(Scope scope, int capacity, PreferenceEvidence evidence) {
    PreferenceValidator.Preparation prepared = PreferenceValidator.prepare(evidence);
    return prepared.rejection() == null
        ? save(scope, capacity, prepared.preference())
        : declined(prepared.rejection());
  }

  private static PreferenceChange save(Scope scope, int capacity, PreparedPreference item) {
    PreferenceReceipt duplicate = duplicate(scope, item);
    return duplicate == null
        ? create(scope, capacity, item.topic(), item.scope(), item.assertion())
        : declined(duplicate);
  }

  /** 云端后台观察也先检查重复，独立来源和证据水位另由宿主确认。 */
  public static PreferenceReceipt duplicate(Scope scope, PreparedPreference item) {
    PreferenceCandidate existing = scope.byTopic(item.normalizedTopic(), item.normalizedScope());
    if (existing != null) {
      return PreferenceReceipt.unchanged(
          existing.id(),
          existing.revision(),
          "同一主题与适用范围下已有生效记忆，未重复新增。",
          "若需更新该条记忆，请调用 action=correct 并传入本回执的 memoryId 和 revision。");
    }
    if (scope.hasContent(item.scope(), item.assertion(), null)) {
      return PreferenceReceipt.unchanged(null, null, "已存在相同内容的生效记忆，无需重复写入。", null);
    }
    return null;
  }

  public static PreferenceChange create(
      Scope scope, int capacity, String topic, String range, String content) {
    if (scope.activeCount() >= capacity) {
      return declined(
          PreferenceReceipt.rejected(
              "个人长期记忆已达上限（" + capacity + " 条），无法继续新增。",
              "请先使用 action=forget 清理过时记忆，或用 action=correct 合并更新已有条目。"));
    }
    PreferenceCandidate next =
        new PreferenceCandidate(UUID.randomUUID().toString(), 1L, topic, range, content);
    return saved(null, next);
  }

  public static PreferenceChange correct(
      Scope scope, PreferenceCandidate before, long revision, PreferenceEvidence evidence) {
    if (!current(before, revision)) {
      return stale();
    }
    PreferenceValidator.Preparation prepared =
        PreferenceValidator.prepare(
            evidence == null
                ? null
                : new PreferenceEvidence(
                    StringUtils.defaultIfBlank(evidence.topic(), before.topic()),
                    StringUtils.defaultIfBlank(evidence.scope(), before.scope()),
                    evidence.assertion(),
                    evidence.quote()));
    if (prepared.rejection() != null) {
      return declined(prepared.rejection());
    }
    PreparedPreference item = prepared.preference();
    PreferenceCandidate existing = scope.byTopic(item.normalizedTopic(), item.normalizedScope());
    if (existing != null && !existing.id().equals(before.id())) {
      return declined(PreferenceReceipt.rejected("更新后的主题与适用范围已与另一条生效记忆冲突。", "请修改已有条目，或保留原主题。"));
    }
    if (scope.hasContent(item.scope(), item.assertion(), before.id())) {
      return declined(PreferenceReceipt.rejected("已有相同内容的生效记忆。", "请先查询并核对已有条目。"));
    }
    PreferenceCandidate next =
        new PreferenceCandidate(
            before.id(),
            Math.incrementExact(revision),
            item.topic(),
            item.scope(),
            item.assertion());
    return saved(before, next);
  }

  public static PreferenceChange forget(PreferenceCandidate before, long revision) {
    return current(before, revision)
        ? new PreferenceChange(
            before, null, PreferenceReceipt.forgotten(before.id(), Math.incrementExact(revision)))
        : stale();
  }

  public static boolean current(PreferenceCandidate entry, long revision) {
    return entry != null && revision > 0 && entry.revision() == revision;
  }

  private static PreferenceChange saved(PreferenceCandidate before, PreferenceCandidate next) {
    return new PreferenceChange(
        before,
        next,
        PreferenceReceipt.saved(
            next.id(), next.revision(), before == null ? "已保存长期记忆并立即生效。" : "已更正个人记忆并立即生效。"));
  }

  private static PreferenceChange stale() {
    return declined(
        PreferenceReceipt.rejected(
            "目标记忆不存在、已撤回或修订号已过期。", "请核实 memory(action=list) 中的最新 id 与 revision。"));
  }

  private static PreferenceChange declined(PreferenceReceipt receipt) {
    return new PreferenceChange(null, null, receipt);
  }
}
