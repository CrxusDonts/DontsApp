package com.donts.backend.agent.local;

import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.io.PrintStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.util.Map;
import java.util.function.Consumer;
import java.util.function.Function;

/** 私有标准管道入口。绝不监听端口，也不从命令行、环境变量或本机后端设置读取模型凭据。 */
public final class LocalMain {
  /** 单帧 UTF-16 码元上限，包括 JSON 转义。 */
  private static final int FRAME_LIMIT = 512 * 1024;

  private LocalMain() {}

  public static void main(String[] args) {
    PrintStream protocol = System.out;
    // 第三方日志可能带请求体，不允许进入协议或 Flutter 诊断日志。
    PrintStream ignored = new PrintStream(OutputStream.nullOutputStream());
    System.setOut(ignored);
    System.setErr(ignored);
    boolean app = args.length == 3 && "--mac-app".equals(args[0]);
    int offset = app ? 1 : 0;
    if (args.length != offset + 2 || !"--data-dir".equals(args[offset])) {
      System.exit(64);
    }
    try {
      serve(
          Path.of(args[offset + 1]),
          System.in,
          protocol,
          channel -> new LocalEngine(channel::factory),
          app);
    } catch (IOException | RuntimeException failure) {
      System.exit(74);
    }
  }

  static void serve(
      Path directory,
      InputStream input,
      PrintStream protocol,
      Function<LocalModelChannel, LocalEngine> engines,
      boolean app)
      throws IOException {
    Consumer<Map<String, Object>> output =
        message -> {
          String encoded = JsonUtils.toJson(message);
          byte[] data = (encoded + "\n").getBytes(StandardCharsets.UTF_8);
          synchronized (protocol) {
            protocol.writeBytes(data);
            protocol.flush();
          }
        };
    try (LocalStore store = new SqliteConversations(directory);
        LocalModelChannel channel = new LocalModelChannel(output);
        LocalHost host =
            new LocalHost(store, engines.apply(channel), output, new LocalMemory(store), app);
        BufferedReader reader =
            new BufferedReader(new InputStreamReader(input, StandardCharsets.UTF_8))) {
      String line;
      while ((line = frame(reader)) != null) {
        dispatch(host, channel, output, line);
      }
    }
  }

  private static String frame(BufferedReader reader) throws IOException {
    StringBuilder line = new StringBuilder();
    int next;
    while ((next = reader.read()) != -1) {
      if (next == '\n') {
        return line.toString();
      }
      if (line.length() == FRAME_LIMIT) {
        throw new IOException("IPC frame too large");
      }
      line.append((char) next);
    }
    return null;
  }

  private static void dispatch(
      LocalHost host,
      LocalModelChannel channel,
      Consumer<Map<String, Object>> output,
      String line) {
    String id = "";
    try {
      Packet packet = JsonUtils.fromJson(line, Packet.class);
      if (packet == null
          || packet.id() == null
          || packet.id().isBlank()
          || packet.id().length() > 80
          || packet.method() == null
          || packet.params() == null) {
        throw new LocalFailure(LocalFailure.INVALID);
      }
      id = packet.id();
      if ("modelFrame".equals(packet.method())) {
        channel.receive(packet.params());
      } else {
        host.handle(id, packet.method(), packet.params());
      }
    } catch (RuntimeException failure) {
      String code =
          switch (failure) {
            case LocalFailure known -> known.getMessage();
            case BusinessException business
                when business.getCode() == ErrorCode.OPERATION_CONFLICT ->
                ErrorCode.OPERATION_CONFLICT.getCode();
            default -> LocalFailure.INVALID;
          };
      output.accept(Map.of("id", id, "error", LocalFailure.error(code)));
    }
  }

  /**
   * @param id 客户端分配的响应关联号
   * @param method 版本化本地协议操作
   * @param params 各操作独立校验的请求参数
   */
  private record Packet(String id, String method, Map<String, Object> params) {
    @Override
    public String toString() {
      return "Packet[redacted]";
    }
  }
}
