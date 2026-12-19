package com.donts.backend.blog.application;

import com.donts.backend.blog.api.BlogManageApi.BlogTagView;
import com.donts.backend.blog.api.BlogManageApi.UpdateMetaCommand;
import com.donts.backend.blog.application.tag.BlogTagSlugResolver;
import com.donts.backend.blog.domain.model.PostMetadata;
import com.donts.backend.blog.domain.model.PostMetadata.BlogTag;
import com.donts.backend.blog.domain.model.PostRecord;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/**
 * 博客文章元信息局部合并协作者。
 *
 * <p>在发布或局部修改元信息时，保留未提供的已有字段与固定 slug，并协调标签 slug 的解析/派生。
 */
@Component
@RequiredArgsConstructor
public class PostMetadataMerger {
  /** 标签引用解析与 slug 派生协作者。 */
  private final BlogTagSlugResolver tagSlugs;

  public PostMetadata merge(
      String owner,
      PostRecord existing,
      String sourceTitle,
      String requestedTitle,
      String requestedSlug,
      String requestedSummary,
      List<BlogTagView> requestedTags,
      Boolean requestedPinned,
      String requestedCoverAssetId,
      boolean clearCover,
      List<String> requestedDownloadAssetIds) {
    PostMetadata current = existing == null ? null : existing.metadata();
    String title = resolveTitle(requestedTitle, current, sourceTitle);
    String slug = resolveSlug(requestedSlug, existing);
    String summary =
        requestedSummary != null ? requestedSummary : (current != null ? current.summary() : "");
    List<BlogTag> tags =
        requestedTags != null
            ? tagSlugs.resolveTags(owner, requestedTags)
            : (current != null ? current.tags() : List.of());
    boolean pinned =
        requestedPinned != null ? requestedPinned : (current != null && current.pinned());
    String coverAssetId = resolveCover(requestedCoverAssetId, clearCover, current);
    List<String> downloadAssetIds =
        requestedDownloadAssetIds != null
            ? requestedDownloadAssetIds
            : (current != null ? current.downloadAssetIds() : List.of());
    return new PostMetadata(title, slug, summary, tags, pinned, coverAssetId, downloadAssetIds);
  }

  public boolean hasMetadataChange(UpdateMetaCommand command) {
    return command.title() != null
        || command.slug() != null
        || command.summary() != null
        || command.tags() != null
        || command.pinned() != null
        || command.coverAssetId() != null
        || command.clearCover()
        || command.downloadAssetIds() != null;
  }

  private static String resolveTitle(
      String requestedTitle, PostMetadata current, String sourceTitle) {
    if (requestedTitle != null) {
      return requestedTitle.strip();
    }
    if (current != null) {
      return current.title();
    }
    return sourceTitle == null ? "" : sourceTitle.strip();
  }

  private static String resolveSlug(String requestedSlug, PostRecord existing) {
    if (requestedSlug != null) {
      return requestedSlug.strip();
    }
    if (existing != null && existing.fixedSlug() != null) {
      return existing.fixedSlug();
    }
    if (existing != null) {
      return existing.metadata().slug();
    }
    throw new BusinessException(ErrorCode.INVALID_INPUT);
  }

  private static String resolveCover(
      String requestedCoverAssetId, boolean clearCover, PostMetadata current) {
    if (clearCover) {
      return null;
    }
    if (requestedCoverAssetId != null) {
      return requestedCoverAssetId.isBlank() ? null : requestedCoverAssetId.trim();
    }
    return current == null ? null : current.coverAssetId();
  }
}
