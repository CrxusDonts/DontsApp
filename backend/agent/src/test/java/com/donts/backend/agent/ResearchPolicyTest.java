package com.donts.backend.agent;

import static org.assertj.core.api.Assertions.assertThat;

import com.donts.backend.agent.domain.task.cloud.service.ResearchPolicy;
import org.junit.jupiter.api.Test;

class ResearchPolicyTest {
  @Test
  void currentCitationsValidateOnlyActualMarkdownLinks() {
    var allowed = java.util.Set.of("one");
    assertThat(ResearchPolicy.missingCitations("普通回答", allowed)).isEmpty();
    assertThat(ResearchPolicy.missingCitations("[来源](dontsapp-material:one)", allowed)).isEmpty();
    assertThat(
            ResearchPolicy.missingCitations("[来源][ref]\n\n[ref]: dontsapp-material:other", allowed))
        .containsExactly("other");
    assertThat(ResearchPolicy.missingCitations("<dontsapp-material:other>", allowed))
        .containsExactly("other");
    assertThat(
            ResearchPolicy.missingCitations(
                "`[例子](dontsapp-material:other)`\n\n```\n[d](dontsapp-material:other)\n```",
                allowed))
        .isEmpty();
  }
}
