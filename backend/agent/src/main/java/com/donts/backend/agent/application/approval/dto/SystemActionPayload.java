package com.donts.backend.agent.application.approval.dto;

import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import com.fasterxml.jackson.annotation.JsonCreator;
import com.fasterxml.jackson.annotation.JsonProperty;
import java.util.LinkedHashMap;
import java.util.Map;
import org.apache.commons.lang3.StringUtils;

/**
 * 冻结落库的系统操作提案完整载荷：同时固化审阅卡片详情与执行器需要的强类型多态命令。
 *
 * @param detail   面向用户审阅的结构化系统操作详情
 * @param targetId 目标资源标识或创建操作占位标识，可为空
 * @param command  冻结的强类型多态领域写操作命令（构造与反序列化阶段已完成校验）
 */
public record SystemActionPayload(
    SystemActionDetail detail, String targetId, SystemActionCommand command) {
  public SystemActionPayload {
    if (detail == null || command == null) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    if (!detail.domain().equals(command.domain()) || !detail.action().equals(command.action())) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    targetId = StringUtils.isBlank(targetId) ? null : targetId.strip();
  }

  /**
   * 兼容强类型 {@code command} 与历史落库 {@code parameters} 两种 JSON 线格式的反序列化入口。
   */
  @JsonCreator(mode = JsonCreator.Mode.PROPERTIES)
  static SystemActionPayload fromJson(
      @JsonProperty("detail") SystemActionDetail detail,
      @JsonProperty("targetId") String targetId,
      @JsonProperty("command") SystemActionCommand command,
      @JsonProperty("parameters") Map<String, Object> legacyParameters) {
    if (detail == null) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    if (command != null && legacyParameters != null) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    SystemActionCommand resolved =
        command != null ? command : decodeLegacyParameters(detail, legacyParameters);
    return new SystemActionPayload(detail, targetId, resolved);
  }

  /**
   * 从持久化 JSON 解码并校验系统操作提案载荷，任何格式或字段非法均映射为 {@link ErrorCode#INVALID_INPUT}。
   */
  public static SystemActionPayload parseJson(String json) {
    if (StringUtils.isBlank(json)) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    try {
      SystemActionPayload payload = JsonUtils.fromJson(json, SystemActionPayload.class);
      if (payload == null) {
        throw new BusinessException(ErrorCode.INVALID_INPUT);
      }
      return payload;
    } catch (BusinessException error) {
      throw error;
    } catch (RuntimeException error) {
      if (error.getCause() instanceof BusinessException business) {
        throw business;
      }
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
  }

  private static SystemActionCommand decodeLegacyParameters(
      SystemActionDetail detail, Map<String, Object> legacyParameters) {
    if (legacyParameters == null) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    Map<String, Object> typed = new LinkedHashMap<>(legacyParameters);
    typed.put(SystemActionCommand.TYPE_PROPERTY, detail.domain() + "." + detail.action());
    try {
      SystemActionCommand decoded =
          JsonUtils.fromJson(JsonUtils.toJson(typed), SystemActionCommand.class);
      if (decoded == null) {
        throw new BusinessException(ErrorCode.INVALID_INPUT);
      }
      return decoded;
    } catch (BusinessException error) {
      throw error;
    } catch (RuntimeException error) {
      if (error.getCause() instanceof BusinessException business) {
        throw business;
      }
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
  }
}
