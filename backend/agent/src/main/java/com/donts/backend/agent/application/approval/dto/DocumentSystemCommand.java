package com.donts.backend.agent.application.approval.dto;

import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.util.List;

/**
 * 知识文档领域冻结的强类型写操作命令集合。
 */
public sealed interface DocumentSystemCommand extends SystemActionCommand
    permits DocumentSystemCommand.Move,
        DocumentSystemCommand.CreateTag,
        DocumentSystemCommand.RenameTag,
        DocumentSystemCommand.SetTags,
        DocumentSystemCommand.Checkpoint,
        DocumentSystemCommand.RestoreVersion,
        DocumentSystemCommand.Favorite,
        DocumentSystemCommand.Trash,
        DocumentSystemCommand.Restore,
        DocumentSystemCommand.AttachAsset,
        DocumentSystemCommand.DetachAsset {
  @Override
  default String domain() {
    return SystemActionDetail.DOMAIN_DOCUMENT;
  }

  /**
   * 移动文档目录位置命令。
   *
   * @param documentId 文档标识
   * @param parentId   可选父文档标识，null 表示根目录
   * @param position   同级零基排序位置，可空默认 0
   */
  record Move(String documentId, String parentId, Integer position)
      implements DocumentSystemCommand {
    public Move {
      documentId = SystemActionCommand.requireNonBlank(documentId);
      parentId = SystemActionCommand.stripToNull(parentId);
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_DOCUMENT_MOVE;
    }
  }

  /**
   * 新建知识库标签命令。
   *
   * @param name 标签名称
   */
  record CreateTag(String name) implements DocumentSystemCommand {
    public CreateTag {
      name = SystemActionCommand.requireNonBlank(name);
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_DOCUMENT_CREATE_TAG;
    }
  }

  /**
   * 重命名知识库标签命令。
   *
   * @param tagId 标签标识
   * @param name  新标签名称
   */
  record RenameTag(String tagId, String name) implements DocumentSystemCommand {
    public RenameTag {
      tagId = SystemActionCommand.requireNonBlank(tagId);
      name = SystemActionCommand.requireNonBlank(name);
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_DOCUMENT_RENAME_TAG;
    }
  }

  /**
   * 全量设置文档关联标签命令。
   *
   * @param documentId 文档标识
   * @param tagIds     目标标签标识列表（允许空数组清空标签）
   */
  record SetTags(String documentId, List<String> tagIds) implements DocumentSystemCommand {
    public SetTags {
      documentId = SystemActionCommand.requireNonBlank(documentId);
      if (tagIds == null) {
        throw new BusinessException(ErrorCode.INVALID_INPUT);
      }
      tagIds = SystemActionCommand.copyOptionalList(tagIds);
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_DOCUMENT_SET_TAGS;
    }
  }

  /**
   * 创建文档历史版本里程碑命令。
   *
   * @param documentId   文档标识
   * @param baseRevision 基准文档修订号
   * @param summary      可选里程碑说明
   */
  record Checkpoint(String documentId, Long baseRevision, String summary)
      implements DocumentSystemCommand {
    public Checkpoint {
      documentId = SystemActionCommand.requireNonBlank(documentId);
      if (baseRevision == null) {
        throw new BusinessException(ErrorCode.INVALID_INPUT);
      }
      summary = SystemActionCommand.stripToNull(summary);
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_DOCUMENT_CHECKPOINT;
    }
  }

  /**
   * 恢复文档历史修订命令。
   *
   * @param documentId   文档标识
   * @param revision     目标历史修订号（须 >= 1）
   * @param baseRevision 当前基准文档修订号
   */
  record RestoreVersion(String documentId, Long revision, Long baseRevision)
      implements DocumentSystemCommand {
    public RestoreVersion {
      documentId = SystemActionCommand.requireNonBlank(documentId);
      if (revision == null || revision < 1 || baseRevision == null) {
        throw new BusinessException(ErrorCode.INVALID_INPUT);
      }
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_DOCUMENT_RESTORE_VERSION;
    }
  }

  /**
   * 切换文档收藏状态命令。
   *
   * @param documentId 文档标识
   * @param favorite   目标收藏布尔状态
   */
  record Favorite(String documentId, Boolean favorite) implements DocumentSystemCommand {
    public Favorite {
      documentId = SystemActionCommand.requireNonBlank(documentId);
      if (favorite == null) {
        throw new BusinessException(ErrorCode.INVALID_INPUT);
      }
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_DOCUMENT_FAVORITE;
    }
  }

  /**
   * 将文档移入回收站命令。
   *
   * @param documentId   文档标识
   * @param baseRevision 当前基准文档修订号
   */
  record Trash(String documentId, Long baseRevision) implements DocumentSystemCommand {
    public Trash {
      documentId = SystemActionCommand.requireNonBlank(documentId);
      if (baseRevision == null) {
        throw new BusinessException(ErrorCode.INVALID_INPUT);
      }
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_DOCUMENT_TRASH;
    }
  }

  /**
   * 从回收站恢复文档命令。
   *
   * @param documentId   文档标识
   * @param baseRevision 回收站文档当前修订号（须 >= 1）
   */
  record Restore(String documentId, Long baseRevision) implements DocumentSystemCommand {
    public Restore {
      documentId = SystemActionCommand.requireNonBlank(documentId);
      if (baseRevision == null || baseRevision < 1) {
        throw new BusinessException(ErrorCode.INVALID_INPUT);
      }
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_DOCUMENT_RESTORE;
    }
  }

  /**
   * 为文档关联私有附件命令。
   *
   * @param documentId 文档标识
   * @param assetId    附件标识
   */
  record AttachAsset(String documentId, String assetId) implements DocumentSystemCommand {
    public AttachAsset {
      documentId = SystemActionCommand.requireNonBlank(documentId);
      assetId = SystemActionCommand.requireNonBlank(assetId);
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_DOCUMENT_ATTACH_ASSET;
    }
  }

  /**
   * 解除文档附件关联命令。
   *
   * @param documentId 文档标识
   * @param assetId    附件标识
   */
  record DetachAsset(String documentId, String assetId) implements DocumentSystemCommand {
    public DetachAsset {
      documentId = SystemActionCommand.requireNonBlank(documentId);
      assetId = SystemActionCommand.requireNonBlank(assetId);
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_DOCUMENT_DETACH_ASSET;
    }
  }
}
