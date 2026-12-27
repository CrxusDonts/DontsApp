package com.donts.backend.agent.application.task.cloud.dto;

import java.util.List;

/**
 * 任务关联的外部资产引用摘要，供应用层视图装配器批量核验可用性后水合到 {@link TaskView}。
 *
 * @param sandboxTemporaryObjectId 沙箱工作区恢复所需的临时对象标识（可为空）
 * @param inputAssetIds 任务显式挂载的私有输入附件标识列表
 */
public record TaskAssetRef(String sandboxTemporaryObjectId, List<String> inputAssetIds) {}
