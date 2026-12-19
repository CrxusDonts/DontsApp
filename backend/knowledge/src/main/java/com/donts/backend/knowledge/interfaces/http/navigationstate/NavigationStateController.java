package com.donts.backend.knowledge.interfaces.http.navigationstate;

import com.donts.backend.common.dto.ApiResponse;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.identity.api.CurrentActor;
import com.donts.backend.knowledge.api.dto.FavoriteStateView;
import com.donts.backend.knowledge.api.dto.NavigationStateView;
import com.donts.backend.knowledge.application.KnowledgeViews;
import com.donts.backend.knowledge.application.navigationstate.NavigationStateService;
import com.donts.backend.knowledge.domain.navigationstate.model.NavigationSnapshot;
import com.donts.backend.knowledge.interfaces.http.navigationstate.dto.FavoriteRequest;
import com.donts.backend.knowledge.interfaces.http.navigationstate.dto.VisitReceipt;
import java.time.Instant;
import lombok.RequiredArgsConstructor;
import org.springframework.web.bind.annotation.*;

@RestController
@RequiredArgsConstructor
public class NavigationStateController {
  /**
   * 收藏和最近访问的事务用例。
   */
  private final NavigationStateService navigation;

  /**
   * 会话中的可信账号，不接收请求自报的归属。
   */
  private final CurrentActor actor;

  @GetMapping("/api/v1/navigation")
  public ApiResponse<NavigationStateView> list() {
    NavigationSnapshot snapshot = navigation.list(actor.requireUserId());
    return ApiResponse.success(KnowledgeViews.toNavigationState(snapshot));
  }

  @PutMapping("/api/v1/documents/{id}/favorite")
  public ApiResponse<FavoriteStateView> favorite(
      @PathVariable String id, @RequestBody FavoriteRequest request) {
    String ownerId = actor.requireUserId();
    if (request == null) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    navigation.favorite(ownerId, id, request.favorite());
    return ApiResponse.success(new FavoriteStateView(id, request.favorite()));
  }

  @PostMapping("/api/v1/documents/{id}/visit")
  public ApiResponse<VisitReceipt> visit(@PathVariable String id) {
    Instant visitedAt = navigation.visit(actor.requireUserId(), id);
    return ApiResponse.success(new VisitReceipt(id, visitedAt));
  }
}
