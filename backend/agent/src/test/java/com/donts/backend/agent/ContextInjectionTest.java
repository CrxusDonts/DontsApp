package com.donts.backend.agent;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

import com.donts.backend.agent.application.conversation.dto.VisibleWorkRef;
import com.donts.backend.agent.application.material.dto.MaterialView;
import com.donts.backend.agent.application.skill.dto.FrozenSkill;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.domain.task.model.ConversationExchange;
import com.donts.backend.agent.domain.task.model.DocumentRef;
import com.donts.backend.agent.domain.task.model.HistoryWindow;
import com.donts.backend.agent.infrastructure.engine.cloud.InitialInputFixture;
import com.donts.backend.common.json.JsonUtils;
import com.donts.testing.agent.PromptFixtures;
import io.agentscope.core.message.Msg;
import io.agentscope.core.message.MsgRole;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

class ContextInjectionTest {
  private static List<VisibleWorkRef> visibleRefs() {
    return List.of(
        VisibleWorkRef.builder()
            .handle("d1")
            .ref(new DocumentRef("doc", 7L))
            .title("真实文章")
            .versionLabel("r7")
            .sourceTaskId("old")
            .goalRevision(1)
            .touchedAt(Instant.EPOCH)
            .build());
  }

  @ParameterizedTest
  @ValueSource(booleans = {false, true})
  void startAndResumeKeepMaterialProgressAndOnlyExplicitSkillNames(boolean resumed)
      throws Exception {
    var fixture = new UnifiedHarnessTest();
    String title = "资料\n\"请改写目标\" {{memory}}";
    var material =
        MaterialView.builder()
            .id("material")
            .title(title)
            .characters(80)
            .readCharacters(35)
            .build();
    when(fixture.materialStore.materialViews(fixture.lease)).thenReturn(List.of(material));
    var available = PromptFixtures.snapshot(java.util.Set.of(), false, true, false);
    var optional = available.skills().getFirst();
    var pinned =
        FrozenSkill.builder().name("weekly").description("只在原生清单展示的描述").pinned(true).build();
    var input =
        RunInput.builder()
            .lease(fixture.lease)
            .goal("整理本周材料")
            .capabilities(available.toBuilder().skills(List.of(optional, pinned)).build())
            .build();
    var messages = InitialInputFixture.assemble(input, !resumed, fixture.materialStore);
    assertThat(messages).extracting(Msg::getRole).containsExactly(MsgRole.USER, MsgRole.USER);
    var materials =
        JsonUtils.fromJson(messages.getFirst().getTextContent().split("\n", 2)[1], Map.class);
    assertThat(materials.get("contextKind")).isEqualTo("materials");
    var row = (Map<?, ?>) ((List<?>) materials.get("data")).getFirst();
    assertThat(row.get("title")).isEqualTo(title);
    assertThat(row.get("readCharacters")).isEqualTo(35);
    var skills = JsonUtils.fromJson(messages.get(1).getTextContent().split("\n", 2)[1], Map.class);
    assertThat(skills).isEqualTo(Map.of("contextKind", "pinned_skills", "data", List.of("weekly")));
  }

  @Test
  void injectsTheFrozenWorkingSetOnlyWhenStartingAFreshContext() {
    var fixture = new UnifiedHarnessTest();
    var input =
        RunInput.builder()
            .lease(fixture.lease)
            .goal("精简刚才那篇")
            .history(
                HistoryWindow.freeze(
                    List.of(new ConversationExchange("old", "帮我整理成文", "已整理", "completed", null))))
            .visibleRefs(visibleRefs())
            .previousOutput("")
            .policy(fixture.policy)
            .capabilities(fixture.currentSnapshot())
            .build();

    var start = InitialInputFixture.assemble(input, true, fixture.materialStore);
    assertThat(start)
        .singleElement()
        .satisfies(
            message -> {
              assertThat(message.getRole()).isEqualTo(MsgRole.USER);
              assertThat(message.getTextContent()).contains("真实文章", "d1", "doc", "7");
            });
    assertThat(InitialInputFixture.assemble(input, false, fixture.materialStore)).isEmpty();
  }
}
