package com.donts.backend.agent.application.model.port;

import com.donts.backend.agent.application.model.dto.ModelConfiguration;
import java.util.Optional;

/** 由宿主解析模型版本和对应凭据，模型传输层不直接访问账号存储。 */
public interface ModelAccess {
  Optional<ModelConfiguration> pinned(String owner, String version);

  String key(ModelConfiguration value);
}
