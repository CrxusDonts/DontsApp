package com.donts.backend.agent;

import static org.mockito.Mockito.*;

import com.donts.backend.agent.application.capability.cloud.port.CapabilityStore;

final class CapabilityFixtures {
  private CapabilityFixtures() {}

  static CapabilityStore missingSnapshot() {
    CapabilityStore store = mock(CapabilityStore.class);
    return store;
  }
}
