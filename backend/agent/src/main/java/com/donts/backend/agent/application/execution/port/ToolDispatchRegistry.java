package com.donts.backend.agent.application.execution.port;

import com.donts.backend.agent.application.execution.LoopProgressGuard;
import java.util.Set;

/**
 * 应用层统一工具调度目录只读视图端口，供执行引擎中间件识别受管工具名及共享防空转守卫。
 */
public interface ToolDispatchRegistry {
  /**
   * 返回当前已注册到统一应用层调度器的全部工具名称集合。
   *
   * @return 不可变工具名集合
   */
  Set<String> registeredNames();

  /**
   * 返回关联的防空转进展守卫。
   *
   * @return 防空转守卫实例（可为空）
   */
  LoopProgressGuard loopGuard();
}
