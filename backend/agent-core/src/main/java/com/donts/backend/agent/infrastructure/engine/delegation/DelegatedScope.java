package com.donts.backend.agent.infrastructure.engine.delegation;

import com.donts.backend.agent.domain.task.model.AgentToolNames;
import java.util.List;
import lombok.Getter;
import lombok.RequiredArgsConstructor;

/** 派生 Agent 可以使用的宿主只读能力上界。 */
@Getter
@RequiredArgsConstructor
public enum DelegatedScope {
  /** 仅访问当前账号知识库。 */
  KNOWLEDGE(
      List.of(AgentToolNames.SEARCH, AgentToolNames.READ_DOC, AgentToolNames.READ_REF),
      "后台并行委派 1～3 项互不依赖的只读分析、调研或草拟工作。子 Agent"
          + " 仅可读取本人知识库、收集与会话引用，无外网、执行、写入、外部连接或再委派权限。相同分工复用已有结果或在途任务。后台有可用结果时自动汇报。"),

  /** 仅访问当前对话授权的本地目录。 */
  WORKSPACE(
      List.of(AgentToolNames.LIST_FILES, AgentToolNames.READ_FILE, AgentToolNames.SEARCH_FILES),
      "后台并行委派 1～3 项互不依赖的只读分析、核对或草拟工作。子 Agent 只收到本项分工及可选"
          + " context，不继承对话。仅能读取当前已授权目录，没有目录时只用输入资料。禁止写入、命令、外部连接、记忆或再委派。相同分工复用已有结果或在途任务。后台有可用结果时自动汇报。");

  /** 只读候选集合，还需匹配父任务快照。 */
  private final List<String> allowedTools;

  /** 在父模型可见的实际授权边界。 */
  private final String description;
}
