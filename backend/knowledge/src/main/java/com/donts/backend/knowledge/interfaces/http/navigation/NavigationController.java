package com.donts.backend.knowledge.interfaces.http.navigation;

import com.donts.backend.common.dto.ApiResponse;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.identity.api.CurrentActor;
import com.donts.backend.knowledge.api.dto.TreeNodeView;
import com.donts.backend.knowledge.application.KnowledgeViews;
import com.donts.backend.knowledge.application.navigation.NavigationService;
import com.donts.backend.knowledge.domain.tree.model.NavigationNode;
import com.donts.backend.knowledge.interfaces.http.navigation.dto.MoveDocumentRequest;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/v1/document-tree")
@RequiredArgsConstructor
public class NavigationController {
  /**
   * 页面树读取与移动的事务用例入口。
   */
  private final NavigationService navigation;

  /**
   * 服务端会话提供的可信身份，不接受请求自报归属。
   */
  private final CurrentActor actor;

  @GetMapping
  public ApiResponse<List<TreeNodeView>> list() {
    List<NavigationNode> nodes = navigation.list(actor.requireUserId());
    return ApiResponse.success(KnowledgeViews.toTreeNodes(nodes));
  }

  @PutMapping("/{id}/position")
  public ApiResponse<List<TreeNodeView>> move(
      @PathVariable String id, @RequestBody MoveDocumentRequest request) {
    String ownerId = actor.requireUserId();
    if (request == null) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    List<NavigationNode> moved =
        navigation.move(ownerId, id, request.parentId(), request.position());
    return ApiResponse.success(KnowledgeViews.toTreeNodes(moved));
  }
}
