package com.donts.backend.agent.infrastructure.engine.cloud;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.mock;

import com.donts.backend.agent.infrastructure.engine.prompt.AgentPrompt;
import com.donts.backend.agent.infrastructure.engine.prompt.AgentPrompts;
import io.agentscope.core.model.Model;
import io.agentscope.core.state.InMemoryAgentStateStore;
import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.runner.ApplicationContextRunner;

class AgentPromptConfigurationTest {
  @Test
  void springEagerlyLoadsTheSameCatalogBeforeAnyAgentRequest() {
    new ApplicationContextRunner()
        .withUserConfiguration(AgentPromptConfiguration.class)
        .run(
            context -> {
              assertThat(context).hasNotFailed();
              assertThat(context).hasSingleBean(AgentPrompts.class);
              assertThat(context.getBeanFactory().getBeanDefinition("agentPrompts").isLazyInit())
                  .isFalse();
              assertThat(context.getBean(AgentPrompts.class)).isSameAs(AgentPrompts.bundled());
            });
  }

  @Test
  void realHarnessUsesTheBundledAnswerPromptWithoutRequestingAModel() {
    try (var harness = HarnessFixture.minimal(mock(Model.class), new InMemoryAgentStateStore())) {
      assertThat(harness.getDelegate().getSysPrompt()).contains(AgentPrompt.CORE.text());
      assertThat(harness.getToolkit().getToolNames()).isEmpty();
    }
  }
}
