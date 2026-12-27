package com.donts.backend.agent.local.workspace;

import com.donts.backend.agent.application.execution.tool.ToolSchemas;
import com.donts.backend.agent.local.workspace.WorkspaceTools.CommandMode;
import java.util.List;
import java.util.Map;
import lombok.Getter;
import lombok.RequiredArgsConstructor;

/** 每条 Shell 命令只能选择一种权限。审批与签名客户端共用该选择，模型不能指定工具安装路径。 */
@Getter
@RequiredArgsConstructor
public enum ShellAccess {
  /** 常规项目权限，也是固定探针唯一使用的权限。 */
  STANDARD(0, null),
  /** 项目与 Git 历史只读。 */
  GIT(1, null),
  /** 项目可写，额外读取已签名的 JDK 工具和必要运行库。 */
  JAVA(2, "java"),
  /** 项目可写，额外读取 Node.js 可执行文件。 */
  NODE(3, "node");

  /** 与包内客户端约定的固定管道值，不依赖枚举顺序。 */
  private final int code;

  /** 仅申请额外工具链时写入审批和历史。 */
  private final String runtime;

  /** 申请只读 Git 访问的工具参数。 */
  private static final String GIT_READ = "git_read";

  /** 选择额外工具链的工具参数。 */
  private static final String RUNTIME = "runtime";

  static void addOptions(Map<String, Object> fields) {
    fields.put(GIT_READ, ToolSchemas.bool());
    fields.put(
        RUNTIME,
        ToolSchemas.described(
            ToolSchemas.stringEnum(List.of(JAVA.runtime, NODE.runtime)),
            "仅本次使用 java、javac 或 node 时设置，不能与 git_read=true 同用。"));
  }

  static ShellAccess parse(CommandMode mode, Map<String, Object> args) {
    if (args.containsKey(GIT_READ)
        && (mode != CommandMode.APP_SHELL || !(args.get(GIT_READ) instanceof Boolean))) {
      throw new IllegalArgumentException("只有应用内 Shell 支持布尔值 git_read。");
    }
    boolean gitRead = Boolean.TRUE.equals(args.get(GIT_READ));
    if (!args.containsKey(RUNTIME)) {
      return gitRead ? GIT : STANDARD;
    }
    if (mode != CommandMode.APP_SHELL || gitRead) {
      throw new IllegalArgumentException("只有应用内 Shell 支持 runtime，不能与只读 Git 权限同用。");
    }
    Object value = args.get(RUNTIME);
    if (JAVA.runtime.equals(value)) {
      return JAVA;
    }
    if (NODE.runtime.equals(value)) {
      return NODE;
    }
    throw new IllegalArgumentException("runtime 只能指定 java 或 node。");
  }
}
