package com.donts.backend.agent.infrastructure.engine.delegation;

import com.donts.backend.agent.application.execution.tool.ToolSchemas;
import com.donts.backend.agent.domain.task.delegation.DelegatedAssignment;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import java.util.List;
import java.util.Map;
import java.util.Set;
import lombok.AccessLevel;
import lombok.NoArgsConstructor;

/**
 * 委派子任务的输入解码与 JSON Schema 定义。
 */
@NoArgsConstructor(access = AccessLevel.PRIVATE)
final class DelegatedAssignmentCodec {
  /**
   * 父模型传入的子任务数组字段名。
   */
  static final String ASSIGNMENTS = "assignments";

  /**
   * 单项分工的独立目标字段名。
   */
  static final String GOAL = "goal";

  /**
   * 用户和父模型显式传递的背景材料字段名。
   */
  static final String CONTEXT = "context";

  /**
   * 子 Agent 可选角色短标签字段名。
   */
  static final String ROLE = "role";

  /**
   * 允许传入分工对象的键集合。
   */
  private static final Set<String> ASSIGNMENT_KEYS = Set.of(GOAL, CONTEXT, ROLE);

  /**
   * 构造 {@code delegate_tasks} 工具的严格 JSON Schema。
   *
   * @return 委派工具入参 Schema 映射
   */
  static Map<String, Object> buildInputSchema() {
    Map<String, Object> item =
        ToolSchemas.object(
            Map.of(
                GOAL,
                ToolSchemas.described(
                    ToolSchemas.stringRange(1, DelegatedAssignment.MAX_GOAL), "独立目标和期望回传的依据或草稿"),
                ROLE,
                ToolSchemas.described(
                    ToolSchemas.stringRange(1, DelegatedAssignment.MAX_ROLE),
                    "可选子 Agent 角色短标签（如 知识调研、协议对照、内容审阅）"),
                CONTEXT,
                ToolSchemas.described(
                    ToolSchemas.stringMax(DelegatedAssignment.MAX_CONTEXT), "为完成该目标所需的背景材料")),
            List.of(GOAL));
    return ToolSchemas.object(
        Map.of(ASSIGNMENTS, ToolSchemas.arrayRange(item, 1, DelegatedAssignment.MAX_BATCH)),
        List.of(ASSIGNMENTS));
  }

  /**
   * 校验并解码父模型传入的委派任务数组。
   *
   * @param input 原始工具入参映射
   * @return 规范化后的委派分工列表
   */
  static List<DelegatedAssignment> decode(Map<String, Object> input) {
    if (input == null
        || !input.keySet().equals(Set.of(ASSIGNMENTS))
        || !(input.get(ASSIGNMENTS) instanceof List<?> items)
        || items.isEmpty()
        || items.size() > DelegatedAssignment.MAX_BATCH) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    return items.stream().map(DelegatedAssignmentCodec::decodeAssignment).toList();
  }

  private static DelegatedAssignment decodeAssignment(Object item) {
    if (!(item instanceof Map<?, ?> map)
        || !ASSIGNMENT_KEYS.containsAll(map.keySet())
        || !(map.get(GOAL) instanceof String goal)
        || (map.get(CONTEXT) != null && !(map.get(CONTEXT) instanceof String))
        || (map.get(ROLE) != null && !(map.get(ROLE) instanceof String))) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    return new DelegatedAssignment(goal, (String) map.get(CONTEXT), (String) map.get(ROLE));
  }
}
