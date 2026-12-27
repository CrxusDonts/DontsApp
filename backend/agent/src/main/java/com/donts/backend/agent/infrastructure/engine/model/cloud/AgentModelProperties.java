package com.donts.backend.agent.infrastructure.engine.model.cloud;

import com.donts.backend.agent.application.model.cloud.port.ModelDefaults;
import lombok.Getter;
import lombok.Setter;
import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.stereotype.Component;

@Component
@ConfigurationProperties("backend.agent")
@Getter
@Setter
public class AgentModelProperties implements ModelDefaults {
  /**
   * 是否显式允许回环地址使用HTTP，缺省关闭。
   */
  private boolean allowLoopbackHttp;

  @Override
  public boolean allowsLoopbackHttp() {
    return allowLoopbackHttp;
  }
}
