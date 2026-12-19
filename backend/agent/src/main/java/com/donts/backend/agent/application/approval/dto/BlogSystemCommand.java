package com.donts.backend.agent.application.approval.dto;

import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.time.Instant;
import java.util.List;
import lombok.Builder;

/**
 * 博客发布与私密分享领域冻结的强类型写操作命令集合。
 */
public sealed interface BlogSystemCommand extends SystemActionCommand
    permits BlogSystemCommand.Publish,
        BlogSystemCommand.Unpublish,
        BlogSystemCommand.UpdateMeta,
        BlogSystemCommand.ShareCreate,
        BlogSystemCommand.ShareRevoke {
  @Override
  default String domain() {
    return SystemActionDetail.DOMAIN_BLOG;
  }

  /**
   * 公开发布博客文章命令。
   *
   * @param documentId       源文档标识
   * @param title            可选文章标题
   * @param slug             可选文章 slug
   * @param summary          可选文章摘要
   * @param tags             可选公开标签名列表
   * @param pinned           可选置顶标记
   * @param coverAssetId     可选封面附件标识
   * @param clearCover       是否清空封面
   * @param downloadAssetIds 可选允许下载附件标识列表
   * @param baseRevision     可选乐观锁基准修订号
   */
  @Builder
  record Publish(
      String documentId,
      String title,
      String slug,
      String summary,
      List<String> tags,
      Boolean pinned,
      String coverAssetId,
      Boolean clearCover,
      List<String> downloadAssetIds,
      Long baseRevision)
      implements BlogSystemCommand {
    public Publish {
      documentId = SystemActionCommand.requireNonBlank(documentId);
      title = SystemActionCommand.stripToNull(title);
      slug = SystemActionCommand.stripToNull(slug);
      summary = SystemActionCommand.stripToNull(summary);
      tags = SystemActionCommand.copyOptionalList(tags);
      coverAssetId = SystemActionCommand.stripToNull(coverAssetId);
      downloadAssetIds = SystemActionCommand.copyOptionalList(downloadAssetIds);
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_BLOG_PUBLISH;
    }
  }

  /**
   * 撤回已发布博客文章命令。
   *
   * @param documentId   源文档标识（与 postId 二选一）
   * @param postId       博客文章标识（与 documentId 二选一）
   * @param baseRevision 可选乐观锁基准修订号
   */
  record Unpublish(String documentId, String postId, Long baseRevision)
      implements BlogSystemCommand {
    public Unpublish {
      documentId = SystemActionCommand.stripToNull(documentId);
      postId = SystemActionCommand.stripToNull(postId);
      if (documentId == null && postId == null) {
        throw new BusinessException(ErrorCode.INVALID_INPUT);
      }
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_BLOG_UNPUBLISH;
    }
  }

  /**
   * 更新博客草稿元信息命令。
   *
   * @param documentId       源文档标识
   * @param title            可选文章标题
   * @param slug             可选文章 slug
   * @param summary          可选文章摘要
   * @param tags             可选公开标签名列表
   * @param pinned           可选置顶标记
   * @param coverAssetId     可选封面附件标识
   * @param clearCover       是否清空封面
   * @param downloadAssetIds 可选允许下载附件标识列表
   * @param baseRevision     可选乐观锁基准修订号
   */
  @Builder
  record UpdateMeta(
      String documentId,
      String title,
      String slug,
      String summary,
      List<String> tags,
      Boolean pinned,
      String coverAssetId,
      Boolean clearCover,
      List<String> downloadAssetIds,
      Long baseRevision)
      implements BlogSystemCommand {
    public UpdateMeta {
      documentId = SystemActionCommand.requireNonBlank(documentId);
      title = SystemActionCommand.stripToNull(title);
      slug = SystemActionCommand.stripToNull(slug);
      summary = SystemActionCommand.stripToNull(summary);
      tags = SystemActionCommand.copyOptionalList(tags);
      coverAssetId = SystemActionCommand.stripToNull(coverAssetId);
      downloadAssetIds = SystemActionCommand.copyOptionalList(downloadAssetIds);
      if (title == null
          && slug == null
          && summary == null
          && tags == null
          && pinned == null
          && coverAssetId == null
          && !Boolean.TRUE.equals(clearCover)
          && downloadAssetIds == null) {
        throw new BusinessException(ErrorCode.INVALID_INPUT);
      }
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_BLOG_UPDATE_META;
    }
  }

  /**
   * 创建文章公开只读分享链接命令。
   *
   * @param documentId   源文档标识
   * @param expiresAt    可选过期时刻（UTC），null 表示永久有效
   * @param baseRevision 可选乐观锁基准修订号
   */
  record ShareCreate(String documentId, Instant expiresAt, Long baseRevision)
      implements BlogSystemCommand {
    public ShareCreate {
      documentId = SystemActionCommand.requireNonBlank(documentId);
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_BLOG_SHARE_CREATE;
    }
  }

  /**
   * 撤销文章公开只读分享链接命令。
   *
   * @param documentId 源文档标识
   */
  record ShareRevoke(String documentId) implements BlogSystemCommand {
    public ShareRevoke {
      documentId = SystemActionCommand.requireNonBlank(documentId);
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_BLOG_SHARE_REVOKE;
    }
  }
}
