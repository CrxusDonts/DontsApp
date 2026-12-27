package com.donts.backend.agent.application.task.cloud;

import com.donts.backend.agent.application.sandbox.cloud.dto.WorkspaceInputAssetView;
import com.donts.backend.agent.application.sandbox.cloud.dto.WorkspaceInputNaming;
import com.donts.backend.agent.application.sandbox.dto.SandboxTaskView;
import com.donts.backend.agent.application.task.cloud.dto.TaskAssetRef;
import com.donts.backend.agent.application.task.cloud.dto.TaskView;
import com.donts.backend.agent.application.task.cloud.port.TaskViewHydrator;
import com.donts.backend.asset.api.AssetApi;
import com.donts.backend.asset.api.AssetApi.AssetView;
import com.donts.backend.asset.api.AssetMaintenanceApi;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import lombok.RequiredArgsConstructor;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.stereotype.Service;

/**
 * 在应用层统一批量查询跨模块临时对象与私有输入资产，完成 {@link TaskView} 的跨模块视图水合。
 */
@Service
@RequiredArgsConstructor
public class TaskViewAssembler implements TaskViewHydrator {
  /** 可选注入的临时对象维护边界。 */
  private final ObjectProvider<AssetMaintenanceApi> temporaryAssets;

  /** 可选注入的私有资产只读查询边界。 */
  private final ObjectProvider<AssetApi> ownedAssets;

  @Override
  public List<TaskView> hydrate(String ownerId, List<TaskView> baseViews, List<TaskAssetRef> refs) {
    if (baseViews == null || baseViews.isEmpty()) {
      return List.of();
    }
    Set<String> storedTemporaryIds = resolveStoredTemporaryIds(ownerId, refs);
    Map<String, AssetView> assetsById = resolveOwnedAssets(ownerId, refs);
    List<TaskView> assembled = new ArrayList<>(baseViews.size());
    for (int i = 0; i < baseViews.size(); i++) {
      TaskView base = baseViews.get(i);
      TaskAssetRef ref = refs.get(i);
      assembled.add(enrichSingle(base, ref, storedTemporaryIds, assetsById));
    }
    return List.copyOf(assembled);
  }

  private Set<String> resolveStoredTemporaryIds(String ownerId, List<TaskAssetRef> refs) {
    if (temporaryAssets == null) {
      return Set.of();
    }
    AssetMaintenanceApi api = temporaryAssets.getIfAvailable();
    if (api == null) {
      return Set.of();
    }
    List<String> candidateIds =
        refs.stream()
            .map(TaskAssetRef::sandboxTemporaryObjectId)
            .filter(id -> id != null && !id.isBlank())
            .distinct()
            .toList();
    if (candidateIds.isEmpty()) {
      return Set.of();
    }
    return api.filterStoredTemporaryIds(ownerId, candidateIds);
  }

  private Map<String, AssetView> resolveOwnedAssets(String ownerId, List<TaskAssetRef> refs) {
    if (ownedAssets == null) {
      return Map.of();
    }
    AssetApi api = ownedAssets.getIfAvailable();
    if (api == null) {
      return Map.of();
    }
    List<String> allInputIds =
        refs.stream()
            .flatMap(ref -> ref.inputAssetIds().stream())
            .filter(id -> id != null && !id.isBlank())
            .distinct()
            .toList();
    if (allInputIds.isEmpty()) {
      return Map.of();
    }
    Map<String, AssetView> loaded = new LinkedHashMap<>();
    for (AssetView asset : api.listOwned(ownerId, allInputIds)) {
      loaded.put(asset.id(), asset);
    }
    return loaded;
  }

  private static TaskView enrichSingle(
      TaskView base,
      TaskAssetRef ref,
      Set<String> storedTemporaryIds,
      Map<String, AssetView> ownedById) {
    if (base == null) {
      return null;
    }
    boolean resumable =
        base.sandbox() != null
            && ref.sandboxTemporaryObjectId() != null
            && storedTemporaryIds.contains(ref.sandboxTemporaryObjectId());
    List<WorkspaceInputAssetView> resolvedInputs =
        resolveInputAssets(ref.inputAssetIds(), ownedById);
    if (!resumable && resolvedInputs.isEmpty()) {
      return base;
    }
    TaskView.TaskViewBuilder builder = base.toBuilder();
    if (resumable) {
      SandboxTaskView updatedSandbox = base.sandbox().toBuilder().resumable(true).build();
      builder.sandbox(updatedSandbox);
    }
    if (!resolvedInputs.isEmpty()) {
      builder.inputAssets(resolvedInputs);
    }
    return builder.build();
  }

  private static List<WorkspaceInputAssetView> resolveInputAssets(
      List<String> ids, Map<String, AssetView> ownedById) {
    if (ids == null || ids.isEmpty() || ownedById.isEmpty()) {
      return List.of();
    }
    Set<String> usedNames = new HashSet<>();
    List<WorkspaceInputAssetView> resolved = new ArrayList<>(ids.size());
    for (String assetId : ids) {
      AssetView asset = ownedById.get(assetId);
      if (asset == null) {
        continue;
      }
      String path = WorkspaceInputNaming.assetSandboxPath(asset.id(), asset.fileName(), usedNames);
      WorkspaceInputAssetView item =
          WorkspaceInputAssetView.builder()
              .assetId(asset.id())
              .fileName(asset.fileName())
              .contentType(asset.contentType())
              .size(asset.size())
              .sha256(asset.sha256())
              .sandboxPath(path)
              .build();
      resolved.add(item);
    }
    return List.copyOf(resolved);
  }
}
