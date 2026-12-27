package com.donts.backend.application.activity;

import static org.assertj.core.api.Assertions.assertThat;

import com.donts.backend.agent.infrastructure.persistence.activity.AgentActivityMapper;
import com.donts.backend.capture.infrastructure.persistence.activity.CaptureActivityMapper;
import com.donts.backend.knowledge.infrastructure.persistence.activity.KnowledgeActivityMapper;
import java.time.Instant;
import java.util.HashMap;
import java.util.Map;
import org.apache.ibatis.session.Configuration;
import org.junit.jupiter.api.Test;

/** 验证各业务模块的工作区活动 Mapper 直接查询各自基表且不依赖已移除的数据库视图。 */
class WorkspaceActivityMapperSqlTest {
  private static final Instant START = Instant.parse("2026-12-01T00:00:00Z");
  private static final Instant END = Instant.parse("2026-12-08T00:00:00Z");

  @Test
  void bindsAllActivityQueriesDirectlyAgainstModuleBaseTablesWithoutViews() {
    Configuration cfg = new Configuration();
    cfg.setMapUnderscoreToCamelCase(true);
    cfg.addMapper(KnowledgeActivityMapper.class);
    cfg.addMapper(CaptureActivityMapper.class);
    cfg.addMapper(AgentActivityMapper.class);

    Map<String, Object> rangeParams = new HashMap<>();
    rangeParams.put("owner", "owner-1");
    rangeParams.put("start", START);
    rangeParams.put("end", END);
    rangeParams.put("zone", "Asia/Shanghai");

    String knowledgeCountsSql =
        cfg.getMappedStatement(KnowledgeActivityMapper.class.getName() + ".counts")
            .getBoundSql(rangeParams)
            .getSql();
    assertBaseTablesOnly(knowledgeCountsSql);
    assertThat(knowledgeCountsSql)
        .contains("knowledge_document_versions", "knowledge_documents", "GROUP BY GROUPING SETS");

    String captureCountsSql =
        cfg.getMappedStatement(CaptureActivityMapper.class.getName() + ".counts")
            .getBoundSql(rangeParams)
            .getSql();
    assertBaseTablesOnly(captureCountsSql);
    assertThat(captureCountsSql).contains("captures", "GROUP BY GROUPING SETS");

    String agentCountsSql =
        cfg.getMappedStatement(AgentActivityMapper.class.getName() + ".counts")
            .getBoundSql(rangeParams)
            .getSql();
    assertBaseTablesOnly(agentCountsSql);
    assertThat(agentCountsSql)
        .doesNotContain("agent_local_model_calls")
        .contains(
            "agent_conversation_messages",
            "agent_tasks",
            "agent_model_calls",
            "agent_conversations",
            "GROUP BY GROUPING SETS ((date), ())");

    String modelsSql =
        cfg.getMappedStatement(AgentActivityMapper.class.getName() + ".models")
            .getBoundSql(rangeParams)
            .getSql();
    assertBaseTablesOnly(modelsSql);
    assertThat(modelsSql)
        .contains(
            "agent_local_model_calls",
            "UNION ALL",
            "agent_model_calls",
            "agent_tasks",
            "agent_conversations",
            "mc.binding #>> '{model,name}'",
            "mc.settled");

    Map<String, Object> itemParams = new HashMap<>(rangeParams);
    itemParams.put("limit", 50);
    String knowledgeItemsSql =
        cfg.getMappedStatement(KnowledgeActivityMapper.class.getName() + ".items")
            .getBoundSql(itemParams)
            .getSql();
    assertBaseTablesOnly(knowledgeItemsSql);
    assertThat(knowledgeItemsSql)
        .contains(
            "objects AS MATERIALIZED",
            "COUNT(*) AS total FROM objects",
            "page AS MATERIALIZED",
            "knowledge_documents",
            "d.search_text",
            "未命名页面",
            "LIMIT ?");
  }

  private static void assertBaseTablesOnly(String sql) {
    assertThat(sql)
        .doesNotContain(
            "agent_workspace_model_requests",
            "agent_workspace_activity",
            "capture_workspace_activity",
            "knowledge_workspace_activity",
            "knowledge_workspace_unnamed_titles",
            "workspace_object_activity");
  }
}
