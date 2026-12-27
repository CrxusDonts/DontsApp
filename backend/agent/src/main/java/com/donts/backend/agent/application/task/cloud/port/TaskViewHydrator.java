package com.donts.backend.agent.application.task.cloud.port;

import com.donts.backend.agent.application.task.cloud.dto.TaskAssetRef;
import com.donts.backend.agent.application.task.cloud.dto.TaskView;
import java.util.List;

/**
 * 按账号批量核验并水合任务视图中跨模块临时对象与私有输入资产元数据的应用端口。
 */
public interface TaskViewHydrator {
  /**
   * 对同一账号下的任务基础视图列表水合可用的沙箱恢复状态与私有输入资产明细。
   *
   * @param ownerId 可信账号标识
   * @param baseViews 基础持久化投影视图列表
   * @param refs 与 {@code baseViews} 一一对应的外部资产引用摘要
   * @return 水合后的任务视图列表
   */
  List<TaskView> hydrate(String ownerId, List<TaskView> baseViews, List<TaskAssetRef> refs);

  /**
   * 水合单个任务视图（空输入直接返回 {@code null}）。
   *
   * @param ownerId 可信账号标识
   * @param baseView 基础持久化投影视图
   * @param ref 对应的外部资产引用摘要
   * @return 水合后的任务视图；当 {@code baseView} 为 {@code null} 时返回 {@code null}
   */
  default TaskView hydrateOne(String ownerId, TaskView baseView, TaskAssetRef ref) {
    if (baseView == null) {
      return null;
    }
    return hydrate(ownerId, List.of(baseView), List.of(ref)).getFirst();
  }

  /**
   * 当装配器可用时批量水合任务视图列表，否则原样返回基础视图列表。
   *
   * @param hydrator 可选任务视图水合端口
   * @param ownerId 可信账号标识
   * @param baseViews 基础持久化投影视图列表
   * @param refs 对应的外部资产引用摘要
   * @return 水合或基础任务视图列表
   */
  static List<TaskView> hydrateAllOrBase(
      TaskViewHydrator hydrator,
      String ownerId,
      List<TaskView> baseViews,
      List<TaskAssetRef> refs) {
    if (baseViews == null || baseViews.isEmpty()) {
      return List.of();
    }
    return hydrator == null ? baseViews : hydrator.hydrate(ownerId, baseViews, refs);
  }

  /**
   * 当装配器可用时水合单个任务视图，否则原样返回基础视图。
   *
   * @param hydrator 可选任务视图水合端口
   * @param ownerId 可信账号标识
   * @param baseView 基础持久化投影视图
   * @param ref 对应的外部资产引用摘要
   * @return 水合或基础任务视图；当 {@code baseView} 为 {@code null} 时返回 {@code null}
   */
  static TaskView hydrateOneOrBase(
      TaskViewHydrator hydrator, String ownerId, TaskView baseView, TaskAssetRef ref) {
    if (baseView == null) {
      return null;
    }
    return hydrator == null ? baseView : hydrator.hydrateOne(ownerId, baseView, ref);
  }
}
