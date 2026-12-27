package com.donts.backend.agent.application.execution.cloud;

import com.donts.backend.agent.application.execution.dto.ExecutionItemDetail;
import com.donts.backend.agent.application.execution.dto.ExecutionItemPage;
import com.donts.backend.agent.application.execution.port.ExecutionHistoryStore;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;

/**
 * 任务执行轨迹只读查询应用服务，隔离接口层与持久化存储端口。
 */
@Service
@RequiredArgsConstructor
public class ExecutionHistoryService {
  /** 任务执行历史持久化端口。 */
  private final ExecutionHistoryStore history;

  /**
   * 分页查询指定任务的只读执行轨迹条目。
   *
   * @param ownerId 可信账号标识
   * @param taskId 任务标识
   * @param cursor 分页游标
   * @return 执行轨迹分页结果
   */
  public ExecutionItemPage list(String ownerId, String taskId, String cursor) {
    return history.executionItems(ownerId, taskId, cursor);
  }

  /**
   * 读取单条执行轨迹详情。
   *
   * @param ownerId 可信账号标识
   * @param taskId 任务标识
   * @param itemId 条目标识
   * @return 执行轨迹详情
   */
  public ExecutionItemDetail detail(String ownerId, String taskId, String itemId) {
    return history.executionItem(ownerId, taskId, itemId);
  }
}
