package com.donts.backend.agent.infrastructure.engine.cloud;

import static org.assertj.core.api.Assertions.assertThat;

import com.donts.backend.agent.infrastructure.engine.model.cloud.AgentModelProperties;
import org.junit.jupiter.api.Test;

class AgentModelPropertiesTest {
  @Test
  void deploymentPropertiesOnlyProvideNetworkAndReviewPolicy() throws Exception {
    var properties = new AgentModelProperties();
    assertThat(properties.allowsLoopbackHttp()).isFalse();
    assertThat(
            java.beans.Introspector.getBeanInfo(AgentModelProperties.class)
                .getPropertyDescriptors())
        .extracting(java.beans.PropertyDescriptor::getName)
        .doesNotContain("baseUrl", "apiKey", "modelName", "apiStyle", "reasoningSummary");
  }
}
