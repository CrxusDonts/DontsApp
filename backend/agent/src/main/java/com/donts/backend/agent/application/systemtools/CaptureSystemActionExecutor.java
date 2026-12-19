package com.donts.backend.agent.application.systemtools;

import com.donts.backend.agent.application.approval.dto.CaptureSystemCommand;
import com.donts.backend.agent.application.approval.dto.OperationReceipt;
import com.donts.backend.agent.application.approval.dto.SystemActionDetail;
import com.donts.backend.agent.application.approval.dto.SystemActionPayload;
import com.donts.backend.agent.application.approval.port.SystemActionExecutor;
import com.donts.backend.capture.api.CaptureManageApi;
import com.donts.backend.capture.api.dto.CaptureDetail;
import com.donts.backend.capture.api.dto.CreateCaptureCommand;
import com.donts.backend.capture.api.dto.PromoteCaptureCommand;
import com.donts.backend.capture.api.dto.PromotedDocument;
import com.donts.backend.capture.api.dto.UpdateCaptureCommand;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 收集箱领域的 {@code system_action} 提案执行器（仅执行冻结的可逆写操作）。 */
@Component
@RequiredArgsConstructor
public class CaptureSystemActionExecutor implements SystemActionExecutor {
  /** 收集箱跨模块管理公开接口。 */
  private final CaptureManageApi captures;

  @Override
  public String domain() {
    return SystemActionDetail.DOMAIN_CAPTURE;
  }

  @Override
  public OperationReceipt execute(String ownerId, String proposalId, SystemActionPayload payload) {
    if (!(payload.command() instanceof CaptureSystemCommand command)) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    return switch (command) {
      case CaptureSystemCommand.Create create -> {
        CreateCaptureCommand apiCommand =
            CreateCaptureCommand.builder()
                .clientOperationId(proposalId)
                .rawText(create.rawText())
                .sourceUrl(create.sourceUrl())
                .title(create.title())
                .entry(create.entry())
                .tags(create.tags())
                .assetIds(create.assetIds())
                .build();
        CaptureDetail saved = captures.create(ownerId, apiCommand);
        yield SystemActionToolSupport.receipt(saved.id(), proposalId, saved.revision(), saved);
      }
      case CaptureSystemCommand.Update update -> {
        UpdateCaptureCommand apiCommand =
            UpdateCaptureCommand.builder()
                .clearTitle(Boolean.TRUE.equals(update.clearTitle()))
                .title(update.title())
                .pinned(update.pinned())
                .archived(update.archived())
                .baseRevision(update.baseRevision())
                .build();
        CaptureDetail saved = captures.update(ownerId, update.captureId(), apiCommand);
        yield SystemActionToolSupport.receipt(saved.id(), proposalId, saved.revision(), saved);
      }
      case CaptureSystemCommand.AddEntry addEntry -> {
        CaptureDetail saved = captures.addEntry(ownerId, addEntry.captureId(), addEntry.body());
        yield SystemActionToolSupport.receipt(saved.id(), proposalId, saved.revision(), saved);
      }
      case CaptureSystemCommand.UpdateEntry updateEntry -> {
        CaptureDetail saved =
            captures.updateEntry(
                ownerId, updateEntry.captureId(), updateEntry.entryId(), updateEntry.body());
        yield SystemActionToolSupport.receipt(saved.id(), proposalId, saved.revision(), saved);
      }
      case CaptureSystemCommand.DeleteEntry deleteEntry -> {
        CaptureDetail saved =
            captures.deleteEntry(ownerId, deleteEntry.captureId(), deleteEntry.entryId());
        yield SystemActionToolSupport.receipt(saved.id(), proposalId, saved.revision(), saved);
      }
      case CaptureSystemCommand.AddTag addTag -> {
        CaptureDetail saved = captures.addTag(ownerId, addTag.captureId(), addTag.tagName());
        yield SystemActionToolSupport.receipt(saved.id(), proposalId, saved.revision(), saved);
      }
      case CaptureSystemCommand.RemoveTag removeTag -> {
        CaptureDetail saved =
            captures.removeTag(ownerId, removeTag.captureId(), removeTag.tagName());
        yield SystemActionToolSupport.receipt(saved.id(), proposalId, saved.revision(), saved);
      }
      case CaptureSystemCommand.Trash trash -> {
        CaptureDetail saved = captures.trash(ownerId, trash.captureId());
        yield SystemActionToolSupport.receipt(saved.id(), proposalId, saved.revision(), saved);
      }
      case CaptureSystemCommand.Restore restore -> {
        CaptureDetail saved = captures.restore(ownerId, restore.captureId());
        yield SystemActionToolSupport.receipt(saved.id(), proposalId, saved.revision(), saved);
      }
      case CaptureSystemCommand.Promote promote -> {
        PromoteCaptureCommand apiCommand =
            PromoteCaptureCommand.builder()
                .clientOperationId(proposalId)
                .title(promote.title())
                .parentId(promote.parentId())
                .position(promote.position())
                .build();
        PromotedDocument promoted = captures.promote(ownerId, promote.captureId(), apiCommand);
        yield SystemActionToolSupport.receipt(promoted.documentId(), proposalId, 1L, promoted);
      }
      case CaptureSystemCommand.RefreshSnapshot refresh -> {
        CaptureDetail saved = captures.refreshSnapshot(ownerId, refresh.captureId());
        yield SystemActionToolSupport.receipt(saved.id(), proposalId, saved.revision(), saved);
      }
    };
  }
}
