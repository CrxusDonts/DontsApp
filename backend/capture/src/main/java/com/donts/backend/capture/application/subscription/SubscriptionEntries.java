package com.donts.backend.capture.application.subscription;

import com.donts.backend.capture.application.CaptureCommandService;
import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Detail;
import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Entry;
import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Page;
import com.donts.backend.capture.application.subscription.dto.SubscriptionViews.Saved;
import com.donts.backend.capture.application.subscription.model.SubscriptionMaterial;
import com.donts.backend.capture.application.subscription.port.SubscriptionEntryStore;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionContent;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionCursor;
import com.donts.backend.capture.application.subscription.port.model.SubscriptionScope;
import com.donts.backend.capture.domain.model.CaptureValidation;
import com.donts.backend.capture.domain.repository.CaptureRepository;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.validation.UuidValidator;
import java.util.List;
import java.util.Objects;
import java.util.UUID;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;

/** 条目的稳定翻页、跨端状态、提取结果与收集事务。 */
@Service
@RequiredArgsConstructor
public class SubscriptionEntries {
  /** 公开列表支持的最大单页大小。 */
  private static final int MAX_PAGE_SIZE = 50;

  /** 条目和已关联卡片状态。 */
  private final SubscriptionEntryStore entries;

  /** 范围归属与订阅账号锁。 */
  private final SubscriptionOwnership ownership;

  /** 卡片账号锁，使并发收集共享同一事务边界。 */
  private final CaptureRepository captures;

  /** 使用服务端快照路径创建卡片并记录回执。 */
  private final CaptureCommandService captureCommands;

  @Transactional(readOnly = true, isolation = Isolation.REPEATABLE_READ)
  public Page list(String ownerId, SubscriptionScope scope, String cursor, int limit) {
    if (limit < 1 || limit > MAX_PAGE_SIZE) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    ownership.requireScope(ownerId, scope);
    String scopeKey = SubscriptionCursor.scopeKey(ownerId, scope);
    SubscriptionCursor position = SubscriptionCursor.decode(cursor, scopeKey);
    List<Entry> fetched = entries.list(ownerId, scope, position, limit + 1);
    if (fetched.size() <= limit) {
      return new Page(fetched, null);
    }
    List<Entry> page = List.copyOf(fetched.subList(0, limit));
    Entry last = page.getLast();
    SubscriptionCursor next =
        new SubscriptionCursor(scopeKey, last.sortAt(), last.feedPriority(), last.id());
    return new Page(page, next.encode());
  }

  @Transactional(readOnly = true, isolation = Isolation.REPEATABLE_READ)
  public Detail get(String ownerId, String id) {
    String entryId = UuidValidator.requireCanonical(id);
    Entry entry = requireEntry(ownerId, entryId);
    SubscriptionContent content = entries.findContent(ownerId, entryId);
    return toDetail(entry, content);
  }

  @Transactional
  public Entry patchState(String ownerId, String id, Boolean read, Boolean starred) {
    String entryId = UuidValidator.requireCanonical(id);
    if (read == null && starred == null) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    ownership.lock(ownerId);
    if (entries.patchState(ownerId, entryId, read, starred) == 0) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
    return requireEntry(ownerId, entryId);
  }

  @Transactional
  public Detail applyExtraction(String ownerId, String id, String url, String markdown) {
    String entryId = UuidValidator.requireCanonical(id);
    SubscriptionContent content = lockContent(ownerId, entryId);
    Entry entry = requireEntry(ownerId, entryId);
    if (!Objects.equals(url, entry.url())) {
      throw new BusinessException(ErrorCode.REVISION_CONFLICT);
    }
    if (content.extractedMarkdown() != null) {
      return toDetail(entry, content);
    }
    String version = UUID.randomUUID().toString();
    entries.storeExtraction(ownerId, entryId, version, markdown);
    return new Detail(entry, version, content.contentKind(), content.markdown(), markdown);
  }

  @Transactional
  public Saved save(
      String ownerId, String id, String version, String contentSource, String excerpt) {
    String entryId = UuidValidator.requireCanonical(id);
    String validVersion = UuidValidator.requireCanonical(version);
    if (!"feed".equals(contentSource) && !"extracted".equals(contentSource)) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    if (excerpt != null) {
      CaptureValidation.requiredBody(excerpt, CaptureValidation.MAX_RAW_TEXT_CODE_POINTS);
    }
    // 使用现有收集账号锁，再锁定版本。创建卡片和关联在同一提交中生效。
    if (!captures.lockOwner(ownerId)) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
    SubscriptionContent content = lockContent(ownerId, entryId);
    Entry entry = requireEntry(ownerId, entryId);
    if (entry.captureId() != null) {
      return new Saved(entry.captureId(), entry.captureTrashed());
    }
    if (!content.version().equals(validVersion)) {
      throw new BusinessException(ErrorCode.REVISION_CONFLICT);
    }
    SubscriptionMaterial material =
        SubscriptionMaterial.builder()
            .title(entry.title())
            .sourceTitle(entry.sourceTitle())
            .author(entry.author())
            .url(entry.url())
            .contentKind(content.contentKind())
            .markdown(content.markdown())
            .extractedMarkdown(content.extractedMarkdown())
            .contentSource(contentSource)
            .excerpt(excerpt)
            .build();
    String captureId = captureCommands.collectSubscription(ownerId, material);
    entries.associateCapture(ownerId, entryId, captureId);
    return new Saved(captureId, false);
  }

  private Entry requireEntry(String ownerId, String id) {
    Entry entry = entries.find(ownerId, id);
    if (entry == null) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
    return entry;
  }

  private SubscriptionContent lockContent(String ownerId, String id) {
    SubscriptionContent content = entries.lockContent(ownerId, id);
    if (content == null) {
      throw new BusinessException(ErrorCode.NOT_FOUND);
    }
    return content;
  }

  private static Detail toDetail(Entry entry, SubscriptionContent content) {
    return new Detail(
        entry,
        content.version(),
        content.contentKind(),
        content.markdown(),
        content.extractedMarkdown());
  }
}
