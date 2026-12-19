package com.donts.backend.common.net;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.Objects;
import java.util.function.Supplier;
import lombok.AccessLevel;
import lombok.NoArgsConstructor;
import org.apache.hc.client5.http.config.RequestConfig;
import org.apache.hc.client5.http.impl.DefaultSchemePortResolver;
import org.apache.hc.client5.http.impl.classic.CloseableHttpClient;
import org.apache.hc.client5.http.impl.classic.HttpClientBuilder;
import org.apache.hc.client5.http.impl.classic.HttpClients;
import org.apache.hc.client5.http.impl.io.PoolingHttpClientConnectionManager;
import org.apache.hc.client5.http.impl.routing.DefaultRoutePlanner;
import org.apache.hc.core5.util.Timeout;

/**
 * 跨模块共享的 Apache HttpClient 5 安全配置与有界读取辅助（禁重定向、禁认证、禁代理、强制大小上限）。
 */
@NoArgsConstructor(access = AccessLevel.PRIVATE)
public final class PinnedHttpClientSupport {
  /** 流式读取响应体时单次缓冲区大小（8 KiB）。 */
  private static final int READ_CHUNK_SIZE = 8192;

  /**
   * 构造受控出站请求的 {@link RequestConfig}：禁用重定向、认证与协议升级，并绑定超时预算。
   *
   * @param connectTimeout TCP 与连接池等待超时
   * @param responseTimeout 响应读取超时
   * @param disableCompression 是否禁用自动解压
   * @param hardCancellation 是否启用硬取消以立即中断底层 socket
   * @return 不可变请求配置
   */
  public static RequestConfig buildHardenedRequestConfig(
      Timeout connectTimeout,
      Timeout responseTimeout,
      boolean disableCompression,
      boolean hardCancellation) {
    Objects.requireNonNull(connectTimeout, "connectTimeout");
    Objects.requireNonNull(responseTimeout, "responseTimeout");
    RequestConfig.Builder builder =
        RequestConfig.custom()
            .setAuthenticationEnabled(false)
            .setRedirectsEnabled(false)
            .setProtocolUpgradeEnabled(false)
            .setConnectTimeout(connectTimeout)
            .setConnectionRequestTimeout(connectTimeout)
            .setResponseTimeout(responseTimeout);
    if (disableCompression) {
      builder.setContentCompressionEnabled(false);
    }
    if (hardCancellation) {
      builder.setHardCancellationEnabled(true);
    }
    return builder.build();
  }

  /**
   * 构造基于 DNS 钉住连接池的受控 {@link CloseableHttpClient}：禁用系统代理、自动重定向、Cookie 与重试。
   *
   * @param manager 已配置 DNS 钉住与 {@code Proxy.NO_PROXY} 的连接管理器
   * @param requestConfig 配套请求超时与禁用策略配置
   * @param disableCompression 是否禁用透明响应解压
   * @param disableConnectionState 是否禁用连接状态追踪
   * @return 受控同步 HTTP 客户端
   */
  public static CloseableHttpClient buildHardenedClient(
      PoolingHttpClientConnectionManager manager,
      RequestConfig requestConfig,
      boolean disableCompression,
      boolean disableConnectionState) {
    Objects.requireNonNull(manager, "manager");
    Objects.requireNonNull(requestConfig, "requestConfig");
    HttpClientBuilder builder =
        HttpClients.custom()
            .setConnectionManager(manager)
            .setDefaultRequestConfig(requestConfig)
            .setProxySelector(PinnedHttpConnections.NO_PROXY_SELECTOR)
            .setRoutePlanner(new DefaultRoutePlanner(DefaultSchemePortResolver.INSTANCE))
            .disableAutomaticRetries()
            .disableRedirectHandling()
            .disableCookieManagement()
            .disableAuthCaching();
    if (disableCompression) {
      builder.disableContentCompression();
    }
    if (disableConnectionState) {
      builder.disableConnectionState();
    }
    return builder.build();
  }

  /**
   * 在指定字节硬上限内读取输入流并自动关闭；超限时立即抛出调用方提供的业务或传输异常。
   *
   * @param input 响应或解压输入流（为 {@code null} 时返回空字节数组）
   * @param maxBytes 允许读取的最大字节数
   * @param onTooLarge 超出字节上限时构造异常的工厂
   * @return 完整字节数组
   * @throws IOException 读取底层流失败
   */
  public static byte[] readBoundedBytes(
      InputStream input, int maxBytes, Supplier<? extends RuntimeException> onTooLarge)
      throws IOException {
    Objects.requireNonNull(onTooLarge, "onTooLarge");
    if (input == null) {
      return new byte[0];
    }
    try (InputStream stream = input) {
      ByteArrayOutputStream buffer = new ByteArrayOutputStream();
      byte[] chunk = new byte[READ_CHUNK_SIZE];
      int total = 0;
      int read;
      while ((read = stream.read(chunk)) != -1) {
        total += read;
        if (total > maxBytes) {
          throw onTooLarge.get();
        }
        buffer.write(chunk, 0, read);
      }
      return buffer.toByteArray();
    }
  }
}
