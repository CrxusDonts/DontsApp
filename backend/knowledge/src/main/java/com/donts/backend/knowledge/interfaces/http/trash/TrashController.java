package com.donts.backend.knowledge.interfaces.http.trash;

import com.donts.backend.common.dto.ApiResponse;
import com.donts.backend.common.dto.PageResult;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.identity.api.CurrentActor;
import com.donts.backend.knowledge.application.trash.TrashService;
import com.donts.backend.knowledge.domain.document.model.Document;
import com.donts.backend.knowledge.domain.trash.model.TrashSummary;
import com.donts.backend.knowledge.interfaces.http.trash.dto.TrashRevisionRequest;
import jakarta.servlet.http.HttpServletResponse;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpHeaders;
import org.springframework.web.bind.annotation.*;

@RestController
@RequiredArgsConstructor
public class TrashController {
  /**
   * 单篇软删除、回收站列表与恢复的业务流程。
   */
  private final TrashService trash;

  /**
   * 当前可信会话身份，不接受客户端自报账号。
   */
  private final CurrentActor actor;

  @PostMapping("/api/v1/documents/{id}/trash")
  public ApiResponse<Document> trash(
      @PathVariable String id, @RequestBody TrashRevisionRequest request) {
    String ownerId = actor.requireUserId();
    if (request == null) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    return ApiResponse.success(trash.trash(ownerId, id, request.baseRevision()));
  }

  @GetMapping("/api/v1/trash")
  public ApiResponse<PageResult<TrashSummary>> list(
      @RequestParam(defaultValue = "1") int page, @RequestParam(defaultValue = "20") int pageSize) {
    return ApiResponse.success(trash.page(actor.requireUserId(), page, pageSize));
  }

  @PostMapping("/api/v1/trash/{id}/restore")
  public ApiResponse<Document> restore(
      @PathVariable String id, @RequestBody TrashRevisionRequest request) {
    String ownerId = actor.requireUserId();
    if (request == null) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    return ApiResponse.success(trash.restore(ownerId, id, request.baseRevision()));
  }

  /**
   * 永久删除本人回收站中的单篇文档及其知识库关联数据。
   *
   * @param id 已移入回收站的文档标识
   * @param response HTTP 响应，用于设置 no-store 缓存头
   * @return 空数据的统一成功响应
   */
  @DeleteMapping("/api/v1/trash/{id}")
  public ApiResponse<Void> deletePermanently(
      @PathVariable String id, HttpServletResponse response) {
    response.setHeader(HttpHeaders.CACHE_CONTROL, "no-store");
    trash.deletePermanently(actor.requireUserId(), id);
    return ApiResponse.success(null);
  }
}
