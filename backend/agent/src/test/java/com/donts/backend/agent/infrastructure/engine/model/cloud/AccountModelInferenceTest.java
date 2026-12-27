package com.donts.backend.agent.infrastructure.engine.model.cloud;

import static com.donts.testing.agent.provider.ModelTransportFixture.*;
import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.*;

import com.donts.backend.agent.application.model.cloud.ModelProfiles;
import com.donts.backend.agent.application.model.cloud.port.ModelCredentials;
import com.donts.backend.agent.application.model.cloud.port.ModelDefaults;
import com.donts.backend.agent.application.model.cloud.port.ModelProfileStore;
import com.donts.backend.agent.application.model.dto.*;
import com.donts.backend.agent.infrastructure.engine.model.AgentModelGate;
import com.donts.backend.agent.infrastructure.engine.model.ModelExchange;
import com.donts.backend.identity.api.ExecutionIdentity;
import com.donts.testing.agent.provider.ModelTestFactory;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.springframework.beans.factory.support.StaticListableBeanFactory;
import reactor.core.scheduler.Schedulers;

class AccountModelInferenceTest {
  @Test
  void onlyAcceptedCallsCountAndFailedAccountingDoesNotTurnProviderSuccessIntoARetry()
      throws Exception {
    var session = new ExecutionIdentity.SessionReference("owner", "active-session");
    var identity = mock(ExecutionIdentity.class);
    when(identity.isActive(session)).thenReturn(true);
    var beans = new StaticListableBeanFactory();
    beans.addBean("identity", identity);
    var store = mock(ModelProfileStore.class);
    var profiles =
        new ModelProfiles(
            store,
            mock(ModelCredentials.class),
            mock(ModelDefaults.class),
            beans.getBeanProvider(ExecutionIdentity.class));
    String id = UUID.randomUUID().toString();
    String version = UUID.randomUUID().toString();
    var policy = new ModelExecutionOptions(null, 512, 30);
    var profile =
        ModelProfileView.builder()
            .id(id)
            .configurationVersionId(version)
            .enabled(true)
            .name("常用写作")
            .modelName("synthetic-model")
            .options(policy)
            .build();
    when(store.find("owner", id)).thenReturn(Optional.of(profile));
    when(store.apiStyle("owner", id)).thenReturn(Optional.of("responses"));
    doThrow(new IllegalStateException("fixture storage outage"))
        .when(store)
        .settleInvocation(anyString(), anyString(), anyLong());

    var server = server();
    var dispatched = new AtomicInteger();
    server.createContext(
        "/v1/responses",
        exchange -> {
          dispatched.incrementAndGet();
          exchange.getRequestBody().readAllBytes();
          var usage =
              Map.of(
                  "input_tokens",
                  31,
                  "output_tokens",
                  17,
                  "total_tokens",
                  48,
                  "input_tokens_details",
                  Map.of("cached_tokens", 6),
                  "output_tokens_details",
                  Map.of());
          var response =
              Map.of(
                  "id",
                  "response",
                  "created_at",
                  1,
                  "model",
                  "synthetic-model",
                  "output",
                  List.of(),
                  "status",
                  "completed",
                  "usage",
                  usage);
          byte[] data =
              event("response.completed", Map.of("response", response))
                  .getBytes(StandardCharsets.UTF_8);
          exchange.getResponseHeaders().add("Content-Type", "text/event-stream");
          exchange.sendResponseHeaders(200, data.length);
          try (var output = exchange.getResponseBody()) {
            output.write(data);
          }
        });
    server.start();
    try {
      var configuration =
          ModelConfiguration.builder()
              .id(version)
              .ownerId("owner")
              .apiStyle("responses")
              .revision(1)
              .baseUrl(base(server))
              .modelName("synthetic-model")
              .enabled(true)
              .credential("fixture")
              .build();
      var inference =
          new AccountModelInference(
              profiles,
              ModelTestFactory.factory(configuration, "synthetic-key"),
              new AgentModelGate(),
              Schedulers.boundedElastic());
      var stale =
          ModelExchange.request(
              id, UUID.randomUUID().toString(), policy, messages(), List.of(), null);
      assertThat(
              inference.generate(session, stale).blockLast(Duration.ofSeconds(8)).failure().code())
          .isEqualTo("model_changed");
      verify(store, never()).recordInvocation(anyString(), anyString(), anyString());

      var request = ModelExchange.request(id, version, policy, messages(), List.of(), null);
      var result = inference.generate(session, request).blockLast(Duration.ofSeconds(8));
      assertThat(result).isEqualTo(ModelStreamEvent.complete(new ModelTokenUsage(31, 17, 6)));
      assertThat(dispatched).hasValue(1);
      var requestId = ArgumentCaptor.forClass(String.class);
      verify(store).recordInvocation(eq("owner"), requestId.capture(), eq("常用写作"));
      verify(store).settleInvocation("owner", requestId.getValue(), 48L);
    } finally {
      server.stop(0);
    }
  }
}
