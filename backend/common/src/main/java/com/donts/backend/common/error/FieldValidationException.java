package com.donts.backend.common.error;

import java.util.Map;

/**
 * 携带字段级校验说明的客户端输入异常，由统一错误拦截器映射为 400 invalid_input 响应。
 */
public class FieldValidationException extends RuntimeException {
  /** 各校验失败字段及其可读错误说明。 */
  private final Map<String, String> fields;

  /**
   * 构造字段校验异常。
   *
   * @param fields 字段名到错误说明的映射
   */
  public FieldValidationException(Map<String, String> fields) {
    this("请求参数校验失败", fields);
  }

  /**
   * 构造带自定义消息的字段校验异常。
   *
   * @param message 异常描述文本
   * @param fields 字段名到错误说明的映射
   */
  protected FieldValidationException(String message, Map<String, String> fields) {
    super(message);
    this.fields = fields == null ? Map.of() : Map.copyOf(fields);
  }

  /**
   * 返回不可变的字段错误明细映射。
   *
   * @return 字段错误说明
   */
  public Map<String, String> fields() {
    return fields;
  }
}
