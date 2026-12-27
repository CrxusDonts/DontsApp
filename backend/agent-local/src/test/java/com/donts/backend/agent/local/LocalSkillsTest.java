package com.donts.backend.agent.local;

import static org.assertj.core.api.Assertions.assertThat;

import com.donts.backend.agent.application.skill.BuiltInSkillCatalog;
import com.donts.backend.agent.application.skill.dto.FrozenSkill;
import com.donts.backend.agent.infrastructure.engine.skill.AgentScopeSkillMarkdownParser;
import java.util.List;
import org.junit.jupiter.api.Test;

class LocalSkillsTest {
  @Test
  void onlyAdmittedSnapshotsCanReadTheirExactBundledPaths() {
    LocalSkills local = new LocalSkills();
    BuiltInSkillCatalog catalog = new BuiltInSkillCatalog(new AgentScopeSkillMarkdownParser());
    assertThat(local.frozen())
        .extracting(FrozenSkill::id)
        .containsExactly("builtin:technical-writing", "builtin:interactive-visual");
    for (FrozenSkill frozen : local.frozen()) {
      assertThat(frozen.builtin()).isTrue();
      assertThat(frozen.pinned()).isFalse();
      assertThat(local.listRuntimeFiles(Conversation.OWNER_ID, frozen)).containsExactly("SKILL.md");
      assertThat(local.readRuntimeFile(Conversation.OWNER_ID, frozen, "SKILL.md"))
          .contains(catalog.findById(frozen.id()).orElseThrow().skillMd());
    }

    FrozenSkill writing = local.frozen().getFirst();
    for (FrozenSkill rejected :
        List.of(
            catalog.findByName("knowledge-synthesis").orElseThrow().freeze(false),
            catalog.findByName("data-analysis-chart").orElseThrow().freeze(false),
            writing.toBuilder().id("custom-id").builtin(false).build(),
            writing.toBuilder().name("interactive-visual").build(),
            writing.toBuilder().description("changed").build(),
            writing.toBuilder().revision(writing.revision() + 1).build(),
            writing.toBuilder().hasFiles(true).build(),
            writing.toBuilder().pinned(true).build())) {
      assertThat(local.listRuntimeFiles(Conversation.OWNER_ID, rejected)).isEmpty();
      assertThat(local.readRuntimeFile(Conversation.OWNER_ID, rejected, "SKILL.md")).isEmpty();
    }
    for (String path :
        List.of(
            "../interactive-visual/SKILL.md",
            "/agent-skills/technical-writing/SKILL.md",
            "references/chart-style.md",
            "./SKILL.md",
            "skill.md")) {
      assertThat(local.readRuntimeFile(Conversation.OWNER_ID, writing, path)).isEmpty();
    }
  }
}
