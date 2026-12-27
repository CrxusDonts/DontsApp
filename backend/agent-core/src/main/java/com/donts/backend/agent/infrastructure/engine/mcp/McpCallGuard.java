package com.donts.backend.agent.infrastructure.engine.mcp;

import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.Consumer;
import lombok.RequiredArgsConstructor;

/** 在即将写入真实连接时核对批准的调用负载，阻止 SDK 重发或替换工具和参数。 */
@RequiredArgsConstructor
public final class McpCallGuard implements Consumer<byte[]> {
  /** 授权的唯一连接。 */
  private final String connectionId;

  /** 原生工具名，大小写敏感。 */
  private final String tool;

  /** 审批时冻结的规范化输入摘要。 */
  private final String inputHash;

  /** 宿主在真正派发前记录外部请求。 */
  private final Runnable dispatched;

  /** 每次审批至多一次调用，初始化和显式目录探测不消耗它。 */
  private final AtomicBoolean sent = new AtomicBoolean();

  public static String inputHash(String connectionId, String tool, Map<?, ?> arguments) {
    return DigestUtils.sha256Hex(JsonUtils.toCanonicalJson(List.of(connectionId, tool, arguments)));
  }

  @Override
  public void accept(byte[] bytes) {
    if (bytes == null) {
      return;
    }
    Map<?, ?> message = JsonUtils.fromJson(new String(bytes, StandardCharsets.UTF_8), Map.class);
    if (!"tools/call".equals(message.get("method"))) {
      return;
    }
    if (!(message.get("params") instanceof Map<?, ?> parameters)
        || !tool.equals(parameters.get("name"))) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    Object raw = parameters.get("arguments");
    Object arguments = raw == null ? Map.of() : raw;
    if (!(arguments instanceof Map<?, ?> fields)
        || !inputHash.equals(inputHash(connectionId, tool, fields))
        || !sent.compareAndSet(false, true)) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    dispatched.run();
  }
}
