package com.donts.backend.agent.application.task.cloud;

import com.donts.backend.common.error.FieldValidationException;
import java.util.Map;

/** 可向设置表单返回的字段级范围诊断。 */
public final class ExecutionSettingsValidationException extends FieldValidationException {
  /**
   * 构造执行设置范围校验异常。
   *
   * @param fields 越界字段名与可读范围说明
   */
  public ExecutionSettingsValidationException(Map<String, String> fields) {
    super("执行设置字段超出允许范围: " + String.join(", ", fields.keySet()), fields);
  }
}
