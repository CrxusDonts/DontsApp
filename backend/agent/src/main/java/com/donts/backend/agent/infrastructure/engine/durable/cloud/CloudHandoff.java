package com.donts.backend.agent.infrastructure.engine.durable.cloud;

/** 将已提交而尚未获框架确认的业务输入交接至同一 Durable 实例。 */
@FunctionalInterface
public interface CloudHandoff {
  void flush();
}
