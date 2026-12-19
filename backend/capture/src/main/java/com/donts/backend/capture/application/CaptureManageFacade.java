package com.donts.backend.capture.application;

import com.donts.backend.capture.api.CaptureManageApi;
import com.donts.backend.capture.api.dto.CaptureCreateResult;
import com.donts.backend.capture.api.dto.CaptureDetail;
import com.donts.backend.capture.api.dto.CaptureListPageView;
import com.donts.backend.capture.api.dto.CaptureStatsSummary;
import com.donts.backend.capture.api.dto.CaptureTagCountItem;
import com.donts.backend.capture.api.dto.CreateCaptureCommand;
import com.donts.backend.capture.api.dto.ListCapturesQuery;
import com.donts.backend.capture.api.dto.PromoteCaptureCommand;
import com.donts.backend.capture.api.dto.PromotedDocument;
import com.donts.backend.capture.api.dto.UpdateCaptureCommand;
import com.donts.backend.capture.application.snapshot.CaptureSnapshotService;
import com.donts.backend.capture.domain.model.CaptureCreationInput;
import com.donts.backend.capture.domain.model.CaptureKind;
import com.donts.backend.capture.domain.model.CaptureListQuery;
import com.donts.backend.capture.domain.model.CapturePatch;
import com.donts.backend.capture.domain.model.CaptureViewType;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.util.List;
import java.util.UUID;
import lombok.RequiredArgsConstructor;
import org.apache.commons.lang3.StringUtils;
import org.springframework.stereotype.Service;

/**
 * 收集箱跨模块管理公共契约实现，复用既有查询、命令与快照服务，不暴露物理删除能力。
 */
@Service
@RequiredArgsConstructor
public class CaptureManageFacade implements CaptureManageApi {
  /**
   * 列表查询缺省单页条数，与 HTTP 控制器保持一致。
   */
  private static final int DEFAULT_LIST_LIMIT = 24;

  /**
   * 收集命令服务。
   */
  private final CaptureCommandService commands;

  /**
   * 收集查询服务。
   */
  private final CaptureQueryService queries;

  /**
   * 网页快照按需刷新服务。
   */
  private final CaptureSnapshotService snapshots;

  @Override
  public CaptureListPageView list(String ownerId, ListCapturesQuery query) {
    String owner = requireOwner(ownerId);
    ListCapturesQuery effective = query == null ? ListCapturesQuery.builder().build() : query;
    CaptureViewType viewType = CaptureViewType.fromCode(effective.view());
    CaptureKind kindFilter =
        StringUtils.isBlank(effective.kind())
            ? null
            : CaptureKind.fromCode(effective.kind().strip());
    int limit = effective.limit() == null ? DEFAULT_LIST_LIMIT : effective.limit();
    CaptureListQuery domainQuery =
        new CaptureListQuery(
            viewType, kindFilter, effective.tag(), effective.query(), effective.cursor(), limit);
    return queries.list(owner, domainQuery);
  }

  @Override
  public CaptureStatsSummary stats(String ownerId) {
    return queries.stats(requireOwner(ownerId));
  }

  @Override
  public CaptureDetail get(String ownerId, String captureId) {
    return queries.get(requireOwner(ownerId), captureId);
  }

  @Override
  public List<CaptureTagCountItem> listTags(String ownerId) {
    return queries.listTags(requireOwner(ownerId)).items();
  }

  @Override
  public CaptureDetail create(String ownerId, CreateCaptureCommand command) {
    String owner = requireOwner(ownerId);
    if (command == null) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    String operationId =
        StringUtils.isBlank(command.clientOperationId())
            ? UUID.randomUUID().toString()
            : command.clientOperationId();
    CaptureCreationInput input =
        CaptureCreationInput.builder()
            .clientOperationId(operationId)
            .rawText(command.rawText())
            .sourceUrl(command.sourceUrl())
            .title(command.title())
            .entry(command.entry())
            .tags(command.tags())
            .assetIds(command.assetIds())
            .clientSnapshot(null)
            .build();
    CaptureCreateResult created = commands.create(owner, input);
    return created.capture();
  }

  @Override
  public CaptureDetail update(String ownerId, String captureId, UpdateCaptureCommand command) {
    String owner = requireOwner(ownerId);
    if (command == null) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    if (command.clearTitle() && command.title() != null) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    boolean titleProvided = command.clearTitle() || command.title() != null;
    String nextTitle = command.clearTitle() ? null : command.title();
    CapturePatch patch =
        new CapturePatch(
            titleProvided, nextTitle, command.pinned(), command.archived(), command.baseRevision());
    return commands.patch(owner, captureId, patch);
  }

  @Override
  public CaptureDetail addEntry(String ownerId, String captureId, String body) {
    return commands.addEntry(requireOwner(ownerId), captureId, body);
  }

  @Override
  public CaptureDetail updateEntry(String ownerId, String captureId, String entryId, String body) {
    return commands.updateEntry(requireOwner(ownerId), captureId, entryId, body);
  }

  @Override
  public CaptureDetail deleteEntry(String ownerId, String captureId, String entryId) {
    return commands.deleteEntry(requireOwner(ownerId), captureId, entryId);
  }

  @Override
  public CaptureDetail addTag(String ownerId, String captureId, String tagName) {
    return commands.addTag(requireOwner(ownerId), captureId, tagName);
  }

  @Override
  public CaptureDetail removeTag(String ownerId, String captureId, String tagName) {
    return commands.removeTag(requireOwner(ownerId), captureId, tagName);
  }

  @Override
  public CaptureDetail trash(String ownerId, String captureId) {
    return commands.trash(requireOwner(ownerId), captureId);
  }

  @Override
  public CaptureDetail restore(String ownerId, String captureId) {
    return commands.restore(requireOwner(ownerId), captureId);
  }

  @Override
  public PromotedDocument promote(String ownerId, String captureId, PromoteCaptureCommand command) {
    String owner = requireOwner(ownerId);
    String opId = command == null ? null : command.clientOperationId();
    String title = command == null ? null : command.title();
    String parentId = command == null ? null : command.parentId();
    Integer position = command == null ? null : command.position();
    return commands.promoteToDocument(owner, captureId, opId, title, parentId, position);
  }

  @Override
  public CaptureDetail refreshSnapshot(String ownerId, String captureId) {
    return snapshots.refreshSnapshot(requireOwner(ownerId), captureId);
  }

  private static String requireOwner(String ownerId) {
    if (StringUtils.isBlank(ownerId)) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    return ownerId;
  }
}
