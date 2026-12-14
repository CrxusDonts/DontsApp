package com.donts.backend.capture.infrastructure.web;

import com.donts.backend.capture.domain.snapshot.model.SnapshotFailure;
import java.io.IOException;
import java.net.InetAddress;
import java.net.URI;
import java.time.Instant;
import java.util.Arrays;
import java.util.List;
import java.util.Objects;

/**
 * 固定解析地址单跳执行 HTTP/HTTPS 请求的底层传输抽象，禁止隐式跟随重定向。
 */
public interface WebTransport {
  /**
   * 仅向预先校验并钉住的公网 IP 集合发起单跳 GET 请求。
   *
   * @param uri       当前跳的目标地址
   * @param addresses 已校验的全部公开解析 IP 列表
   * @param deadline  全链路硬性截止时刻
   * @param spec      响应头与字节预算约束
   * @return HTTP 单跳响应摘要与有界正文
   * @throws IOException     底层传输或流读取异常
   * @throws SnapshotFailure 策略或内容校验失败
   */
  Response send(URI uri, List<InetAddress> addresses, Instant deadline, FetchSpec spec)
      throws IOException, SnapshotFailure;

  /** 订阅预览允许网页和源，常规刷新只接受源，按需提取只接受网页。 */
  enum Content {
    HTML,
    IMAGE,
    DISCOVERY,
    FEED,
    ARTICLE;

    boolean subscription() {
      return this == DISCOVERY || this == FEED || this == ARTICLE;
    }
  }

  /**
   * 单次抓取请求约束。
   *
   * @param acceptHeader        请求 Accept 头
   * @param maxBytes            最大允许读取的正文字节数
   * @param content             本次抓取允许的响应类型
   * @param authorizationHeader 可选代理鉴权头值（{@code Bearer <token>}，仅代理跳使用）
   * @param ifNoneMatch         可选条件请求头 If-None-Match
   * @param ifModifiedSince     可选条件请求头 If-Modified-Since
   */
  record FetchSpec(
      String acceptHeader,
      int maxBytes,
      Content content,
      String authorizationHeader,
      String ifNoneMatch,
      String ifModifiedSince) {
    /** 构造不含代理鉴权头与条件请求头的直连抓取约束。 */
    public FetchSpec(String acceptHeader, int maxBytes, Content content) {
      this(acceptHeader, maxBytes, content, null, null, null);
    }

    /** 构造不含条件请求头的抓取约束。 */
    public FetchSpec(
        String acceptHeader, int maxBytes, Content content, String authorizationHeader) {
      this(acceptHeader, maxBytes, content, authorizationHeader, null, null);
    }

    @Override
    public String toString() {
      return "FetchSpec[acceptHeader="
          + acceptHeader
          + ", maxBytes="
          + maxBytes
          + ", content="
          + content
          + ", hasAuth="
          + (authorizationHeader != null && !authorizationHeader.isBlank())
          + "]";
    }
  }

  /**
   * 单跳 HTTP 响应，防御性拷贝正文字节。
   *
   * @param status       HTTP 状态码
   * @param contentType  响应 Content-Type 头（可能为空）
   * @param location     重定向 Location 头（可能为空）
   * @param body         有界响应体字节
   * @param finalUrl     由出站代理回传的最终地址，仅用于订阅
   * @param etag         响应 ETag 头（可能为空）
   * @param lastModified 响应 Last-Modified 头（可能为空）
   */
  record Response(
      int status,
      String contentType,
      String location,
      byte[] body,
      String finalUrl,
      String etag,
      String lastModified) {
    public Response(int status, String contentType, String location, byte[] body) {
      this(status, contentType, location, body, null, null, null);
    }

    public Response(int status, String contentType, String location, byte[] body, String finalUrl) {
      this(status, contentType, location, body, finalUrl, null, null);
    }

    public Response {
      body = body == null ? new byte[0] : body.clone();
    }

    @Override
    public byte[] body() {
      return body.clone();
    }

    @Override
    public boolean equals(Object value) {
      if (this == value) {
        return true;
      }
      if (value == null || getClass() != value.getClass()) {
        return false;
      }
      Response other = (Response) value;
      return status == other.status
          && Objects.equals(contentType, other.contentType)
          && Objects.equals(location, other.location)
          && Objects.equals(finalUrl, other.finalUrl)
          && Objects.equals(etag, other.etag)
          && Objects.equals(lastModified, other.lastModified)
          && Arrays.equals(body, other.body);
    }

    @Override
    public int hashCode() {
      return 31 * Objects.hash(status, contentType, location, finalUrl, etag, lastModified)
          + Arrays.hashCode(body);
    }

    @Override
    public String toString() {
      return "Response[status="
          + status
          + ", contentType="
          + contentType
          + ", byteLength="
          + body.length
          + "]";
    }
  }
}
