package com.donts.backend.agent.application.memory.cloud;

import com.donts.backend.agent.application.memory.cloud.dto.MemoryReviewSource;
import com.donts.backend.agent.application.memory.cloud.dto.PreferenceReviewSnapshot;
import com.donts.backend.agent.application.memory.cloud.dto.PreferenceSuggestion;
import com.donts.backend.agent.application.memory.cloud.port.MemoryReviewProcessor;
import com.donts.backend.agent.application.memory.cloud.port.PersonalMemorySemanticGuard;
import com.donts.backend.agent.application.memory.cloud.port.PreferenceAnalyzer;
import com.donts.backend.agent.application.memory.cloud.port.PreferenceReviewStore;
import com.donts.backend.agent.domain.memory.service.PreferenceTextSanitizer;
import java.util.ArrayList;
import java.util.List;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.stereotype.Service;

/** 仅做纯结构清理（去引用块/代码块/凭据行）后交由后台模型纯语义判断是否形成、印证、更正或撤回长期偏好。 */
@Service
public class PreferenceConsolidation implements MemoryReviewProcessor {
  /** 后台语义比较，仅调来源任务绑定的模型。 */
  private final PreferenceAnalyzer analyzer;

  /** 与在线工具共享的个人记忆。 */
  private final PreferenceReviewStore store;

  /** 可选写时语义去重门控，在提交事务外拦截与既有生效记忆语义重复的新增/观察建议。 */
  private final PersonalMemorySemanticGuard semanticGuard;

  public PreferenceConsolidation(
      PreferenceAnalyzer analyzer,
      PreferenceReviewStore store,
      ObjectProvider<PersonalMemorySemanticGuard> semanticGuardProvider) {
    this.analyzer = analyzer;
    this.store = store;
    this.semanticGuard = semanticGuardProvider.getIfAvailable();
  }

  @Override
  public Runnable prepare(MemoryReviewSource source) {
    String cleaned = PreferenceTextSanitizer.forReview(source.content());
    if (cleaned.isEmpty()) {
      return () -> {};
    }
    PreferenceReviewSnapshot before = store.snapshot(source.ownerId());
    List<PreferenceSuggestion> suggestions =
        analyzer.analyze(source, cleaned, before.active(), before.pending());
    List<PreferenceSuggestion> filtered = filterSemanticDuplicates(source, suggestions);
    return () -> {
      if (!filtered.isEmpty()) {
        store.apply(source, before, filtered);
      }
    };
  }

  private List<PreferenceSuggestion> filterSemanticDuplicates(
      MemoryReviewSource source, List<PreferenceSuggestion> suggestions) {
    if (suggestions == null || suggestions.isEmpty()) {
      return List.of();
    }
    if (semanticGuard == null) {
      return suggestions;
    }
    List<PreferenceSuggestion> kept = new ArrayList<>(suggestions.size());
    for (PreferenceSuggestion suggestion : suggestions) {
      if (isSaveOrObserve(suggestion) && semanticGuard.isDuplicate(source, suggestion.evidence())) {
        continue;
      }
      kept.add(suggestion);
    }
    return List.copyOf(kept);
  }

  private static boolean isSaveOrObserve(PreferenceSuggestion suggestion) {
    return suggestion != null
        && (suggestion.action() == PreferenceSuggestion.Action.SAVE
            || suggestion.action() == PreferenceSuggestion.Action.OBSERVE);
  }
}
