package com.donts.backend.knowledge.application;

import com.donts.backend.knowledge.api.dto.NavigationItemView;
import com.donts.backend.knowledge.api.dto.NavigationStateView;
import com.donts.backend.knowledge.api.dto.TreeNodeView;
import com.donts.backend.knowledge.domain.navigationstate.model.NavigationItem;
import com.donts.backend.knowledge.domain.navigationstate.model.NavigationSnapshot;
import com.donts.backend.knowledge.domain.tree.model.NavigationNode;
import java.util.List;

/**
 * 知识库公开导航与树节点视图的共享投影映射，供 HTTP 控制器与跨模块契约实现共同复用。
 */
public final class KnowledgeViews {
  private KnowledgeViews() {}

  public static List<TreeNodeView> toTreeNodes(List<NavigationNode> nodes) {
    return nodes.stream()
        .map(node -> new TreeNodeView(node.id(), node.title(), node.parentId(), node.position()))
        .toList();
  }

  public static NavigationStateView toNavigationState(NavigationSnapshot snapshot) {
    List<NavigationItemView> favorites =
        snapshot.favorites().stream().map(KnowledgeViews::toNavigationItem).toList();
    List<NavigationItemView> recent =
        snapshot.recent().stream().map(KnowledgeViews::toNavigationItem).toList();
    return new NavigationStateView(favorites, recent);
  }

  public static NavigationItemView toNavigationItem(NavigationItem item) {
    return NavigationItemView.builder()
        .id(item.id())
        .title(item.title())
        .revision(item.revision())
        .updatedAt(item.updatedAt())
        .parentId(item.parentId())
        .position(item.position())
        .visitedAt(item.visitedAt())
        .build();
  }
}
