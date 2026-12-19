package com.donts.backend.agent.application.approval.dto;

import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.util.List;
import lombok.Builder;

/**
 * 收集箱领域冻结的强类型写操作命令集合。
 */
public sealed interface CaptureSystemCommand extends SystemActionCommand
    permits CaptureSystemCommand.Create,
        CaptureSystemCommand.Update,
        CaptureSystemCommand.AddEntry,
        CaptureSystemCommand.UpdateEntry,
        CaptureSystemCommand.DeleteEntry,
        CaptureSystemCommand.AddTag,
        CaptureSystemCommand.RemoveTag,
        CaptureSystemCommand.Trash,
        CaptureSystemCommand.Restore,
        CaptureSystemCommand.Promote,
        CaptureSystemCommand.RefreshSnapshot {
  @Override
  default String domain() {
    return SystemActionDetail.DOMAIN_CAPTURE;
  }

  /**
   * 新建收集卡片命令。
   *
   * @param rawText   可选原始文本
   * @param sourceUrl 可选来源链接
   * @param title     可选标题
   * @param entry     可选初始追记
   * @param tags      可选标签列表
   * @param assetIds  可选附件标识列表
   */
  @Builder
  record Create(
      String rawText,
      String sourceUrl,
      String title,
      String entry,
      List<String> tags,
      List<String> assetIds)
      implements CaptureSystemCommand {
    public Create {
      rawText = SystemActionCommand.stripToNull(rawText);
      sourceUrl = SystemActionCommand.stripToNull(sourceUrl);
      if (rawText == null && sourceUrl == null) {
        throw new BusinessException(ErrorCode.INVALID_INPUT);
      }
      title = SystemActionCommand.stripToNull(title);
      entry = SystemActionCommand.stripToNull(entry);
      tags = SystemActionCommand.copyOptionalList(tags);
      assetIds = SystemActionCommand.copyOptionalList(assetIds);
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_CAPTURE_CREATE;
    }
  }

  /**
   * 更新收集卡片属性命令。
   *
   * @param captureId    卡片标识
   * @param clearTitle   是否清空自定义标题
   * @param title        新标题
   * @param pinned       是否置顶
   * @param archived     是否归档
   * @param baseRevision 可选乐观锁基准修订号
   */
  @Builder
  record Update(
      String captureId,
      Boolean clearTitle,
      String title,
      Boolean pinned,
      Boolean archived,
      Long baseRevision)
      implements CaptureSystemCommand {
    public Update {
      captureId = SystemActionCommand.requireNonBlank(captureId);
      title = SystemActionCommand.stripToNull(title);
      if (Boolean.TRUE.equals(clearTitle) && title != null) {
        throw new BusinessException(ErrorCode.INVALID_INPUT);
      }
      if (!Boolean.TRUE.equals(clearTitle) && title == null && pinned == null && archived == null) {
        throw new BusinessException(ErrorCode.INVALID_INPUT);
      }
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_CAPTURE_UPDATE;
    }
  }

  /**
   * 追加收集卡片追记命令。
   *
   * @param captureId 卡片标识
   * @param body      追记正文
   */
  record AddEntry(String captureId, String body) implements CaptureSystemCommand {
    public AddEntry {
      captureId = SystemActionCommand.requireNonBlank(captureId);
      body = SystemActionCommand.requireNonBlank(body);
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_CAPTURE_ADD_ENTRY;
    }
  }

  /**
   * 修改收集卡片追记命令。
   *
   * @param captureId 卡片标识
   * @param entryId   追记标识
   * @param body      新追记正文
   */
  record UpdateEntry(String captureId, String entryId, String body)
      implements CaptureSystemCommand {
    public UpdateEntry {
      captureId = SystemActionCommand.requireNonBlank(captureId);
      entryId = SystemActionCommand.requireNonBlank(entryId);
      body = SystemActionCommand.requireNonBlank(body);
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_CAPTURE_UPDATE_ENTRY;
    }
  }

  /**
   * 删除收集卡片追记命令。
   *
   * @param captureId 卡片标识
   * @param entryId   追记标识
   */
  record DeleteEntry(String captureId, String entryId) implements CaptureSystemCommand {
    public DeleteEntry {
      captureId = SystemActionCommand.requireNonBlank(captureId);
      entryId = SystemActionCommand.requireNonBlank(entryId);
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_CAPTURE_DELETE_ENTRY;
    }
  }

  /**
   * 添加收集卡片标签命令。
   *
   * @param captureId 卡片标识
   * @param tagName   标签名称
   */
  record AddTag(String captureId, String tagName) implements CaptureSystemCommand {
    public AddTag {
      captureId = SystemActionCommand.requireNonBlank(captureId);
      tagName = SystemActionCommand.requireNonBlank(tagName);
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_CAPTURE_ADD_TAG;
    }
  }

  /**
   * 移除收集卡片标签命令。
   *
   * @param captureId 卡片标识
   * @param tagName   标签名称
   */
  record RemoveTag(String captureId, String tagName) implements CaptureSystemCommand {
    public RemoveTag {
      captureId = SystemActionCommand.requireNonBlank(captureId);
      tagName = SystemActionCommand.requireNonBlank(tagName);
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_CAPTURE_REMOVE_TAG;
    }
  }

  /**
   * 移入收集回收站命令。
   *
   * @param captureId 卡片标识
   */
  record Trash(String captureId) implements CaptureSystemCommand {
    public Trash {
      captureId = SystemActionCommand.requireNonBlank(captureId);
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_CAPTURE_TRASH;
    }
  }

  /**
   * 从回收站恢复收集卡片命令。
   *
   * @param captureId 卡片标识
   */
  record Restore(String captureId) implements CaptureSystemCommand {
    public Restore {
      captureId = SystemActionCommand.requireNonBlank(captureId);
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_CAPTURE_RESTORE;
    }
  }

  /**
   * 将收集卡片晋升为知识文档命令。
   *
   * @param captureId 卡片标识
   * @param title     可选目标文档标题
   * @param parentId  可选父文档标识
   * @param position  可选目录排序位置
   */
  record Promote(String captureId, String title, String parentId, Integer position)
      implements CaptureSystemCommand {
    public Promote {
      captureId = SystemActionCommand.requireNonBlank(captureId);
      title = SystemActionCommand.stripToNull(title);
      parentId = SystemActionCommand.stripToNull(parentId);
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_CAPTURE_PROMOTE;
    }
  }

  /**
   * 刷新收集卡片网页快照命令。
   *
   * @param captureId 卡片标识
   */
  record RefreshSnapshot(String captureId) implements CaptureSystemCommand {
    public RefreshSnapshot {
      captureId = SystemActionCommand.requireNonBlank(captureId);
    }

    @Override
    public String action() {
      return SystemActionCommand.ACTION_CAPTURE_REFRESH_SNAPSHOT;
    }
  }
}
