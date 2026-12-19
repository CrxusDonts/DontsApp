package com.donts.backend.capture.application;

import com.donts.backend.capture.api.CaptureAiEnricher;
import com.donts.backend.capture.api.dto.CaptureAssetItem;
import com.donts.backend.capture.api.dto.CaptureCardSummary;
import com.donts.backend.capture.api.dto.CaptureDetail;
import com.donts.backend.capture.api.dto.CaptureEnrichmentSummary;
import com.donts.backend.capture.api.dto.CaptureEntryItem;
import com.donts.backend.capture.api.dto.CaptureSnapshotDetail;
import com.donts.backend.capture.api.dto.CaptureSnapshotSummary;
import com.donts.backend.capture.api.dto.CaptureTagItem;
import com.donts.backend.capture.domain.enrichment.model.CaptureEnrichment;
import com.donts.backend.capture.domain.enrichment.model.EnrichmentStatus;
import com.donts.backend.capture.domain.model.Capture;
import com.donts.backend.capture.domain.model.CaptureAsset;
import com.donts.backend.capture.domain.model.CaptureEntry;
import com.donts.backend.capture.domain.model.CaptureEntrySummary;
import com.donts.backend.capture.domain.model.CaptureTag;
import com.donts.backend.capture.domain.model.CaptureWithEntries;
import com.donts.backend.capture.domain.snapshot.model.CaptureSnapshot;
import java.util.List;
import org.apache.commons.lang3.StringUtils;
import org.springframework.stereotype.Component;

/**
 * 将收集领域聚合与独立快照/AI理解状态组装为对外公开视图 DTO。
 */
@Component
public class CaptureViewAssembler {
  public CaptureCardSummary toCardView(
      Capture capture,
      CaptureSnapshot snapshot,
      CaptureEnrichment enrichment,
      CaptureEntrySummary entrySummary) {
    CaptureEntry latest = entrySummary.latest();
    CaptureEntryItem latestView = latest == null ? null : toEntryView(latest);
    List<CaptureAssetItem> assetViews =
        capture.assets().stream().map(CaptureViewAssembler::toAssetView).toList();
    List<CaptureTagItem> tagViews =
        capture.tags().stream().map(CaptureViewAssembler::toTagView).toList();
    CaptureSnapshotSummary snapshotSummary = toSnapshotSummary(snapshot);
    CaptureEnrichmentSummary enrichmentView = toEnrichmentView(enrichment);
    String displayTitle = capture.displayTitle(snapshot == null ? null : snapshot.title());
    return CaptureCardSummary.builder()
        .id(capture.id())
        .kind(capture.kind().getCode())
        .rawText(capture.rawText())
        .sourceUrl(capture.sourceUrl())
        .sourceHostname(capture.sourceHostname())
        .title(capture.title())
        .displayTitle(displayTitle)
        .pinned(capture.pinned())
        .archived(capture.archived())
        .revision(capture.revision())
        .assets(assetViews)
        .tags(tagViews)
        .snapshot(snapshotSummary)
        .enrichment(enrichmentView)
        .entryCount(entrySummary.count())
        .latestEntry(latestView)
        .trashedAt(capture.trashedAt())
        .createdAt(capture.createdAt())
        .updatedAt(capture.updatedAt())
        .build();
  }

  public CaptureDetail toDetailView(
      CaptureWithEntries detail, CaptureSnapshot snapshot, CaptureEnrichment enrichment) {
    Capture capture = detail.capture();
    List<CaptureAssetItem> assetViews =
        capture.assets().stream().map(CaptureViewAssembler::toAssetView).toList();
    List<CaptureTagItem> tagViews =
        capture.tags().stream().map(CaptureViewAssembler::toTagView).toList();
    List<CaptureEntryItem> entryViews =
        detail.entries().stream().map(CaptureViewAssembler::toEntryView).toList();
    CaptureSnapshotDetail snapshotDetail = toSnapshotDetail(snapshot);
    CaptureEnrichmentSummary enrichmentView = toEnrichmentView(enrichment);
    String displayTitle = capture.displayTitle(snapshot == null ? null : snapshot.title());
    return CaptureDetail.builder()
        .id(capture.id())
        .kind(capture.kind().getCode())
        .rawText(capture.rawText())
        .sourceUrl(capture.sourceUrl())
        .sourceHostname(capture.sourceHostname())
        .title(capture.title())
        .displayTitle(displayTitle)
        .pinned(capture.pinned())
        .archived(capture.archived())
        .revision(capture.revision())
        .assets(assetViews)
        .tags(tagViews)
        .snapshot(snapshotDetail)
        .enrichment(enrichmentView)
        .entryCount(entryViews.size())
        .entries(entryViews)
        .trashedAt(capture.trashedAt())
        .createdAt(capture.createdAt())
        .updatedAt(capture.updatedAt())
        .build();
  }

  private static CaptureAssetItem toAssetView(CaptureAsset asset) {
    return new CaptureAssetItem(asset.assetId(), asset.position(), asset.width(), asset.height());
  }

  private static CaptureTagItem toTagView(CaptureTag tag) {
    return new CaptureTagItem(tag.name(), tag.origin().getCode());
  }

  private static CaptureEntryItem toEntryView(CaptureEntry entry) {
    return new CaptureEntryItem(entry.id(), entry.body(), entry.createdAt(), entry.updatedAt());
  }

  private static CaptureSnapshotSummary toSnapshotSummary(CaptureSnapshot snapshot) {
    if (snapshot == null) {
      return null;
    }
    return CaptureSnapshotSummary.builder()
        .status(snapshot.status().getCode())
        .origin(snapshot.origin().getCode())
        .title(snapshot.title())
        .description(snapshot.description())
        .siteName(snapshot.siteName())
        .author(snapshot.author())
        .coverAssetId(snapshot.coverAssetId())
        .coverWidth(snapshot.coverWidth())
        .coverHeight(snapshot.coverHeight())
        .hasReadableContent(snapshot.hasReadableContent())
        .errorCode(snapshot.errorCode())
        .fetchedAt(snapshot.fetchedAt())
        .build();
  }

  private static CaptureSnapshotDetail toSnapshotDetail(CaptureSnapshot snapshot) {
    if (snapshot == null) {
      return null;
    }
    return CaptureSnapshotDetail.builder()
        .status(snapshot.status().getCode())
        .origin(snapshot.origin().getCode())
        .title(snapshot.title())
        .description(snapshot.description())
        .siteName(snapshot.siteName())
        .author(snapshot.author())
        .coverAssetId(snapshot.coverAssetId())
        .coverWidth(snapshot.coverWidth())
        .coverHeight(snapshot.coverHeight())
        .readableMarkdown(snapshot.readableMarkdown())
        .hasReadableContent(snapshot.hasReadableContent())
        .errorCode(snapshot.errorCode())
        .fetchedAt(snapshot.fetchedAt())
        .build();
  }

  private static CaptureEnrichmentSummary toEnrichmentView(CaptureEnrichment enrichment) {
    if (enrichment == null) {
      return null;
    }
    if (enrichment.status() != EnrichmentStatus.READY) {
      return CaptureEnrichmentSummary.builder()
          .status(enrichment.status().getCode())
          .errorCode(enrichment.errorCode())
          .enrichedAt(enrichment.enrichedAt())
          .build();
    }
    String summary = StringUtils.stripToNull(enrichment.summary());
    String imageCaption = StringUtils.stripToNull(enrichment.imageCaption());
    if (summary == null && imageCaption == null) {
      return CaptureEnrichmentSummary.builder()
          .status(EnrichmentStatus.SKIPPED.getCode())
          .errorCode(CaptureAiEnricher.TAGS_ONLY)
          .enrichedAt(enrichment.enrichedAt())
          .build();
    }
    return CaptureEnrichmentSummary.builder()
        .status(enrichment.status().getCode())
        .summary(summary)
        .imageCaption(imageCaption)
        .modelName(enrichment.modelName())
        .basis(enrichment.basis())
        .errorCode(enrichment.errorCode())
        .enrichedAt(enrichment.enrichedAt())
        .build();
  }
}
