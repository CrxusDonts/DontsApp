package com.donts.backend.agent.application.capture;

import com.donts.backend.agent.application.capture.dto.CaptureGrantView;
import com.donts.backend.agent.application.capture.port.CaptureGrantStore;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;

/**
 * 会话与设备级收集自动授权应用服务，隔离接口层与持久化存储端口。
 */
@Service
@RequiredArgsConstructor
public class CaptureGrantService {
  /** 收集授权持久化端口。 */
  private final CaptureGrantStore grants;

  /**
   * 列出当前会话在指定对话下已授出的收集权限列表。
   *
   * @param session 可信设备会话
   * @param conversationId 对话标识
   * @return 授权列表
   */
  public List<CaptureGrantView> list(SessionReference session, String conversationId) {
    return grants.list(session, conversationId);
  }

  /**
   * 幂等授予或延长当前设备在指定对话中的收集写入权限。
   *
   * @param session 可信设备会话
   * @param conversationId 对话标识
   * @param operationId 幂等操作标识
   * @param seconds 授权时长（秒）
   * @return 授权视图
   */
  public CaptureGrantView grant(
      SessionReference session, String conversationId, String operationId, Integer seconds) {
    return grants.grant(session, conversationId, operationId, seconds);
  }

  /**
   * 撤销指定的收集写入授权。
   *
   * @param session 可信设备会话
   * @param grantId 授权标识
   */
  public void revoke(SessionReference session, String grantId) {
    grants.revoke(session, grantId);
  }
}
