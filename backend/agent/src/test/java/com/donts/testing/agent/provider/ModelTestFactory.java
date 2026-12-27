package com.donts.testing.agent.provider;

import static org.mockito.Mockito.*;

import com.donts.backend.agent.application.model.dto.ModelConfiguration;
import com.donts.backend.agent.application.model.dto.ModelExecutionOptions;
import com.donts.backend.agent.application.model.dto.ModelRequestBinding;
import com.donts.backend.agent.application.model.dto.ModelView;
import com.donts.backend.agent.application.model.port.ModelAccess;
import com.donts.backend.agent.application.model.port.TaskModelRequestPort;
import com.donts.backend.agent.application.task.dto.ExecutionBudgetRemaining;
import com.donts.backend.agent.application.task.dto.RunInput;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.infrastructure.engine.model.AgentModelGate;
import com.donts.backend.agent.infrastructure.engine.model.SelectedTaskModel;
import com.donts.backend.agent.infrastructure.engine.model.provider.AgentModelFactory;
import io.agentscope.core.model.Model;
import java.util.Optional;

/** 官方传输测试显式绑定账号内的合成个人配置，不读取部署配置。 */
public final class ModelTestFactory {
  private ModelTestFactory() {}

  /** 测试替换模型本身，保留生产的终态、协议和用量校验。 */
  public static AgentModelFactory mockProvider() {
    var factory = mock(AgentModelFactory.class);
    when(factory.providerProtocol()).thenCallRealMethod();
    return factory;
  }

  public static AgentModelFactory factory(String endpoint) {
    return factory(
        ModelConfiguration.builder()
            .apiStyle("responses")
            .id("fixture-version")
            .ownerId("owner")
            .revision(1)
            .baseUrl(endpoint)
            .modelName("synthetic-model")
            .enabled(true)
            .credential("synthetic-cipher")
            .build(),
        "synthetic-secret");
  }

  public static AgentModelFactory factory(ModelConfiguration configuration, String key) {
    var versions = mock(ModelAccess.class);
    when(versions.pinned(configuration.ownerId(), configuration.id()))
        .thenReturn(Optional.of(configuration));
    when(versions.key(configuration)).thenReturn(key);
    return new AgentModelFactory(versions, owner -> java.util.Optional.empty());
  }

  public static Model create(AgentModelFactory factory) {
    return create(factory, null);
  }

  public static Model create(AgentModelFactory factory, RunInput input) {
    String owner = input == null || input.lease() == null ? "owner" : input.lease().ownerId();
    String version =
        input == null || input.modelVersion() == null ? "fixture-version" : input.modelVersion();
    ModelExecutionOptions options =
        input == null || input.policy() == null
            ? ModelExecutionOptions.defaults()
            : input.policy().initialOptions();
    return factory.createBound(
        ModelRequestBinding.builder()
            .ownerId(owner)
            .model(new ModelView("fixture-profile", "Fixture", version, true, "responses"))
            .options(options)
            .build());
  }

  /** 用已创建的 SDK 模型验证流终止和取消，绕过真实账号选择。 */
  public static SelectedTaskModel selected(Model raw) {
    var selections = mock(TaskModelRequestPort.class);
    var factory = ModelTestFactory.mockProvider();
    var binding =
        ModelRequestBinding.builder()
            .requestId("terminal-test")
            .dispatchAllowed(true)
            .options(new ModelExecutionOptions(null, 256, 30))
            .remaining(new ExecutionBudgetRemaining(600000, 100))
            .build();
    when(selections.beginRequest(any(), anyString(), anyBoolean())).thenReturn(binding);
    when(factory.createBound(eq(binding), any())).thenReturn(raw);
    var model = new SelectedTaskModel(selections, factory, RunLease.builder().build());
    model.setModelGate(new AgentModelGate());
    return model;
  }
}
