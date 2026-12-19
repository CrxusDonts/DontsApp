package com.donts.backend.knowledge.infrastructure.exchange.archive;

import com.donts.backend.knowledge.application.exchange.workspace.port.WorkspaceArchiveCodec;
import java.util.Map;
import org.springframework.stereotype.Component;

/**
 * 基于 {@link ZipArchives} 的工作区 ZIP 归档编解码适配器。
 */
@Component
public class ZipArchiveCodec implements WorkspaceArchiveCodec {
  @Override
  public Map<String, byte[]> read(byte[] bytes) {
    return ZipArchives.read(bytes);
  }

  @Override
  public byte[] write(Map<String, byte[]> entries) {
    return ZipArchives.write(entries);
  }
}
