package com.donts.backend.agent.application.approval.dto;

import com.donts.backend.agent.domain.mcp.authorization.McpBusinessResource;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import org.apache.commons.lang3.StringUtils;

/**
 * 仅供用户阅读的连接访问申请。建议资源是模型提示，批准范围由用户通过专门操作确认。
 *
 * @param service 连接类型提示
 * @param reason 本任务请求连接的原因
 * @param suggestedResource 供用户核对的建议资源
 */
public record McpAccessDetail(String service, String reason, String suggestedResource) {
  /** 连接服务标识上限。 */
  public static final int SERVICE_LIMIT = 80;

  /** 审批用途上限。 */
  public static final int REASON_LIMIT = 400;

  /** 先得到可供确认的内容，再向审批存储提交，避免把存储失败误报为模型入参错误。 */
  public McpAccessDetail {
    if (StringUtils.isBlank(service)
        || service.length() > SERVICE_LIMIT
        || service.indexOf(0) >= 0
        || StringUtils.isBlank(reason)
        || reason.length() > REASON_LIMIT
        || reason.indexOf(0) >= 0) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    service = service.strip();
    reason = reason.strip();
    suggestedResource =
        StringUtils.isBlank(suggestedResource)
            ? null
            : McpBusinessResource.normalize(service, suggestedResource);
  }
}
