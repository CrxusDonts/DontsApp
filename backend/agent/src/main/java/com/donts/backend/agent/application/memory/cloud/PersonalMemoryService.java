package com.donts.backend.agent.application.memory.cloud;

import com.donts.backend.agent.application.memory.dto.MemorySettings;
import com.donts.backend.agent.application.memory.dto.PersonalMemory;
import com.donts.backend.agent.application.memory.port.PersonalMemoryStore;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;

/**
 * 个人记忆条目管理与启用设置应用服务，隔离接口层与持久化存储端口。
 */
@Service
@RequiredArgsConstructor
public class PersonalMemoryService {
  /** 个人记忆持久化端口。 */
  private final PersonalMemoryStore memories;

  /**
   * 列出账号当前有效的个人记忆条目。
   *
   * @param ownerId 可信账号标识
   * @return 个人记忆列表
   */
  public List<PersonalMemory> list(String ownerId) {
    return memories.list(ownerId);
  }

  /**
   * 修订指定个人记忆内容。
   *
   * @param ownerId 可信账号标识
   * @param operationId 幂等操作标识
   * @param memoryId 记忆条目标识
   * @param baseRevision 预期基准修订号
   * @param content 新记忆文本
   * @return 更新后的个人记忆
   */
  public PersonalMemory correct(
      String ownerId, String operationId, String memoryId, long baseRevision, String content) {
    return memories.correct(ownerId, operationId, memoryId, baseRevision, content);
  }

  /**
   * 撤销指定个人记忆条目。
   *
   * @param ownerId 可信账号标识
   * @param operationId 幂等操作标识
   * @param memoryId 记忆条目标识
   * @param baseRevision 预期基准修订号
   * @return 已撤销的个人记忆
   */
  public PersonalMemory revoke(
      String ownerId, String operationId, String memoryId, long baseRevision) {
    return memories.revoke(ownerId, operationId, memoryId, baseRevision);
  }

  /**
   * 清空账号名下个人记忆。
   *
   * @param ownerId 可信账号标识
   * @param operationId 幂等操作标识
   * @return 被清理的条目数
   */
  public int clear(String ownerId, String operationId) {
    return memories.clear(ownerId, operationId);
  }

  /**
   * 读取个人记忆启用设置。
   *
   * @param ownerId 可信账号标识
   * @return 个人记忆设置
   */
  public MemorySettings settings(String ownerId) {
    return memories.settings(ownerId);
  }

  /**
   * 更新个人记忆启用设置。
   *
   * @param ownerId 可信账号标识
   * @param operationId 幂等操作标识
   * @param baseRevision 预期基准修订号
   * @param enabled 是否启用
   * @return 更新后的个人记忆设置
   */
  public MemorySettings updateSettings(
      String ownerId, String operationId, Long baseRevision, boolean enabled) {
    return memories.settings(ownerId, operationId, baseRevision, enabled);
  }
}
