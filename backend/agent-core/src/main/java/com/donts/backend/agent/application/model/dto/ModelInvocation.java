package com.donts.backend.agent.application.model.dto;

import com.fasterxml.jackson.annotation.JsonSubTypes;
import com.fasterxml.jackson.annotation.JsonTypeInfo;
import java.util.List;
import java.util.Map;
import lombok.Builder;

/**
 * 一次推理所需的最小输入。服务端按当前会话查找配置，不接受调用地址、请求头、模型密钥或账号标识。
 * @param profileId 账号目录中的模型
 * @param version 发送或恢复时绑定的不可变配置
 * @param limits 本轮已预留的输出上限和剩余时间
 * @param messages Runtime 选取的模型上下文
 * @param tools 本次可见的工具声明，执行权留在发起端
 */
public record ModelInvocation(
    String profileId, String version, Limits limits, List<Message> messages, List<Tool> tools) {

  /** 只能收紧服务端配置的限制。
   * @param maxOutputTokens 本次输出上限
   * @param timeoutMillis 剩余请求时限
   * @param reasoningEffort 本次推理强度
   * @param parallelToolCalls 是否允许模型在一次生成中提出多个调用
   */
  public record Limits(
      int maxOutputTokens, long timeoutMillis, String reasoningEffort, Boolean parallelToolCalls) {}

  /** 单条模型消息。不传本机执行记录、审批和目录授权。
   * @param role 消息角色
   * @param name 发言者名称
   * @param content 有序消息片段
   */
  public record Message(String role, String name, List<Block> content) {}

  /** 只接受文字、模型思考片段和函数调用及其文本结果。
   * 不能通过模型请求要求服务器读取任意 URL、文件或执行工具。
   */
  @JsonTypeInfo(use = JsonTypeInfo.Id.NAME, property = "kind")
  @JsonSubTypes({
    @JsonSubTypes.Type(value = Text.class, name = "text"),
    @JsonSubTypes.Type(value = Thought.class, name = "thought"),
    @JsonSubTypes.Type(value = Call.class, name = "call"),
    @JsonSubTypes.Type(value = Result.class, name = "result")
  })
  public sealed interface Block permits Text, Thought, Call, Result {}

  /** 显式文本。
   * @param text 消息内容
   */
  public record Text(String text) implements Block {}

  /** 模型返回的摘要和同一配置下的回放凭据。
   * @param text 可见思考摘要
   * @param encrypted 同源的加密内容
   */
  public record Thought(String text, String encrypted) implements Block {
    @Override
    public String toString() {
      return "Thought[redacted]";
    }
  }

  /** 模型提出的函数调用或流式参数片段。
   * @param id 调用编号
   * @param name 工具名
   * @param input 结构化参数
   * @param fragment 还未合并的流式参数
   * @param signature 该调用的原生思考签名
   * @param malformed 上游标记的参数错误
   */
  @Builder
  public record Call(
      String id,
      String name,
      Map<String, Object> input,
      String fragment,
      String signature,
      Boolean malformed)
      implements Block {
    @Override
    public String toString() {
      return "Call[redacted]";
    }

    public static class CallBuilder {
      @Override
      public String toString() {
        return "CallBuilder[redacted]";
      }
    }
  }

  /** 工具执行回执中允许提供给模型的部分。
   * @param id 调用编号
   * @param name 工具名
   * @param output 模型可见的文本
   * @param state 工具状态
   */
  public record Result(String id, String name, List<String> output, String state)
      implements Block {}

  /** 只传声明，服务端不会装载这些工具。
   * @param name 工具名
   * @param description 模型可见说明
   * @param parameters 参数模式
   * @param strict 是否严格校验
   */
  public record Tool(
      String name, String description, Map<String, Object> parameters, Boolean strict) {}

  @Override
  public String toString() {
    return "ModelInvocation[redacted]";
  }
}
