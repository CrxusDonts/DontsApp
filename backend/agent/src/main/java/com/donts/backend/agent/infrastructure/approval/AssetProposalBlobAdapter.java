package com.donts.backend.agent.infrastructure.approval;

import com.donts.backend.agent.application.approval.port.ProposalBlobPort;
import com.donts.backend.asset.api.AssetApi;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.nio.charset.StandardCharsets;
import lombok.RequiredArgsConstructor;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.stereotype.Component;

/** 基于跨模块 {@link AssetApi} 的提案正文附件读取适配器，位于非持久化基础设施层。 */
@Component
@RequiredArgsConstructor
public class AssetProposalBlobAdapter implements ProposalBlobPort {
  /** 可选私有附件公开读取入口。 */
  private final ObjectProvider<AssetApi> assets;

  @Override
  public String readText(String ownerId, String assetId) {
    AssetApi api = assets == null ? null : assets.getIfAvailable();
    if (api == null) {
      throw new BusinessException(ErrorCode.DEPENDENCY_UNAVAILABLE);
    }
    return new String(api.read(ownerId, assetId).bytes(), StandardCharsets.UTF_8);
  }
}
