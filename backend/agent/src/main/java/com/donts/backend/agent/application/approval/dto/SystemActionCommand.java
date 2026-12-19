package com.donts.backend.agent.application.approval.dto;

import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.fasterxml.jackson.annotation.JsonSubTypes;
import com.fasterxml.jackson.annotation.JsonTypeInfo;
import java.util.ArrayList;
import java.util.List;
import org.apache.commons.lang3.StringUtils;

/**
 * 强类型多态系统操作冻结命令密封层次：在构造与反序列化阶段一次性完成字段与业务不变式校验。
 */
@JsonTypeInfo(use = JsonTypeInfo.Id.NAME, property = "commandType")
@JsonSubTypes({
  @JsonSubTypes.Type(
      value = CaptureSystemCommand.Create.class,
      name = SystemActionCommand.TYPE_CAPTURE_CREATE),
  @JsonSubTypes.Type(
      value = CaptureSystemCommand.Update.class,
      name = SystemActionCommand.TYPE_CAPTURE_UPDATE),
  @JsonSubTypes.Type(
      value = CaptureSystemCommand.AddEntry.class,
      name = SystemActionCommand.TYPE_CAPTURE_ADD_ENTRY),
  @JsonSubTypes.Type(
      value = CaptureSystemCommand.UpdateEntry.class,
      name = SystemActionCommand.TYPE_CAPTURE_UPDATE_ENTRY),
  @JsonSubTypes.Type(
      value = CaptureSystemCommand.DeleteEntry.class,
      name = SystemActionCommand.TYPE_CAPTURE_DELETE_ENTRY),
  @JsonSubTypes.Type(
      value = CaptureSystemCommand.AddTag.class,
      name = SystemActionCommand.TYPE_CAPTURE_ADD_TAG),
  @JsonSubTypes.Type(
      value = CaptureSystemCommand.RemoveTag.class,
      name = SystemActionCommand.TYPE_CAPTURE_REMOVE_TAG),
  @JsonSubTypes.Type(
      value = CaptureSystemCommand.Trash.class,
      name = SystemActionCommand.TYPE_CAPTURE_TRASH),
  @JsonSubTypes.Type(
      value = CaptureSystemCommand.Restore.class,
      name = SystemActionCommand.TYPE_CAPTURE_RESTORE),
  @JsonSubTypes.Type(
      value = CaptureSystemCommand.Promote.class,
      name = SystemActionCommand.TYPE_CAPTURE_PROMOTE),
  @JsonSubTypes.Type(
      value = CaptureSystemCommand.RefreshSnapshot.class,
      name = SystemActionCommand.TYPE_CAPTURE_REFRESH_SNAPSHOT),
  @JsonSubTypes.Type(
      value = DocumentSystemCommand.Move.class,
      name = SystemActionCommand.TYPE_DOCUMENT_MOVE),
  @JsonSubTypes.Type(
      value = DocumentSystemCommand.CreateTag.class,
      name = SystemActionCommand.TYPE_DOCUMENT_CREATE_TAG),
  @JsonSubTypes.Type(
      value = DocumentSystemCommand.RenameTag.class,
      name = SystemActionCommand.TYPE_DOCUMENT_RENAME_TAG),
  @JsonSubTypes.Type(
      value = DocumentSystemCommand.SetTags.class,
      name = SystemActionCommand.TYPE_DOCUMENT_SET_TAGS),
  @JsonSubTypes.Type(
      value = DocumentSystemCommand.Checkpoint.class,
      name = SystemActionCommand.TYPE_DOCUMENT_CHECKPOINT),
  @JsonSubTypes.Type(
      value = DocumentSystemCommand.RestoreVersion.class,
      name = SystemActionCommand.TYPE_DOCUMENT_RESTORE_VERSION),
  @JsonSubTypes.Type(
      value = DocumentSystemCommand.Favorite.class,
      name = SystemActionCommand.TYPE_DOCUMENT_FAVORITE),
  @JsonSubTypes.Type(
      value = DocumentSystemCommand.Trash.class,
      name = SystemActionCommand.TYPE_DOCUMENT_TRASH),
  @JsonSubTypes.Type(
      value = DocumentSystemCommand.Restore.class,
      name = SystemActionCommand.TYPE_DOCUMENT_RESTORE),
  @JsonSubTypes.Type(
      value = DocumentSystemCommand.AttachAsset.class,
      name = SystemActionCommand.TYPE_DOCUMENT_ATTACH_ASSET),
  @JsonSubTypes.Type(
      value = DocumentSystemCommand.DetachAsset.class,
      name = SystemActionCommand.TYPE_DOCUMENT_DETACH_ASSET),
  @JsonSubTypes.Type(
      value = BlogSystemCommand.Publish.class,
      name = SystemActionCommand.TYPE_BLOG_PUBLISH),
  @JsonSubTypes.Type(
      value = BlogSystemCommand.Unpublish.class,
      name = SystemActionCommand.TYPE_BLOG_UNPUBLISH),
  @JsonSubTypes.Type(
      value = BlogSystemCommand.UpdateMeta.class,
      name = SystemActionCommand.TYPE_BLOG_UPDATE_META),
  @JsonSubTypes.Type(
      value = BlogSystemCommand.ShareCreate.class,
      name = SystemActionCommand.TYPE_BLOG_SHARE_CREATE),
  @JsonSubTypes.Type(
      value = BlogSystemCommand.ShareRevoke.class,
      name = SystemActionCommand.TYPE_BLOG_SHARE_REVOKE),
  @JsonSubTypes.Type(
      value = WorkspaceSystemCommand.PreferencesUpdate.class,
      name = SystemActionCommand.TYPE_WORKSPACE_PREFERENCES_UPDATE),
  @JsonSubTypes.Type(
      value = WorkspaceSystemCommand.SkillSave.class,
      name = SystemActionCommand.TYPE_WORKSPACE_SKILL_SAVE)
})
public sealed interface SystemActionCommand
    permits CaptureSystemCommand, DocumentSystemCommand, BlogSystemCommand, WorkspaceSystemCommand {
  /** 多态判别键 JSON 属性名。 */
  String TYPE_PROPERTY = "commandType";

  /** 收集箱动作编码：新建卡片。 */
  String ACTION_CAPTURE_CREATE = "create";

  /** 收集箱动作编码：更新卡片。 */
  String ACTION_CAPTURE_UPDATE = "update";

  /** 收集箱动作编码：追加追记。 */
  String ACTION_CAPTURE_ADD_ENTRY = "add_entry";

  /** 收集箱动作编码：修改追记。 */
  String ACTION_CAPTURE_UPDATE_ENTRY = "update_entry";

  /** 收集箱动作编码：删除追记。 */
  String ACTION_CAPTURE_DELETE_ENTRY = "delete_entry";

  /** 收集箱动作编码：添加标签。 */
  String ACTION_CAPTURE_ADD_TAG = "add_tag";

  /** 收集箱动作编码：移除标签。 */
  String ACTION_CAPTURE_REMOVE_TAG = "remove_tag";

  /** 收集箱动作编码：移入回收站。 */
  String ACTION_CAPTURE_TRASH = "trash";

  /** 收集箱动作编码：从回收站恢复。 */
  String ACTION_CAPTURE_RESTORE = "restore";

  /** 收集箱动作编码：晋升为文档。 */
  String ACTION_CAPTURE_PROMOTE = "promote";

  /** 收集箱动作编码：刷新快照。 */
  String ACTION_CAPTURE_REFRESH_SNAPSHOT = "refresh_snapshot";

  /** 文档动作编码：移动位置。 */
  String ACTION_DOCUMENT_MOVE = "move";

  /** 文档动作编码：新建标签。 */
  String ACTION_DOCUMENT_CREATE_TAG = "create_tag";

  /** 文档动作编码：重命名标签。 */
  String ACTION_DOCUMENT_RENAME_TAG = "rename_tag";

  /** 文档动作编码：设置标签。 */
  String ACTION_DOCUMENT_SET_TAGS = "set_tags";

  /** 文档动作编码：创建里程碑。 */
  String ACTION_DOCUMENT_CHECKPOINT = "checkpoint";

  /** 文档动作编码：恢复历史版本。 */
  String ACTION_DOCUMENT_RESTORE_VERSION = "restore_version";

  /** 文档动作编码：收藏切换。 */
  String ACTION_DOCUMENT_FAVORITE = "favorite";

  /** 文档动作编码：移入回收站。 */
  String ACTION_DOCUMENT_TRASH = "trash";

  /** 文档动作编码：从回收站恢复。 */
  String ACTION_DOCUMENT_RESTORE = "restore";

  /** 文档动作编码：绑定附件。 */
  String ACTION_DOCUMENT_ATTACH_ASSET = "attach_asset";

  /** 文档动作编码：解绑附件。 */
  String ACTION_DOCUMENT_DETACH_ASSET = "detach_asset";

  /** 博客动作编码：公开发布。 */
  String ACTION_BLOG_PUBLISH = "publish";

  /** 博客动作编码：撤回发布。 */
  String ACTION_BLOG_UNPUBLISH = "unpublish";

  /** 博客动作编码：更新元信息。 */
  String ACTION_BLOG_UPDATE_META = "update_meta";

  /** 博客动作编码：创建分享。 */
  String ACTION_BLOG_SHARE_CREATE = "share_create";

  /** 博客动作编码：撤销分享。 */
  String ACTION_BLOG_SHARE_REVOKE = "share_revoke";

  /** 工作区动作编码：更新外观偏好。 */
  String ACTION_WORKSPACE_PREFERENCES_UPDATE = "preferences_update";

  /** 工作区动作编码：保存自定义技能。 */
  String ACTION_WORKSPACE_SKILL_SAVE = "skill_save";

  /** 多态类型名：收集箱新建卡片。 */
  String TYPE_CAPTURE_CREATE = SystemActionDetail.DOMAIN_CAPTURE + "." + ACTION_CAPTURE_CREATE;

  /** 多态类型名：收集箱更新卡片。 */
  String TYPE_CAPTURE_UPDATE = SystemActionDetail.DOMAIN_CAPTURE + "." + ACTION_CAPTURE_UPDATE;

  /** 多态类型名：收集箱追加追记。 */
  String TYPE_CAPTURE_ADD_ENTRY =
      SystemActionDetail.DOMAIN_CAPTURE + "." + ACTION_CAPTURE_ADD_ENTRY;

  /** 多态类型名：收集箱修改追记。 */
  String TYPE_CAPTURE_UPDATE_ENTRY =
      SystemActionDetail.DOMAIN_CAPTURE + "." + ACTION_CAPTURE_UPDATE_ENTRY;

  /** 多态类型名：收集箱删除追记。 */
  String TYPE_CAPTURE_DELETE_ENTRY =
      SystemActionDetail.DOMAIN_CAPTURE + "." + ACTION_CAPTURE_DELETE_ENTRY;

  /** 多态类型名：收集箱添加标签。 */
  String TYPE_CAPTURE_ADD_TAG = SystemActionDetail.DOMAIN_CAPTURE + "." + ACTION_CAPTURE_ADD_TAG;

  /** 多态类型名：收集箱移除标签。 */
  String TYPE_CAPTURE_REMOVE_TAG =
      SystemActionDetail.DOMAIN_CAPTURE + "." + ACTION_CAPTURE_REMOVE_TAG;

  /** 多态类型名：收集箱移入回收站。 */
  String TYPE_CAPTURE_TRASH = SystemActionDetail.DOMAIN_CAPTURE + "." + ACTION_CAPTURE_TRASH;

  /** 多态类型名：收集箱从回收站恢复。 */
  String TYPE_CAPTURE_RESTORE = SystemActionDetail.DOMAIN_CAPTURE + "." + ACTION_CAPTURE_RESTORE;

  /** 多态类型名：收集箱晋升文档。 */
  String TYPE_CAPTURE_PROMOTE = SystemActionDetail.DOMAIN_CAPTURE + "." + ACTION_CAPTURE_PROMOTE;

  /** 多态类型名：收集箱刷新快照。 */
  String TYPE_CAPTURE_REFRESH_SNAPSHOT =
      SystemActionDetail.DOMAIN_CAPTURE + "." + ACTION_CAPTURE_REFRESH_SNAPSHOT;

  /** 多态类型名：文档移动位置。 */
  String TYPE_DOCUMENT_MOVE = SystemActionDetail.DOMAIN_DOCUMENT + "." + ACTION_DOCUMENT_MOVE;

  /** 多态类型名：文档新建标签。 */
  String TYPE_DOCUMENT_CREATE_TAG =
      SystemActionDetail.DOMAIN_DOCUMENT + "." + ACTION_DOCUMENT_CREATE_TAG;

  /** 多态类型名：文档重命名标签。 */
  String TYPE_DOCUMENT_RENAME_TAG =
      SystemActionDetail.DOMAIN_DOCUMENT + "." + ACTION_DOCUMENT_RENAME_TAG;

  /** 多态类型名：文档设置标签。 */
  String TYPE_DOCUMENT_SET_TAGS =
      SystemActionDetail.DOMAIN_DOCUMENT + "." + ACTION_DOCUMENT_SET_TAGS;

  /** 多态类型名：文档创建里程碑。 */
  String TYPE_DOCUMENT_CHECKPOINT =
      SystemActionDetail.DOMAIN_DOCUMENT + "." + ACTION_DOCUMENT_CHECKPOINT;

  /** 多态类型名：文档恢复历史版本。 */
  String TYPE_DOCUMENT_RESTORE_VERSION =
      SystemActionDetail.DOMAIN_DOCUMENT + "." + ACTION_DOCUMENT_RESTORE_VERSION;

  /** 多态类型名：文档收藏切换。 */
  String TYPE_DOCUMENT_FAVORITE =
      SystemActionDetail.DOMAIN_DOCUMENT + "." + ACTION_DOCUMENT_FAVORITE;

  /** 多态类型名：文档移入回收站。 */
  String TYPE_DOCUMENT_TRASH = SystemActionDetail.DOMAIN_DOCUMENT + "." + ACTION_DOCUMENT_TRASH;

  /** 多态类型名：文档恢复。 */
  String TYPE_DOCUMENT_RESTORE = SystemActionDetail.DOMAIN_DOCUMENT + "." + ACTION_DOCUMENT_RESTORE;

  /** 多态类型名：文档绑定附件。 */
  String TYPE_DOCUMENT_ATTACH_ASSET =
      SystemActionDetail.DOMAIN_DOCUMENT + "." + ACTION_DOCUMENT_ATTACH_ASSET;

  /** 多态类型名：文档解绑附件。 */
  String TYPE_DOCUMENT_DETACH_ASSET =
      SystemActionDetail.DOMAIN_DOCUMENT + "." + ACTION_DOCUMENT_DETACH_ASSET;

  /** 多态类型名：博客公开发布。 */
  String TYPE_BLOG_PUBLISH = SystemActionDetail.DOMAIN_BLOG + "." + ACTION_BLOG_PUBLISH;

  /** 多态类型名：博客撤回发布。 */
  String TYPE_BLOG_UNPUBLISH = SystemActionDetail.DOMAIN_BLOG + "." + ACTION_BLOG_UNPUBLISH;

  /** 多态类型名：博客更新元信息。 */
  String TYPE_BLOG_UPDATE_META = SystemActionDetail.DOMAIN_BLOG + "." + ACTION_BLOG_UPDATE_META;

  /** 多态类型名：博客创建分享。 */
  String TYPE_BLOG_SHARE_CREATE = SystemActionDetail.DOMAIN_BLOG + "." + ACTION_BLOG_SHARE_CREATE;

  /** 多态类型名：博客撤销分享。 */
  String TYPE_BLOG_SHARE_REVOKE = SystemActionDetail.DOMAIN_BLOG + "." + ACTION_BLOG_SHARE_REVOKE;

  /** 多态类型名：工作区更新偏好。 */
  String TYPE_WORKSPACE_PREFERENCES_UPDATE =
      SystemActionDetail.DOMAIN_WORKSPACE + "." + ACTION_WORKSPACE_PREFERENCES_UPDATE;

  /** 多态类型名：工作区保存技能。 */
  String TYPE_WORKSPACE_SKILL_SAVE =
      SystemActionDetail.DOMAIN_WORKSPACE + "." + ACTION_WORKSPACE_SKILL_SAVE;

  /** 返回所属领域标识。 */
  String domain();

  /** 返回领域内动作标识。 */
  String action();

  /** 校验非空字符串并去除首尾空白。 */
  static String requireNonBlank(String value) {
    if (StringUtils.isBlank(value)) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    return value.strip();
  }

  /** 将空白字符串规范化为 null，否则去除首尾空白。 */
  static String stripToNull(String value) {
    return StringUtils.isBlank(value) ? null : value.strip();
  }

  /** 复制并校验可选字符串列表（允许 null；非空时禁止空白元素）。 */
  static List<String> copyOptionalList(List<String> values) {
    if (values == null) {
      return null;
    }
    List<String> cleaned = new ArrayList<>(values.size());
    for (String item : values) {
      cleaned.add(requireNonBlank(item));
    }
    return List.copyOf(cleaned);
  }
}
