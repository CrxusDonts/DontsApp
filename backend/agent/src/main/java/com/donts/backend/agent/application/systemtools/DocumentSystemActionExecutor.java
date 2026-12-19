package com.donts.backend.agent.application.systemtools;

import com.donts.backend.agent.application.approval.dto.DocumentSystemCommand;
import com.donts.backend.agent.application.approval.dto.OperationReceipt;
import com.donts.backend.agent.application.approval.dto.SystemActionDetail;
import com.donts.backend.agent.application.approval.dto.SystemActionPayload;
import com.donts.backend.agent.application.approval.port.SystemActionExecutor;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.knowledge.api.KnowledgeManageApi;
import com.donts.backend.knowledge.api.dto.AttachmentView;
import com.donts.backend.knowledge.api.dto.DocumentMutationResult;
import com.donts.backend.knowledge.api.dto.FavoriteStateView;
import com.donts.backend.knowledge.api.dto.TagView;
import com.donts.backend.knowledge.api.dto.TreeNodeView;
import com.donts.backend.knowledge.api.dto.VersionEntryView;
import java.util.List;
import java.util.Map;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 知识文档领域的 {@code system_action} 提案执行器（仅执行冻结的可逆管理写操作）。 */
@Component
@RequiredArgsConstructor
public class DocumentSystemActionExecutor implements SystemActionExecutor {
  /** 知识库跨模块管理公开接口。 */
  private final KnowledgeManageApi knowledgeManage;

  @Override
  public String domain() {
    return SystemActionDetail.DOMAIN_DOCUMENT;
  }

  @Override
  public OperationReceipt execute(String ownerId, String proposalId, SystemActionPayload payload) {
    if (!(payload.command() instanceof DocumentSystemCommand command)) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    return switch (command) {
      case DocumentSystemCommand.Move move -> {
        int position = move.position() == null ? 0 : move.position();
        List<TreeNodeView> tree =
            knowledgeManage.move(ownerId, move.documentId(), move.parentId(), position);
        yield SystemActionToolSupport.receipt(move.documentId(), proposalId, 1L, tree);
      }
      case DocumentSystemCommand.CreateTag createTag -> {
        TagView created = knowledgeManage.createTag(ownerId, createTag.name());
        yield SystemActionToolSupport.receipt(created.id(), proposalId, 1L, created);
      }
      case DocumentSystemCommand.RenameTag renameTag -> {
        TagView renamed = knowledgeManage.renameTag(ownerId, renameTag.tagId(), renameTag.name());
        yield SystemActionToolSupport.receipt(renamed.id(), proposalId, 1L, renamed);
      }
      case DocumentSystemCommand.SetTags setTags -> {
        List<TagView> updated =
            knowledgeManage.setDocumentTags(ownerId, setTags.documentId(), setTags.tagIds());
        yield SystemActionToolSupport.receipt(setTags.documentId(), proposalId, 1L, updated);
      }
      case DocumentSystemCommand.Checkpoint checkpoint -> {
        VersionEntryView entry =
            knowledgeManage.createCheckpoint(
                ownerId, checkpoint.documentId(), checkpoint.baseRevision(), checkpoint.summary());
        yield SystemActionToolSupport.receipt(
            checkpoint.documentId(), proposalId, entry.revision(), entry);
      }
      case DocumentSystemCommand.RestoreVersion restoreVersion -> {
        DocumentMutationResult result =
            knowledgeManage.restoreVersion(
                ownerId,
                restoreVersion.documentId(),
                restoreVersion.revision(),
                restoreVersion.baseRevision());
        yield SystemActionToolSupport.receipt(result.id(), proposalId, result.revision(), result);
      }
      case DocumentSystemCommand.Favorite favorite -> {
        FavoriteStateView result =
            knowledgeManage.setFavorite(ownerId, favorite.documentId(), favorite.favorite());
        yield SystemActionToolSupport.receipt(favorite.documentId(), proposalId, 1L, result);
      }
      case DocumentSystemCommand.Trash trash -> {
        DocumentMutationResult result =
            knowledgeManage.trashDocument(ownerId, trash.documentId(), trash.baseRevision());
        yield SystemActionToolSupport.receipt(result.id(), proposalId, result.revision(), result);
      }
      case DocumentSystemCommand.Restore restore -> {
        DocumentMutationResult result =
            knowledgeManage.restoreDocument(ownerId, restore.documentId(), restore.baseRevision());
        yield SystemActionToolSupport.receipt(result.id(), proposalId, result.revision(), result);
      }
      case DocumentSystemCommand.AttachAsset attach -> {
        AttachmentView attached =
            knowledgeManage.attachAsset(ownerId, attach.documentId(), attach.assetId());
        yield SystemActionToolSupport.receipt(attach.documentId(), proposalId, 1L, attached);
      }
      case DocumentSystemCommand.DetachAsset detach -> {
        knowledgeManage.detachAsset(ownerId, detach.documentId(), detach.assetId());
        yield SystemActionToolSupport.receipt(
            detach.documentId(),
            proposalId,
            1L,
            Map.of(
                SystemActionFields.DOCUMENT_ID,
                detach.documentId(),
                "detachedAssetId",
                detach.assetId()));
      }
    };
  }
}
