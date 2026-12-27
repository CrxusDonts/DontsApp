package com.donts.backend.desktop;

import static org.assertj.core.api.Assertions.assertThat;

import com.donts.backend.agent.application.skill.BuiltInSkillCatalog;
import com.donts.backend.agent.application.skill.dto.FrozenSkill;
import com.donts.backend.agent.infrastructure.engine.skill.AgentScopeSkillMarkdownParser;
import java.util.List;
import org.junit.jupiter.api.Test;

class DesktopSkillsTest {
  @Test
  void onlyAdmittedSnapshotsCanReadTheirExactBundledPaths() {
    DesktopSkills desktop = new DesktopSkills();
    BuiltInSkillCatalog catalog = new BuiltInSkillCatalog(new AgentScopeSkillMarkdownParser());
    assertThat(desktop.frozen())
        .extracting(FrozenSkill::id)
        .containsExactly("builtin:technical-writing", "builtin:interactive-visual");
    for (FrozenSkill frozen : desktop.frozen()) {
      assertThat(frozen.builtin()).isTrue();
      assertThat(frozen.pinned()).isFalse();
      assertThat(desktop.listRuntimeFiles("desktop", frozen)).containsExactly("SKILL.md");
      assertThat(desktop.readRuntimeFile("desktop", frozen, "SKILL.md"))
          .contains(catalog.findById(frozen.id()).orElseThrow().skillMd());
    }

    FrozenSkill writing = desktop.frozen().getFirst();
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
      assertThat(desktop.listRuntimeFiles("desktop", rejected)).isEmpty();
      assertThat(desktop.readRuntimeFile("desktop", rejected, "SKILL.md")).isEmpty();
    }
    for (String path :
        List.of(
            "../interactive-visual/SKILL.md",
            "/agent-skills/technical-writing/SKILL.md",
            "references/chart-style.md",
            "./SKILL.md",
            "skill.md")) {
      assertThat(desktop.readRuntimeFile("desktop", writing, path)).isEmpty();
    }
  }
}
