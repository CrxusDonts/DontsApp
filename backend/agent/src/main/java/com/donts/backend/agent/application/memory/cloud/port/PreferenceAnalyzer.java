package com.donts.backend.agent.application.memory.cloud.port;

import com.donts.backend.agent.application.memory.cloud.dto.MemoryReviewSource;
import com.donts.backend.agent.application.memory.cloud.dto.PendingPreferenceCandidate;
import com.donts.backend.agent.application.memory.cloud.dto.PreferenceSuggestion;
import com.donts.backend.agent.domain.memory.model.PreferenceCandidate;
import java.util.List;

/** 分析一个已核验的用户来源；空列表只表示成功且没有建议。 */
public interface PreferenceAnalyzer {
  List<PreferenceSuggestion> analyze(
      MemoryReviewSource source,
      String evidenceText,
      List<PreferenceCandidate> active,
      List<PendingPreferenceCandidate> pending);
}
