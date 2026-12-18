package com.donts.backend.capture.interfaces.http.subscription;

import com.donts.backend.capture.application.subscription.SubscriptionCatalogService;
import com.donts.backend.capture.application.subscription.SubscriptionEntries;
import com.donts.backend.capture.application.subscription.SubscriptionExtractionService;
import com.donts.backend.capture.application.subscription.SubscriptionOpmlService;
import com.donts.backend.capture.application.subscription.SubscriptionReadBatches;
import com.donts.backend.capture.application.subscription.dto.SubscriptionViews;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionScope;
import com.donts.backend.capture.interfaces.http.subscription.dto.SubscriptionRequests;
import com.donts.backend.common.dto.ApiResponse;
import com.donts.backend.identity.api.CurrentActor;
import lombok.RequiredArgsConstructor;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

/** 私有订阅列表、刷新、阅读与收集的 HTTP 契约。 */
@RestController
@RequestMapping("/api/v1/subscriptions")
@RequiredArgsConstructor
public class SubscriptionController {
  /** 可信登录会话提供的账号。 */
  private final CurrentActor actor;

  /** 分组、订阅来源、发现与刷新管理。 */
  private final SubscriptionCatalogService catalog;

  /** 条目分页、状态和收集关联。 */
  private final SubscriptionEntries entries;

  /** 原页正文提取。 */
  private final SubscriptionExtractionService extraction;

  /** 带撤销的批量已读。 */
  private final SubscriptionReadBatches batches;

  /** OPML 导入与导出。 */
  private final SubscriptionOpmlService opml;

  @GetMapping
  public ApiResponse<SubscriptionViews.Overview> overview() {
    return ApiResponse.success(catalog.overview(actor.requireUserId()));
  }

  @PostMapping("/discover")
  public ApiResponse<SubscriptionViews.Discovery> discover(
      @RequestBody SubscriptionRequests.Discover request) {
    return ApiResponse.success(catalog.discover(actor.requireUserId(), request.url()));
  }

  @PostMapping("/sources")
  public ApiResponse<SubscriptionViews.Source> createSource(
      @RequestBody SubscriptionRequests.Create request) {
    return ApiResponse.success(
        catalog.createSource(actor.requireUserId(), request.feedUrl(), request.groupId()));
  }

  @PatchMapping("/sources/{id}")
  public ApiResponse<SubscriptionViews.Source> patchSource(
      @PathVariable("id") String id, @RequestBody SubscriptionRequests.Source request) {
    String ownerId = actor.requireUserId();
    if (request.active() != null) {
      return ApiResponse.success(catalog.setSourceActive(ownerId, id, request.active()));
    }
    if (request.hasTitle()) {
      return ApiResponse.success(catalog.renameSource(ownerId, id, request.title()));
    }
    return ApiResponse.success(catalog.moveSource(ownerId, id, request.groupId()));
  }

  @DeleteMapping("/sources/{id}")
  public ApiResponse<Void> deleteSource(@PathVariable("id") String id) {
    catalog.deleteSource(actor.requireUserId(), id);
    return ApiResponse.success(null);
  }

  @GetMapping("/opml")
  public ApiResponse<SubscriptionViews.OpmlExport> exportOpml() {
    return ApiResponse.success(opml.exportOpml(actor.requireUserId()));
  }

  @PostMapping("/opml/import")
  public ApiResponse<SubscriptionViews.OpmlImportResult> importOpml(
      @RequestBody SubscriptionRequests.OpmlImport request) {
    return ApiResponse.success(opml.importOpml(actor.requireUserId(), request.opmlXml()));
  }

  @PostMapping("/groups")
  public ApiResponse<SubscriptionViews.Group> createGroup(
      @RequestBody SubscriptionRequests.Group request) {
    return ApiResponse.success(catalog.createGroup(actor.requireUserId(), request.name()));
  }

  @PatchMapping("/groups/{id}")
  public ApiResponse<SubscriptionViews.Group> renameGroup(
      @PathVariable("id") String id, @RequestBody SubscriptionRequests.Group request) {
    return ApiResponse.success(catalog.renameGroup(actor.requireUserId(), id, request.name()));
  }

  @DeleteMapping("/groups/{id}")
  public ApiResponse<Void> deleteGroup(@PathVariable("id") String id) {
    catalog.deleteGroup(actor.requireUserId(), id);
    return ApiResponse.success(null);
  }

  @PostMapping("/refresh")
  public ApiResponse<SubscriptionViews.Count> refresh(
      @RequestBody(required = false) SubscriptionRequests.Refresh request) {
    String sourceId = request == null ? null : request.sourceId();
    return ApiResponse.success(catalog.requestRefresh(actor.requireUserId(), sourceId));
  }

  @GetMapping("/entries")
  public ApiResponse<SubscriptionViews.Page> list(
      @RequestParam(name = "view", defaultValue = "unread") String view,
      @RequestParam(name = "sourceId", required = false) String sourceId,
      @RequestParam(name = "groupId", required = false) String groupId,
      @RequestParam(name = "archived", defaultValue = "false") boolean archived,
      @RequestParam(name = "q", required = false) String q,
      @RequestParam(name = "cursor", required = false) String cursor,
      @RequestParam(name = "limit", defaultValue = "30") int limit) {
    SubscriptionScope scope = new SubscriptionScope(view, sourceId, groupId, archived, q);
    return ApiResponse.success(entries.list(actor.requireUserId(), scope, cursor, limit));
  }

  @GetMapping("/entries/{id}")
  public ApiResponse<SubscriptionViews.Detail> get(@PathVariable("id") String id) {
    return ApiResponse.success(entries.get(actor.requireUserId(), id));
  }

  @PatchMapping("/entries/{id}")
  public ApiResponse<SubscriptionViews.Entry> patchEntry(
      @PathVariable("id") String id, @RequestBody SubscriptionRequests.State request) {
    return ApiResponse.success(
        entries.patchState(actor.requireUserId(), id, request.read(), request.starred()));
  }

  @PostMapping("/entries/{id}/extract")
  public ApiResponse<SubscriptionViews.Detail> extract(@PathVariable("id") String id) {
    return ApiResponse.success(extraction.extract(actor.requireUserId(), id));
  }

  @PostMapping("/entries/{id}/save")
  public ApiResponse<SubscriptionViews.Saved> save(
      @PathVariable("id") String id, @RequestBody SubscriptionRequests.Save request) {
    return ApiResponse.success(
        entries.save(
            actor.requireUserId(),
            id,
            request.version(),
            request.contentSource(),
            request.excerpt()));
  }

  @PostMapping("/read-batches")
  public ApiResponse<SubscriptionViews.Batch> previewBatch(
      @RequestBody SubscriptionRequests.Batch request) {
    SubscriptionScope scope =
        new SubscriptionScope(
            request.view(),
            request.sourceId(),
            request.groupId(),
            Boolean.TRUE.equals(request.archived()),
            request.q());
    return ApiResponse.success(batches.preview(actor.requireUserId(), scope));
  }

  @PostMapping("/read-batches/{id}/apply")
  public ApiResponse<SubscriptionViews.Count> applyBatch(@PathVariable("id") String id) {
    return ApiResponse.success(batches.apply(actor.requireUserId(), id));
  }

  @PostMapping("/read-batches/{id}/undo")
  public ApiResponse<SubscriptionViews.Count> undoBatch(@PathVariable("id") String id) {
    return ApiResponse.success(batches.undo(actor.requireUserId(), id));
  }
}
