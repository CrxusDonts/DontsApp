package com.donts.backend.agent.application.approval.port;

/**
 * 读取已卸载到对象存储的提案正文原文端口（位于应用端口边界，避免持久化层直接依赖跨模块 {@code AssetApi}）。
 */
public interface ProposalBlobPort {
  /**
   * 按可信账号归属读取并解码指定附件中的 UTF-8 原文。
   *
   * @param ownerId 可信账号标识
   * @param assetId 私有附件标识
   * @return UTF-8 编码的提案正文原文
   */
  String readText(String ownerId, String assetId);
}
