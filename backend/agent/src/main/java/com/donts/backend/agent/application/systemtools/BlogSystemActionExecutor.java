package com.donts.backend.agent.application.systemtools;

import com.donts.backend.agent.application.approval.dto.BlogSystemCommand;
import com.donts.backend.agent.application.approval.dto.OperationReceipt;
import com.donts.backend.agent.application.approval.dto.SystemActionDetail;
import com.donts.backend.agent.application.approval.dto.SystemActionPayload;
import com.donts.backend.agent.application.approval.port.SystemActionExecutor;
import com.donts.backend.blog.api.BlogManageApi;
import com.donts.backend.blog.api.BlogManageApi.BlogTagView;
import com.donts.backend.blog.api.BlogManageApi.CreateShareCommand;
import com.donts.backend.blog.api.BlogManageApi.PostSummary;
import com.donts.backend.blog.api.BlogManageApi.PublishCommand;
import com.donts.backend.blog.api.BlogManageApi.PublishResult;
import com.donts.backend.blog.api.BlogManageApi.ShareSummary;
import com.donts.backend.blog.api.BlogManageApi.UnpublishCommand;
import com.donts.backend.blog.api.BlogManageApi.UpdateMetaCommand;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.util.List;
import java.util.Map;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 博客领域的 {@code system_action} 提案执行器。 */
@Component
@RequiredArgsConstructor
public class BlogSystemActionExecutor implements SystemActionExecutor {
  /** 博客跨模块管理公开接口。 */
  private final BlogManageApi blog;

  @Override
  public String domain() {
    return SystemActionDetail.DOMAIN_BLOG;
  }

  @Override
  public OperationReceipt execute(String ownerId, String proposalId, SystemActionPayload payload) {
    if (!(payload.command() instanceof BlogSystemCommand command)) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    return switch (command) {
      case BlogSystemCommand.Publish publish -> {
        PublishCommand apiCommand =
            PublishCommand.builder()
                .documentId(publish.documentId())
                .title(publish.title())
                .slug(publish.slug())
                .summary(publish.summary())
                .tags(toTagViews(publish.tags()))
                .pinned(publish.pinned())
                .coverAssetId(publish.coverAssetId())
                .clearCover(Boolean.TRUE.equals(publish.clearCover()))
                .downloadAssetIds(publish.downloadAssetIds())
                .baseRevision(publish.baseRevision())
                .operationId(proposalId)
                .build();
        PublishResult result = blog.publish(ownerId, apiCommand);
        yield SystemActionToolSupport.receipt(
            result.documentId(), proposalId, result.revision(), result);
      }
      case BlogSystemCommand.Unpublish unpublish -> {
        UnpublishCommand apiCommand =
            new UnpublishCommand(
                unpublish.documentId(), unpublish.postId(), unpublish.baseRevision(), proposalId);
        PublishResult result = blog.unpublish(ownerId, apiCommand);
        yield SystemActionToolSupport.receipt(
            result.documentId(), proposalId, result.revision(), result);
      }
      case BlogSystemCommand.UpdateMeta updateMeta -> {
        UpdateMetaCommand apiCommand =
            UpdateMetaCommand.builder()
                .documentId(updateMeta.documentId())
                .title(updateMeta.title())
                .slug(updateMeta.slug())
                .summary(updateMeta.summary())
                .tags(toTagViews(updateMeta.tags()))
                .pinned(updateMeta.pinned())
                .coverAssetId(updateMeta.coverAssetId())
                .clearCover(Boolean.TRUE.equals(updateMeta.clearCover()))
                .downloadAssetIds(updateMeta.downloadAssetIds())
                .baseRevision(updateMeta.baseRevision())
                .build();
        PostSummary updated = blog.updateMeta(ownerId, apiCommand);
        yield SystemActionToolSupport.receipt(
            updated.documentId(), proposalId, updated.revision(), updated);
      }
      case BlogSystemCommand.ShareCreate shareCreate -> {
        CreateShareCommand apiCommand =
            new CreateShareCommand(
                shareCreate.documentId(), shareCreate.expiresAt(), shareCreate.baseRevision());
        ShareSummary share = blog.createShare(ownerId, apiCommand);
        yield SystemActionToolSupport.receipt(
            share.documentId(), proposalId, share.revision(), share);
      }
      case BlogSystemCommand.ShareRevoke shareRevoke -> {
        blog.revokeShare(ownerId, shareRevoke.documentId());
        yield SystemActionToolSupport.receipt(
            shareRevoke.documentId(),
            proposalId,
            1L,
            Map.of(SystemActionFields.DOCUMENT_ID, shareRevoke.documentId(), "revoked", true));
      }
    };
  }

  private static List<BlogTagView> toTagViews(List<String> tagNames) {
    if (tagNames == null) {
      return null;
    }
    return tagNames.stream().map(name -> new BlogTagView(name, null)).toList();
  }
}
