package com.donts.backend.agent.application.sandbox.cloud;

import com.donts.backend.agent.application.sandbox.cloud.dto.SandboxCapabilityView;
import com.donts.backend.agent.application.sandbox.cloud.port.SandboxAvailability;
import com.donts.backend.agent.application.task.cloud.ExecutionPolicies;
import com.donts.backend.agent.application.task.cloud.dto.ExecutionSettingsValues;
import com.donts.backend.asset.api.AssetApi;
import com.donts.backend.asset.api.AssetMaintenanceApi;
import com.donts.backend.asset.api.AssetUploadApi;
import java.util.ArrayList;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.stereotype.Service;

/**
 * 汇总沙箱可用性、附件依赖与账号执行限额策略的应用查询服务。
 */
@Service
@RequiredArgsConstructor
public class SandboxCapabilitiesService {
  /** 单任务最多挂载输入资产数。 */
  private static final int MAX_INPUT_ASSETS = 5;

  /** 单文件最大字节数（6 MiB）。 */
  private static final int MAX_FILE_BYTES = 6291456;

  /** 单任务最大产物文件数。 */
  private static final int MAX_ARTIFACT_FILES = 32;

  /** 单任务最大产物总字节数（32 MiB）。 */
  private static final int MAX_ARTIFACT_BYTES = 33554432;

  /** 沙箱基础配置可用性端口。 */
  private final SandboxAvailability availability;

  /** 可选私有资产读取端口。 */
  private final ObjectProvider<AssetApi> assets;

  /** 可选不可变附件上传端口。 */
  private final ObjectProvider<AssetUploadApi> uploads;

  /** 可选临时附件维护端口。 */
  private final ObjectProvider<AssetMaintenanceApi> temporary;

  /** 账号生效执行限额读取服务。 */
  private final ExecutionPolicies executionPolicies;

  /**
   * 读取指定账号当前的沙箱能力与生效预算上限视图。
   *
   * @param ownerId 可信账号标识
   * @return 沙箱能力视图
   */
  public SandboxCapabilityView capabilities(String ownerId) {
    ExecutionSettingsValues limits = executionPolicies.get(ownerId).effective();
    List<String> missing = new ArrayList<>(availability.missing(ownerId));
    if (assets.getIfAvailable() == null
        || uploads.getIfAvailable() == null
        || temporary.getIfAvailable() == null) {
      missing.add("assets");
    }
    return SandboxCapabilityView.builder()
        .available(availability.available(ownerId) && missing.isEmpty())
        .missing(missing)
        .maxInputAssets(MAX_INPUT_ASSETS)
        .maxFileBytes(MAX_FILE_BYTES)
        .maxArtifactFiles(MAX_ARTIFACT_FILES)
        .maxArtifactBytes(MAX_ARTIFACT_BYTES)
        .maxOwnerSandboxes(1)
        .modelRequests(limits.modelRequests())
        .toolCalls(limits.toolCalls())
        .activeMillis(limits.activeMillis())
        .internetEnabled(availability.internetEnabled(ownerId))
        .build();
  }
}
