package com.donts.backend.agent.application.model.cloud;

import com.donts.backend.agent.application.model.cloud.port.ModelCredentials;
import com.donts.backend.agent.application.model.cloud.port.ModelProfileStore;
import com.donts.backend.agent.application.model.dto.ModelConfiguration;
import com.donts.backend.agent.application.model.port.ModelAccess;
import java.util.Optional;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 以可信 owner 读取不可变模型版本及其加密凭据。 */
@Component
@RequiredArgsConstructor
public class ModelVersions implements ModelAccess {
  /** 账号内不可变版本。 */
  private final ModelProfileStore store;

  /** 受保护的凭据解密。 */
  private final ModelCredentials credentials;

  public Optional<ModelConfiguration> pinned(String owner, String version) {
    return store.configuration(owner, version);
  }

  public String key(ModelConfiguration value) {
    return credentials.decrypt(value.ownerId(), value.credentialBinding(), value.credential());
  }
}
