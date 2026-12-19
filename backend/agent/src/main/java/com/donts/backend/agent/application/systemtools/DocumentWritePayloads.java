package com.donts.backend.agent.application.systemtools;

import static com.donts.backend.agent.application.systemtools.SystemActionToolSupport.optBool;
import static com.donts.backend.agent.application.systemtools.SystemActionToolSupport.optInt;
import static com.donts.backend.agent.application.systemtools.SystemActionToolSupport.optLong;
import static com.donts.backend.agent.application.systemtools.SystemActionToolSupport.optString;
import static com.donts.backend.agent.application.systemtools.SystemActionToolSupport.optStringList;
import static com.donts.backend.agent.application.systemtools.SystemActionToolSupport.reqString;

import com.donts.backend.agent.application.approval.dto.DocumentSystemCommand;
import com.donts.backend.agent.application.approval.dto.SystemActionChange;
import com.donts.backend.agent.application.approval.dto.SystemActionDetail;
import com.donts.backend.agent.application.approval.dto.SystemActionPayload;
import com.donts.backend.agent.domain.task.model.DocumentRef;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.knowledge.api.KnowledgeApi;
import com.donts.backend.knowledge.api.KnowledgeApi.DocumentSnapshot;
import java.util.List;
import java.util.Map;

/** 文档管理可逆写操作的 {@code SystemActionPayload} 构造协作者。 */
final class DocumentWritePayloads {
  private DocumentWritePayloads() {}

  static SystemActionPayload build(
      KnowledgeApi knowledge, String ownerId, String action, Map<String, Object> args) {
    return switch (action) {
      case ManageDocToolHandler.ACTION_MOVE -> buildMove(knowledge, ownerId, args);
      case ManageDocToolHandler.ACTION_CREATE_TAG -> buildCreateTag(args);
      case ManageDocToolHandler.ACTION_RENAME_TAG -> buildRenameTag(args);
      case ManageDocToolHandler.ACTION_SET_TAGS -> buildSetTags(knowledge, ownerId, args);
      case ManageDocToolHandler.ACTION_CHECKPOINT -> buildCheckpoint(knowledge, ownerId, args);
      case ManageDocToolHandler.ACTION_RESTORE_VERSION ->
          buildRestoreVersion(knowledge, ownerId, args);
      case ManageDocToolHandler.ACTION_FAVORITE -> buildFavorite(knowledge, ownerId, args);
      case ManageDocToolHandler.ACTION_TRASH -> buildTrash(knowledge, ownerId, args);
      case ManageDocToolHandler.ACTION_RESTORE -> buildRestore(args);
      case ManageDocToolHandler.ACTION_ATTACH_ASSET -> buildAsset(knowledge, ownerId, args, true);
      case ManageDocToolHandler.ACTION_DETACH_ASSET -> buildAsset(knowledge, ownerId, args, false);
      default -> throw new BusinessException(ErrorCode.INVALID_INPUT);
    };
  }

  private static SystemActionPayload buildMove(
      KnowledgeApi knowledge, String ownerId, Map<String, Object> args) {
    String documentId = reqString(args, SystemActionFields.DOCUMENT_ID);
    String parentId = optString(args, SystemActionFields.PARENT_ID);
    Integer rawPosition = optInt(args, SystemActionFields.POSITION);
    int position = rawPosition == null ? 0 : rawPosition;
    DocumentSystemCommand.Move command =
        new DocumentSystemCommand.Move(documentId, parentId, position);
    DocumentSnapshot doc = knowledge.readSnapshot(ownerId, command.documentId());
    SystemActionDetail detail =
        SystemActionDetail.builder()
            .domain(SystemActionDetail.DOMAIN_DOCUMENT)
            .action(ManageDocToolHandler.ACTION_MOVE)
            .title("移动文档位置")
            .summary("移动文档「" + doc.title() + "」到新的目录位置")
            .riskLevel(SystemActionDetail.RISK_LOW)
            .requiresExplicitApproval(false)
            .targetRef(new DocumentRef(doc.id(), doc.revision()))
            .targetLabel(doc.title())
            .changes(
                List.of(
                    new SystemActionChange(
                        "父文档", null, command.parentId() == null ? "（根目录）" : command.parentId()),
                    new SystemActionChange("排序位置", null, String.valueOf(position))))
            .build();
    return new SystemActionPayload(detail, command.documentId(), command);
  }

  private static SystemActionPayload buildCreateTag(Map<String, Object> args) {
    DocumentSystemCommand.CreateTag command =
        new DocumentSystemCommand.CreateTag(reqString(args, SystemActionFields.NAME));
    SystemActionDetail detail =
        SystemActionDetail.builder()
            .domain(SystemActionDetail.DOMAIN_DOCUMENT)
            .action(ManageDocToolHandler.ACTION_CREATE_TAG)
            .title("新建知识库标签")
            .summary("创建标签「" + command.name() + "」")
            .riskLevel(SystemActionDetail.RISK_LOW)
            .requiresExplicitApproval(false)
            .targetLabel(command.name())
            .changes(List.of(new SystemActionChange("标签名称", null, command.name())))
            .build();
    return new SystemActionPayload(detail, "new-tag", command);
  }

  private static SystemActionPayload buildRenameTag(Map<String, Object> args) {
    DocumentSystemCommand.RenameTag command =
        new DocumentSystemCommand.RenameTag(
            reqString(args, SystemActionFields.TAG_ID), reqString(args, SystemActionFields.NAME));
    SystemActionDetail detail =
        SystemActionDetail.builder()
            .domain(SystemActionDetail.DOMAIN_DOCUMENT)
            .action(ManageDocToolHandler.ACTION_RENAME_TAG)
            .title("重命名知识库标签")
            .summary("将标签重命名为「" + command.name() + "」")
            .riskLevel(SystemActionDetail.RISK_LOW)
            .requiresExplicitApproval(false)
            .targetLabel(command.name())
            .changes(List.of(new SystemActionChange("新标签名", null, command.name())))
            .build();
    return new SystemActionPayload(detail, command.tagId(), command);
  }

  private static SystemActionPayload buildSetTags(
      KnowledgeApi knowledge, String ownerId, Map<String, Object> args) {
    String documentId = reqString(args, SystemActionFields.DOCUMENT_ID);
    List<String> tagIds = optStringList(args, SystemActionFields.TAG_IDS);
    DocumentSystemCommand.SetTags command = new DocumentSystemCommand.SetTags(documentId, tagIds);
    DocumentSnapshot doc = knowledge.readSnapshot(ownerId, command.documentId());
    SystemActionDetail detail =
        SystemActionDetail.builder()
            .domain(SystemActionDetail.DOMAIN_DOCUMENT)
            .action(ManageDocToolHandler.ACTION_SET_TAGS)
            .title("设置文档标签")
            .summary("更新文档「" + doc.title() + "」的标签列表（共 " + command.tagIds().size() + " 个）")
            .riskLevel(SystemActionDetail.RISK_LOW)
            .requiresExplicitApproval(false)
            .targetRef(new DocumentRef(doc.id(), doc.revision()))
            .targetLabel(doc.title())
            .changes(
                List.of(
                    new SystemActionChange(
                        "目标标签 ID",
                        null,
                        command.tagIds().isEmpty()
                            ? SystemActionFields.LABEL_CLEARED
                            : String.join(", ", command.tagIds()))))
            .build();
    return new SystemActionPayload(detail, command.documentId(), command);
  }

  private static SystemActionPayload buildCheckpoint(
      KnowledgeApi knowledge, String ownerId, Map<String, Object> args) {
    String documentId = reqString(args, SystemActionFields.DOCUMENT_ID);
    DocumentSnapshot doc = knowledge.readSnapshot(ownerId, documentId);
    Long requestedBase = optLong(args, SystemActionFields.BASE_REVISION);
    long baseRevision = requestedBase == null ? doc.revision() : requestedBase;
    String summary = optString(args, SystemActionFields.SUMMARY);
    DocumentSystemCommand.Checkpoint command =
        new DocumentSystemCommand.Checkpoint(documentId, baseRevision, summary);
    SystemActionDetail detail =
        SystemActionDetail.builder()
            .domain(SystemActionDetail.DOMAIN_DOCUMENT)
            .action(ManageDocToolHandler.ACTION_CHECKPOINT)
            .title("创建文档版本里程碑")
            .summary("为文档「" + doc.title() + "」（修订 r" + baseRevision + "）创建版本里程碑")
            .riskLevel(SystemActionDetail.RISK_LOW)
            .requiresExplicitApproval(false)
            .targetRef(new DocumentRef(doc.id(), doc.revision()))
            .targetLabel(doc.title())
            .changes(
                List.of(
                    new SystemActionChange(
                        "里程碑说明", null, command.summary() == null ? "（无说明）" : command.summary())))
            .build();
    return new SystemActionPayload(detail, command.documentId(), command);
  }

  private static SystemActionPayload buildRestoreVersion(
      KnowledgeApi knowledge, String ownerId, Map<String, Object> args) {
    String documentId = reqString(args, SystemActionFields.DOCUMENT_ID);
    Long revision = optLong(args, SystemActionFields.REVISION);
    DocumentSnapshot doc = knowledge.readSnapshot(ownerId, documentId);
    Long requestedBase = optLong(args, SystemActionFields.BASE_REVISION);
    long baseRevision = requestedBase == null ? doc.revision() : requestedBase;
    DocumentSystemCommand.RestoreVersion command =
        new DocumentSystemCommand.RestoreVersion(documentId, revision, baseRevision);
    SystemActionDetail detail =
        SystemActionDetail.builder()
            .domain(SystemActionDetail.DOMAIN_DOCUMENT)
            .action(ManageDocToolHandler.ACTION_RESTORE_VERSION)
            .title("恢复文档历史版本")
            .summary("将文档「" + doc.title() + "」从 r" + baseRevision + " 恢复到历史修订 r" + revision)
            .riskLevel(SystemActionDetail.RISK_MEDIUM)
            .requiresExplicitApproval(false)
            .targetRef(new DocumentRef(doc.id(), doc.revision()))
            .targetLabel(doc.title())
            .changes(
                List.of(new SystemActionChange("修订版本", "r" + baseRevision, "恢复至 r" + revision)))
            .build();
    return new SystemActionPayload(detail, command.documentId(), command);
  }

  private static SystemActionPayload buildFavorite(
      KnowledgeApi knowledge, String ownerId, Map<String, Object> args) {
    String documentId = reqString(args, SystemActionFields.DOCUMENT_ID);
    Boolean favorite = optBool(args, SystemActionFields.FAVORITE);
    DocumentSystemCommand.Favorite command =
        new DocumentSystemCommand.Favorite(documentId, favorite);
    DocumentSnapshot doc = knowledge.readSnapshot(ownerId, command.documentId());
    boolean fav = command.favorite();
    SystemActionDetail detail =
        SystemActionDetail.builder()
            .domain(SystemActionDetail.DOMAIN_DOCUMENT)
            .action(ManageDocToolHandler.ACTION_FAVORITE)
            .title(fav ? "收藏文档" : "取消收藏文档")
            .summary((fav ? "将文档加入收藏：" : "取消收藏文档：") + doc.title())
            .riskLevel(SystemActionDetail.RISK_LOW)
            .requiresExplicitApproval(false)
            .targetRef(new DocumentRef(doc.id(), doc.revision()))
            .targetLabel(doc.title())
            .changes(List.of(new SystemActionChange("收藏状态", null, fav ? "已收藏" : "未收藏")))
            .build();
    return new SystemActionPayload(detail, command.documentId(), command);
  }

  private static SystemActionPayload buildTrash(
      KnowledgeApi knowledge, String ownerId, Map<String, Object> args) {
    String documentId = reqString(args, SystemActionFields.DOCUMENT_ID);
    DocumentSnapshot doc = knowledge.readSnapshot(ownerId, documentId);
    Long requestedBase = optLong(args, SystemActionFields.BASE_REVISION);
    long baseRevision = requestedBase == null ? doc.revision() : requestedBase;
    DocumentSystemCommand.Trash command = new DocumentSystemCommand.Trash(documentId, baseRevision);
    SystemActionDetail detail =
        SystemActionDetail.builder()
            .domain(SystemActionDetail.DOMAIN_DOCUMENT)
            .action(ManageDocToolHandler.ACTION_TRASH)
            .title("移入文档回收站")
            .summary("将文档「" + doc.title() + "」移入回收站（可恢复）")
            .riskLevel(SystemActionDetail.RISK_MEDIUM)
            .requiresExplicitApproval(false)
            .targetRef(new DocumentRef(doc.id(), doc.revision()))
            .targetLabel(doc.title())
            .changes(List.of(new SystemActionChange("文档位置", "活跃知识库", "回收站")))
            .build();
    return new SystemActionPayload(detail, command.documentId(), command);
  }

  private static SystemActionPayload buildRestore(Map<String, Object> args) {
    String documentId = reqString(args, SystemActionFields.DOCUMENT_ID);
    Long baseRevision = optLong(args, SystemActionFields.BASE_REVISION);
    DocumentSystemCommand.Restore command =
        new DocumentSystemCommand.Restore(documentId, baseRevision);
    SystemActionDetail detail =
        SystemActionDetail.builder()
            .domain(SystemActionDetail.DOMAIN_DOCUMENT)
            .action(ManageDocToolHandler.ACTION_RESTORE)
            .title("恢复回收站文档")
            .summary("从回收站恢复文档 " + command.documentId())
            .riskLevel(SystemActionDetail.RISK_LOW)
            .requiresExplicitApproval(false)
            .targetLabel(command.documentId())
            .changes(List.of(new SystemActionChange("文档位置", "回收站", "活跃知识库")))
            .build();
    return new SystemActionPayload(detail, command.documentId(), command);
  }

  private static SystemActionPayload buildAsset(
      KnowledgeApi knowledge, String ownerId, Map<String, Object> args, boolean attach) {
    String documentId = reqString(args, SystemActionFields.DOCUMENT_ID);
    String assetId = reqString(args, SystemActionFields.ASSET_ID);
    DocumentSystemCommand command =
        attach
            ? new DocumentSystemCommand.AttachAsset(documentId, assetId)
            : new DocumentSystemCommand.DetachAsset(documentId, assetId);
    DocumentSnapshot doc = knowledge.readSnapshot(ownerId, documentId);
    SystemActionDetail detail =
        SystemActionDetail.builder()
            .domain(SystemActionDetail.DOMAIN_DOCUMENT)
            .action(command.action())
            .title(attach ? "关联文档附件" : "解除文档附件关联")
            .summary((attach ? "为文档关联附件：" : "解除文档附件关联：") + doc.title())
            .riskLevel(attach ? SystemActionDetail.RISK_LOW : SystemActionDetail.RISK_MEDIUM)
            .requiresExplicitApproval(false)
            .targetRef(new DocumentRef(doc.id(), doc.revision()))
            .targetLabel(doc.title())
            .changes(
                List.of(
                    attach
                        ? new SystemActionChange("附件 ID", null, assetId)
                        : new SystemActionChange("附件 ID", assetId, "（解除关联）")))
            .build();
    return new SystemActionPayload(detail, documentId, command);
  }
}
