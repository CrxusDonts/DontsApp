package com.donts.backend.agent.application.skill.port;

import com.donts.backend.agent.application.skill.dto.FrozenSkill;
import java.util.List;
import java.util.Optional;

/**
 * 任务运行期冻结技能内容读取与文件清单查询端口，隔离执行引擎与技能管理服务实现。
 */
public interface SkillRuntimePort {
  /**
   * 按冻结技能快照与安全相对路径读取文本文件内容。
   *
   * @param ownerId 可信账号标识
   * @param frozen 任务冻结技能摘要
   * @param relativePath 技能包内相对文件路径
   * @return UTF-8 文本内容，不存在时为空
   */
  Optional<String> readRuntimeFile(String ownerId, FrozenSkill frozen, String relativePath);

  /**
   * 列出冻结技能包含的相对文件路径清单（{@code SKILL.md} 置前）。
   *
   * @param ownerId 可信账号标识
   * @param frozen 任务冻结技能摘要
   * @return 文件路径清单
   */
  List<String> listRuntimeFiles(String ownerId, FrozenSkill frozen);
}
