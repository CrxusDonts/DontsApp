package com.donts.backend.agent.application.systemtools;

import static com.donts.backend.agent.application.systemtools.SystemActionToolSupport.optBool;
import static com.donts.backend.agent.application.systemtools.SystemActionToolSupport.optInstant;
import static com.donts.backend.agent.application.systemtools.SystemActionToolSupport.optInt;
import static com.donts.backend.agent.application.systemtools.SystemActionToolSupport.optLong;
import static com.donts.backend.agent.application.systemtools.SystemActionToolSupport.optString;
import static com.donts.backend.agent.application.systemtools.SystemActionToolSupport.optStringList;
import static com.donts.backend.agent.application.systemtools.SystemActionToolSupport.reqString;

import com.donts.backend.agent.application.approval.ApprovalService;
import com.donts.backend.agent.application.approval.dto.BlogSystemCommand;
import com.donts.backend.agent.application.approval.dto.SystemActionChange;
import com.donts.backend.agent.application.approval.dto.SystemActionDetail;
import com.donts.backend.agent.application.approval.dto.SystemActionPayload;
import com.donts.backend.agent.application.execution.dto.ToolAccessMode;
import com.donts.backend.agent.application.execution.dto.ToolCall;
import com.donts.backend.agent.application.execution.dto.ToolOutcome;
import com.donts.backend.agent.application.execution.tool.ToolActionSchema;
import com.donts.backend.agent.application.execution.tool.ToolHandler;
import com.donts.backend.agent.application.execution.tool.ToolInputSchema;
import com.donts.backend.agent.application.execution.tool.ToolSchemas;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.domain.task.model.DocumentRef;
import com.donts.backend.blog.api.BlogManageApi;
import com.donts.backend.blog.api.BlogManageApi.PostDetail;
import com.donts.backend.blog.api.BlogManageApi.PostSummary;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 博客公开文章、标签与私密分享管理工具（publish 与 share_create 在任何模式下均强制人工显式确认）。 */
@Component
@RequiredArgsConstructor
public class ManageBlogToolHandler implements ToolHandler<Map<String, Object>, Object> {
  /** 只读操作：分页列出博客文章。 */
  static final String ACTION_LIST = "list";

  /** 只读操作：读取指定文档的博客发布状态。 */
  static final String ACTION_GET = "get";

  /** 只读操作：分页列出博客公开标签目录。 */
  static final String ACTION_TAGS_LIST = "tags_list";

  /** 只读操作：列出文章私密分享链接。 */
  static final String ACTION_SHARE_LIST = "share_list";

  /** 高敏对外写操作：公开发布博客文章（严禁 Bypass 绕过）。 */
  static final String ACTION_PUBLISH = "publish";

  /** 可逆内部写操作：撤回已发布的博客文章。 */
  static final String ACTION_UNPUBLISH = "unpublish";

  /** 可逆内部写操作：更新博客草稿元信息。 */
  static final String ACTION_UPDATE_META = "update_meta";

  /** 高敏对外写操作：创建文章公开只读分享链接（严禁 Bypass 绕过）。 */
  static final String ACTION_SHARE_CREATE = "share_create";

  /** 可逆内部写操作：撤销文章私密分享链接。 */
  static final String ACTION_SHARE_REVOKE = "share_revoke";

  /** 动作参数表同时生成模型说明和执行前校验。 */
  private static final ToolActionSchema.Views SCHEMA =
      new ToolActionSchema()
          .action(
              ACTION_LIST,
              List.of(),
              SystemActionFields.QUERY,
              SystemActionFields.STATUS,
              SystemActionFields.TAG,
              SystemActionFields.PAGE,
              SystemActionFields.PAGE_SIZE)
          .action(ACTION_GET, List.of(SystemActionFields.DOCUMENT_ID))
          .action(
              ACTION_TAGS_LIST,
              List.of(),
              SystemActionFields.QUERY,
              SystemActionFields.PAGE,
              SystemActionFields.PAGE_SIZE)
          .action(ACTION_SHARE_LIST, List.of(), SystemActionFields.DOCUMENT_ID)
          .action(
              ACTION_PUBLISH,
              List.of(SystemActionFields.DOCUMENT_ID),
              SystemActionFields.TITLE,
              SystemActionFields.SLUG,
              SystemActionFields.SUMMARY,
              SystemActionFields.TAGS,
              SystemActionFields.PINNED,
              SystemActionFields.COVER_ASSET_ID,
              SystemActionFields.CLEAR_COVER,
              SystemActionFields.DOWNLOAD_ASSET_IDS,
              SystemActionFields.BASE_REVISION)
          .action(
              ACTION_UNPUBLISH,
              List.of(),
              SystemActionFields.DOCUMENT_ID,
              SystemActionFields.POST_ID,
              SystemActionFields.BASE_REVISION)
          .action(
              ACTION_UPDATE_META,
              List.of(SystemActionFields.DOCUMENT_ID),
              SystemActionFields.TITLE,
              SystemActionFields.SLUG,
              SystemActionFields.SUMMARY,
              SystemActionFields.TAGS,
              SystemActionFields.PINNED,
              SystemActionFields.COVER_ASSET_ID,
              SystemActionFields.CLEAR_COVER,
              SystemActionFields.DOWNLOAD_ASSET_IDS,
              SystemActionFields.BASE_REVISION)
          .action(
              ACTION_SHARE_CREATE,
              List.of(SystemActionFields.DOCUMENT_ID),
              SystemActionFields.EXPIRES_AT,
              SystemActionFields.BASE_REVISION)
          .action(ACTION_SHARE_REVOKE, List.of(SystemActionFields.DOCUMENT_ID))
          .build(AgentToolNames.MANAGE_BLOG, buildFields());

  /** 博客跨模块管理公开接口。 */
  private final BlogManageApi blog;

  /** 审批与提案准备服务。 */
  private final ApprovalService approvals;

  @Override
  public String name() {
    return AgentToolNames.MANAGE_BLOG;
  }

  @Override
  public String description() {
    return "管理博客和文章分享。公开发布和创建分享链接即使在 Bypass 模式也必须由用户确认。";
  }

  @Override
  public ToolInputSchema<Map<String, Object>> inputSchema(boolean readOnly) {
    return SCHEMA.select(readOnly);
  }

  @Override
  public ToolAccessMode accessMode() {
    return ToolAccessMode.APPROVAL_REQUIRED;
  }

  @Override
  public ToolOutcome<Object> invoke(Map<String, Object> args, ToolCall call) {
    String ownerId = call.lease().ownerId();
    String action = reqString(args, SystemActionFields.ACTION);
    return switch (action) {
      case ACTION_LIST ->
          new ToolOutcome.Succeeded<>(
              blog.listPosts(
                  ownerId,
                  optString(args, SystemActionFields.QUERY),
                  optString(args, SystemActionFields.STATUS),
                  optString(args, SystemActionFields.TAG),
                  defaultInt(optInt(args, SystemActionFields.PAGE), 1),
                  defaultInt(optInt(args, SystemActionFields.PAGE_SIZE), 20)),
              "已读取博客文章列表",
              List.of(),
              Map.of());
      case ACTION_GET -> {
        PostDetail detail = blog.getPost(ownerId, reqString(args, SystemActionFields.DOCUMENT_ID));
        yield new ToolOutcome.Succeeded<>(
            detail,
            "已读取博客文章详情：" + detail.sourceTitle(),
            List.of(new DocumentRef(detail.documentId(), detail.sourceRevision())),
            Map.of());
      }
      case ACTION_TAGS_LIST ->
          new ToolOutcome.Succeeded<>(
              blog.listTags(
                  ownerId,
                  optString(args, SystemActionFields.QUERY),
                  defaultInt(optInt(args, SystemActionFields.PAGE), 1),
                  defaultInt(optInt(args, SystemActionFields.PAGE_SIZE), 50)),
              "已读取博客标签目录",
              List.of(),
              Map.of());
      case ACTION_SHARE_LIST ->
          new ToolOutcome.Succeeded<>(
              blog.listShares(ownerId, optString(args, SystemActionFields.DOCUMENT_ID)),
              "已读取文章分享列表",
              List.of(),
              Map.of());
      default ->
          SystemActionToolSupport.submitWrite(
              approvals, call, buildWritePayload(ownerId, action, args));
    };
  }

  private SystemActionPayload buildWritePayload(
      String ownerId, String action, Map<String, Object> args) {
    return switch (action) {
      case ACTION_PUBLISH -> buildPublishPayload(ownerId, args);
      case ACTION_UNPUBLISH -> buildUnpublishPayload(ownerId, args);
      case ACTION_UPDATE_META -> buildUpdateMetaPayload(ownerId, args);
      case ACTION_SHARE_CREATE -> buildShareCreatePayload(ownerId, args);
      case ACTION_SHARE_REVOKE -> buildShareRevokePayload(ownerId, args);
      default -> throw new BusinessException(ErrorCode.INVALID_INPUT);
    };
  }

  private SystemActionPayload buildPublishPayload(String ownerId, Map<String, Object> args) {
    String documentId = reqString(args, SystemActionFields.DOCUMENT_ID);
    String title = optString(args, SystemActionFields.TITLE);
    String slug = optString(args, SystemActionFields.SLUG);
    String summary = optString(args, SystemActionFields.SUMMARY);
    List<String> tags = optStringList(args, SystemActionFields.TAGS);
    Boolean pinned = optBool(args, SystemActionFields.PINNED);
    String coverAssetId = optString(args, SystemActionFields.COVER_ASSET_ID);
    Boolean clearCover = optBool(args, SystemActionFields.CLEAR_COVER);
    List<String> downloadAssetIds = optStringList(args, SystemActionFields.DOWNLOAD_ASSET_IDS);
    Long baseRevision = optLong(args, SystemActionFields.BASE_REVISION);
    BlogSystemCommand.Publish command =
        BlogSystemCommand.Publish.builder()
            .documentId(documentId)
            .title(title)
            .slug(slug)
            .summary(summary)
            .tags(tags)
            .pinned(pinned)
            .coverAssetId(coverAssetId)
            .clearCover(clearCover)
            .downloadAssetIds(downloadAssetIds)
            .baseRevision(baseRevision)
            .build();

    PostDetail current = blog.getPost(ownerId, command.documentId());
    PostSummary post = current.post();
    String resolvedTitle =
        command.title() != null
            ? command.title()
            : (post != null && post.title() != null ? post.title() : current.sourceTitle());
    String resolvedSlug =
        command.slug() != null ? command.slug() : (post != null ? post.slug() : null);
    List<SystemActionChange> changes = new ArrayList<>();
    changes.add(
        new SystemActionChange("公开状态", post == null ? "未发布" : post.status(), "published（公开可见）"));
    changes.add(new SystemActionChange("公开标题", post == null ? null : post.title(), resolvedTitle));
    if (resolvedSlug != null) {
      changes.add(
          new SystemActionChange("公开路径 Slug", post == null ? null : post.slug(), resolvedSlug));
    }
    if (command.summary() != null) {
      changes.add(
          new SystemActionChange("摘要", post == null ? null : post.summary(), command.summary()));
    }
    if (command.tags() != null) {
      changes.add(
          new SystemActionChange(
              SystemActionFields.LABEL_PUBLIC_TAGS,
              null,
              command.tags().isEmpty()
                  ? SystemActionFields.LABEL_CLEARED
                  : String.join("、", command.tags())));
    }
    if (command.pinned() != null) {
      changes.add(new SystemActionChange("置顶", null, command.pinned() ? "是" : "否"));
    }

    SystemActionDetail detail =
        SystemActionDetail.builder()
            .domain(SystemActionDetail.DOMAIN_BLOG)
            .action(ACTION_PUBLISH)
            .title("公开发布博客文章")
            .summary("将文档「" + resolvedTitle + "」公开发布到博客（对外公开，必须人工确认）")
            .riskLevel(SystemActionDetail.RISK_HIGH)
            .requiresExplicitApproval(true)
            .targetRef(new DocumentRef(current.documentId(), current.sourceRevision()))
            .targetLabel(resolvedTitle)
            .changes(changes)
            .build();
    return new SystemActionPayload(detail, command.documentId(), command);
  }

  private SystemActionPayload buildUnpublishPayload(String ownerId, Map<String, Object> args) {
    BlogSystemCommand.Unpublish command =
        new BlogSystemCommand.Unpublish(
            optString(args, SystemActionFields.DOCUMENT_ID),
            optString(args, SystemActionFields.POST_ID),
            optLong(args, SystemActionFields.BASE_REVISION));
    String label = command.documentId() != null ? command.documentId() : command.postId();
    DocumentRef ref = null;
    if (command.documentId() != null) {
      PostDetail current = blog.getPost(ownerId, command.documentId());
      label = current.sourceTitle();
      ref = new DocumentRef(current.documentId(), current.sourceRevision());
    }
    SystemActionDetail detail =
        SystemActionDetail.builder()
            .domain(SystemActionDetail.DOMAIN_BLOG)
            .action(ACTION_UNPUBLISH)
            .title("撤回博客公开文章")
            .summary("将博客文章「" + label + "」从公开站点下线（保留草稿）")
            .riskLevel(SystemActionDetail.RISK_MEDIUM)
            .requiresExplicitApproval(false)
            .targetRef(ref)
            .targetLabel(label)
            .changes(List.of(new SystemActionChange("公开状态", "published", "withdrawn（已下线）")))
            .build();
    return new SystemActionPayload(detail, label, command);
  }

  private SystemActionPayload buildUpdateMetaPayload(String ownerId, Map<String, Object> args) {
    String documentId = reqString(args, SystemActionFields.DOCUMENT_ID);
    String title = optString(args, SystemActionFields.TITLE);
    String slug = optString(args, SystemActionFields.SLUG);
    String summary = optString(args, SystemActionFields.SUMMARY);
    List<String> tags = optStringList(args, SystemActionFields.TAGS);
    Boolean pinned = optBool(args, SystemActionFields.PINNED);
    String coverAssetId = optString(args, SystemActionFields.COVER_ASSET_ID);
    Boolean clearCover = optBool(args, SystemActionFields.CLEAR_COVER);
    List<String> downloadAssetIds = optStringList(args, SystemActionFields.DOWNLOAD_ASSET_IDS);
    Long baseRevision = optLong(args, SystemActionFields.BASE_REVISION);
    BlogSystemCommand.UpdateMeta command =
        BlogSystemCommand.UpdateMeta.builder()
            .documentId(documentId)
            .title(title)
            .slug(slug)
            .summary(summary)
            .tags(tags)
            .pinned(pinned)
            .coverAssetId(coverAssetId)
            .clearCover(clearCover)
            .downloadAssetIds(downloadAssetIds)
            .baseRevision(baseRevision)
            .build();
    PostDetail current = blog.getPost(ownerId, command.documentId());
    PostSummary post = current.post();
    List<SystemActionChange> changes = new ArrayList<>();
    if (command.title() != null) {
      changes.add(
          new SystemActionChange(
              SystemActionFields.LABEL_TITLE, post == null ? null : post.title(), command.title()));
    }
    if (command.slug() != null) {
      changes.add(
          new SystemActionChange("Slug", post == null ? null : post.slug(), command.slug()));
    }
    if (command.summary() != null) {
      changes.add(
          new SystemActionChange("摘要", post == null ? null : post.summary(), command.summary()));
    }
    if (command.tags() != null) {
      changes.add(
          new SystemActionChange(
              SystemActionFields.LABEL_PUBLIC_TAGS,
              null,
              command.tags().isEmpty()
                  ? SystemActionFields.LABEL_CLEARED
                  : String.join("、", command.tags())));
    }
    if (command.pinned() != null) {
      changes.add(new SystemActionChange("置顶", null, command.pinned() ? "是" : "否"));
    }
    if (Boolean.TRUE.equals(command.clearCover())) {
      changes.add(
          new SystemActionChange(
              "封面", post == null ? null : post.coverAssetId(), SystemActionFields.LABEL_CLEARED));
    } else if (command.coverAssetId() != null) {
      changes.add(
          new SystemActionChange(
              "封面附件", post == null ? null : post.coverAssetId(), command.coverAssetId()));
    }
    if (command.downloadAssetIds() != null) {
      changes.add(
          new SystemActionChange(
              "允许下载附件",
              null,
              command.downloadAssetIds().isEmpty()
                  ? SystemActionFields.LABEL_CLEARED
                  : String.join(", ", command.downloadAssetIds())));
    }
    SystemActionDetail detail =
        SystemActionDetail.builder()
            .domain(SystemActionDetail.DOMAIN_BLOG)
            .action(ACTION_UPDATE_META)
            .title("更新博客文章元信息")
            .summary("更新博客草稿「" + current.sourceTitle() + "」的标题、摘要或标签")
            .riskLevel(SystemActionDetail.RISK_LOW)
            .requiresExplicitApproval(false)
            .targetRef(new DocumentRef(current.documentId(), current.sourceRevision()))
            .targetLabel(current.sourceTitle())
            .changes(changes)
            .build();
    return new SystemActionPayload(detail, command.documentId(), command);
  }

  private SystemActionPayload buildShareCreatePayload(String ownerId, Map<String, Object> args) {
    String documentId = reqString(args, SystemActionFields.DOCUMENT_ID);
    Instant expiresAt = optInstant(args, SystemActionFields.EXPIRES_AT);
    Long baseRevision = optLong(args, SystemActionFields.BASE_REVISION);
    BlogSystemCommand.ShareCreate command =
        new BlogSystemCommand.ShareCreate(documentId, expiresAt, baseRevision);
    PostDetail current = blog.getPost(ownerId, command.documentId());
    SystemActionDetail detail =
        SystemActionDetail.builder()
            .domain(SystemActionDetail.DOMAIN_BLOG)
            .action(ACTION_SHARE_CREATE)
            .title("创建文章公开只读分享链接")
            .summary("为文档「" + current.sourceTitle() + "」创建对外只读分享链接（对外公开，必须人工确认）")
            .riskLevel(SystemActionDetail.RISK_HIGH)
            .requiresExplicitApproval(true)
            .targetRef(new DocumentRef(current.documentId(), current.sourceRevision()))
            .targetLabel(current.sourceTitle())
            .changes(
                List.of(
                    new SystemActionChange(
                        "有效期", null, expiresAt == null ? "永久有效" : "截止 " + expiresAt)))
            .build();
    return new SystemActionPayload(detail, command.documentId(), command);
  }

  private SystemActionPayload buildShareRevokePayload(String ownerId, Map<String, Object> args) {
    BlogSystemCommand.ShareRevoke command =
        new BlogSystemCommand.ShareRevoke(reqString(args, SystemActionFields.DOCUMENT_ID));
    PostDetail current = blog.getPost(ownerId, command.documentId());
    SystemActionDetail detail =
        SystemActionDetail.builder()
            .domain(SystemActionDetail.DOMAIN_BLOG)
            .action(ACTION_SHARE_REVOKE)
            .title("撤销文章分享链接")
            .summary("撤销文档「" + current.sourceTitle() + "」的公开只读分享链接")
            .riskLevel(SystemActionDetail.RISK_MEDIUM)
            .requiresExplicitApproval(false)
            .targetRef(new DocumentRef(current.documentId(), current.sourceRevision()))
            .targetLabel(current.sourceTitle())
            .changes(List.of(new SystemActionChange("分享状态", "已启用", "已撤销（令牌失效）")))
            .build();
    return new SystemActionPayload(detail, command.documentId(), command);
  }

  private static int defaultInt(Integer value, int fallback) {
    return value == null ? fallback : value;
  }

  private static Map<String, Object> buildFields() {
    return Map.ofEntries(
        Map.entry(SystemActionFields.DOCUMENT_ID, ToolSchemas.string()),
        Map.entry(
            SystemActionFields.POST_ID,
            ToolSchemas.described(ToolSchemas.string(), "下架时至少提供 documentId 或 postId")),
        Map.entry(SystemActionFields.QUERY, ToolSchemas.string()),
        Map.entry(
            SystemActionFields.STATUS,
            ToolSchemas.stringEnum(List.of("published", "unpublished", "withdrawn"))),
        Map.entry(SystemActionFields.TAG, ToolSchemas.described(ToolSchemas.string(), "标签 slug")),
        Map.entry(SystemActionFields.TITLE, ToolSchemas.string()),
        Map.entry(SystemActionFields.SLUG, ToolSchemas.string()),
        Map.entry(SystemActionFields.SUMMARY, ToolSchemas.string()),
        Map.entry(
            SystemActionFields.TAGS,
            ToolSchemas.described(ToolSchemas.array(ToolSchemas.string(), 20), "公开标签名")),
        Map.entry(SystemActionFields.PINNED, ToolSchemas.bool()),
        Map.entry(SystemActionFields.COVER_ASSET_ID, ToolSchemas.string()),
        Map.entry(SystemActionFields.CLEAR_COVER, ToolSchemas.bool()),
        Map.entry(
            SystemActionFields.DOWNLOAD_ASSET_IDS,
            ToolSchemas.described(ToolSchemas.array(ToolSchemas.string(), 50), "允许公开下载的附件")),
        Map.entry(
            SystemActionFields.EXPIRES_AT,
            ToolSchemas.described(ToolSchemas.string(), "UTC ISO-8601，省略表示永久有效")),
        Map.entry(SystemActionFields.BASE_REVISION, ToolSchemas.integerMin(0)),
        Map.entry(SystemActionFields.PAGE, ToolSchemas.integerRange(1, Integer.MAX_VALUE)),
        Map.entry(SystemActionFields.PAGE_SIZE, ToolSchemas.integerRange(1, 100)));
  }
}
