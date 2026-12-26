package com.donts.backend.agent.application.capability;

import com.donts.backend.agent.application.content.artifact.dto.ArtifactKind;
import com.donts.backend.agent.application.task.dto.CapabilitySnapshot;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.domain.task.model.ApprovalMode;
import com.donts.backend.agent.domain.task.model.ReadOnlyPolicy;
import java.util.Collections;
import java.util.HashSet;
import java.util.Set;

/** 根据 产品工具分组与服务能力校验任务冻结的工具和审批集合。 */
public final class TaskToolCatalog {
  /** 引擎可实现的全部非沙箱工具，由领域分组派生。 */
  public static final Set<String> NON_SANDBOX_TOOLS =
      AgentToolNames.union(
          AgentToolNames.CORE_NAMES,
          AgentToolNames.union(
              AgentToolNames.DIAGRAM_RENDER_NAMES,
              AgentToolNames.union(
                  AgentToolNames.WEB_NAMES,
                  AgentToolNames.union(
                      AgentToolNames.MCP_NAMES,
                      Set.of(
                          AgentToolNames.LOAD_SKILL,
                          AgentToolNames.MEMORY,
                          AgentToolNames.SHOW_INTERACTIVE)))));

  /** 所有允许派发的 固定原语工具。 */
  private static final Set<String> ALL_TOOLS =
      AgentToolNames.union(NON_SANDBOX_TOOLS, AgentToolNames.SANDBOX_NAMES);

  /** 只存在于桌面的原生操作均须逐次确认。 */
  private static final Set<String> LOCAL_CHANGES =
      Set.of(
          AgentToolNames.WRITE_FILE,
          AgentToolNames.EDIT_FILE,
          AgentToolNames.EXECUTE,
          AgentToolNames.MCP_CALL,
          AgentToolNames.MEMORY);

  /** 本机从已授权范围内读取的操作集合。 */
  public static final Set<String> LOCAL_READS =
      Set.of(
          AgentToolNames.DELEGATE_TASKS,
          AgentToolNames.SEARCH_FILES,
          AgentToolNames.LIST_FILES,
          AgentToolNames.READ_FILE,
          AgentToolNames.LOAD_SKILL,
          AgentToolNames.TOOL_SEARCH,
          AgentToolNames.SHOW_INTERACTIVE);

  /** 本机登记工具的上限，不从远端沙箱授权派生。 */
  private static final Set<String> LOCAL_TOOLS = AgentToolNames.union(LOCAL_CHANGES, LOCAL_READS);

  private TaskToolCatalog() {}

  public static Set<String> desktopApprovals(Set<String> names) {
    Set<String> confirms = new HashSet<>(LOCAL_CHANGES);
    confirms.retainAll(names);
    return Set.copyOf(confirms);
  }

  /** 云端的任务级只读会移除所有委派。本机文件权限单独由精确工具集合控制。 */
  public static boolean desktopQueryOnly(Set<String> names) {
    return !names.contains(AgentToolNames.DELEGATE_TASKS) && LOCAL_READS.containsAll(names);
  }

  /** 本机入口独立校验，不能根据模型或客户端提交的工具名选择宿主。 */
  public static Set<String> desktop(CapabilitySnapshot snapshot) {
    Set<String> names = snapshot.toolNames();
    Set<String> confirms = desktopApprovals(names);
    if (snapshot.readOnly() != desktopQueryOnly(names)
        || snapshot.sandboxEnabled()
        || !LOCAL_TOOLS.containsAll(names)
        || ((names.contains(AgentToolNames.MCP_CALL)
                || names.contains(AgentToolNames.SHOW_INTERACTIVE)
                || names.contains(AgentToolNames.MEMORY))
            && !names.contains(AgentToolNames.TOOL_SEARCH))
        || !snapshot.askToolNames().equals(confirms)
        || snapshot.approvalMode() != ApprovalMode.DEFAULT
        || !snapshot.artifactKinds().isEmpty()
        || !snapshot.mcpScopes().isEmpty()
        || snapshot.documentDraft() != null
        || !snapshot.executionInputs().deliveries().isEmpty()
        || !snapshot.inputOutputs().isEmpty()
        || !snapshot.executionInputs().inputAssetIds().isEmpty()
        || names.contains(AgentToolNames.LOAD_SKILL) != !snapshot.skills().isEmpty()) {
      throw new IllegalStateException("Invalid desktop tool catalog");
    }
    return names;
  }

  /**
   * 未在平台 目录注册的协议名不能进入框架派发。
   *
   * @param name 工具协议名
   * @return 属于平台注册原语返回 true
   */
  public static boolean allows(String name) {
    return name != null && (LOCAL_TOOLS.contains(name) || ALL_TOOLS.contains(name));
  }

  /**
   * 校验冻结能力快照中的工具名集合、审批集合与条件分组完整性。
   *
   * @param snapshot 准入时冻结的能力快照
   * @return 校验通过的工具名集合
   */
  public static Set<String> expected(CapabilitySnapshot snapshot) {
    Set<String> names = snapshot.toolNames();
    boolean hasSkills = !snapshot.skills().isEmpty();
    boolean mcpValid =
        completeGroup(names, AgentToolNames.MCP_NAMES)
            && (snapshot.mcpScopes().isEmpty() || names.containsAll(AgentToolNames.MCP_NAMES));
    Set<String> mandatory =
        snapshot.readOnly()
            ? ReadOnlyPolicy.restrict(AgentToolNames.MANDATORY_CORE_NAMES)
            : AgentToolNames.MANDATORY_CORE_NAMES;
    Set<String> approvals = snapshot.readOnly() ? Set.of() : AgentToolNames.approvalsFor(names);
    if (!ALL_TOOLS.containsAll(names)
        || !names.containsAll(mandatory)
        || !approvals.equals(snapshot.askToolNames())
        || !completeGroup(names, AgentToolNames.WEB_NAMES)
        || !mcpValid
        || !ArtifactKind.CODES.containsAll(snapshot.artifactKinds())
        || !matchesCapability(
            names, AgentToolNames.DIAGRAM_RENDER_NAMES, !snapshot.artifactKinds().isEmpty())
        || !matchesCapability(names, AgentToolNames.SANDBOX_NAMES, snapshot.sandboxEnabled())
        || names.contains(AgentToolNames.LOAD_SKILL) != hasSkills) {
      throw new IllegalStateException("Invalid task tool catalog");
    }
    return names;
  }

  private static boolean matchesCapability(Set<String> names, Set<String> group, boolean enabled) {
    return enabled ? names.containsAll(group) : Collections.disjoint(names, group);
  }

  private static boolean completeGroup(Set<String> names, Set<String> group) {
    return Collections.disjoint(names, group) || names.containsAll(group);
  }
}
