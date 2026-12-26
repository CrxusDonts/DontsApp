package com.donts.backend.agent;

import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import org.springframework.beans.factory.ObjectProvider;

/** 在记忆单测中按场景提供或省略 Spring 可选组件。 */
public final class MemoryFixtures {
  private MemoryFixtures() {}

  public static <T> ObjectProvider<T> optionalBean(T bean) {
    @SuppressWarnings("unchecked")
    ObjectProvider<T> provider = mock(ObjectProvider.class);
    when(provider.getIfAvailable()).thenReturn(bean);
    return provider;
  }
}
