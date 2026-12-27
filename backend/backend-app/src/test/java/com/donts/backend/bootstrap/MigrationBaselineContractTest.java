package com.donts.backend.bootstrap;

import static org.assertj.core.api.Assertions.assertThat;

import java.nio.charset.StandardCharsets;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.junit.jupiter.api.Test;
import org.springframework.core.io.support.PathMatchingResourcePatternResolver;

class MigrationBaselineContractTest {
  private static final Pattern CREATE_TABLE = Pattern.compile("(?m)^CREATE TABLE public\\.");
  private static final Pattern CREATE_VIEW = Pattern.compile("(?m)^CREATE VIEW public\\.");

  @Test
  void preservesConsolidated81TableV1BaselineAndTracksIncrementalMigrations() throws Exception {
    var resources =
        new PathMatchingResourcePatternResolver().getResources("classpath*:db/migration/V*__*.sql");
    assertThat(resources)
        .extracting(resource -> resource.getFilename())
        .containsExactlyInAnyOrder(
            "V1__initial_schema.sql",
            "V2__document_shares.sql",
            "V3__drop_db_business_logic_and_constraints.sql",
            "V4__agent_task_superseded_by.sql",
            "V5__add_asset_reference_indexes.sql",
            "V5_1__index_pending_temporary_uploads.sql",
            "V6__agent_delivery_revision_identity.sql",
            "V7__agent_revision_scoped_evidence.sql",
            "V8__identity_account_profile.sql",
            "V9__capture_subscriptions.sql",
            "V10__subscription_feed_order.sql",
            "V11__subscription_conditional_fetch_and_index.sql",
            "V12__subscription_source_customization.sql",
            "V13__agent_durable_runtime.sql",
            "V14__agent_background_jobs.sql",
            "V15__agent_legacy_delegations.sql",
            "V16__agent_background_resume.sql",
            "V17__agent_local_model_usage.sql");

    var v1 =
        java.util.Arrays.stream(resources)
            .filter(r -> "V1__initial_schema.sql".equals(r.getFilename()))
            .findFirst()
            .orElseThrow();
    String sql = v1.getContentAsString(StandardCharsets.UTF_8);
    assertThat(countMatches(CREATE_TABLE, sql)).isEqualTo(81);
    assertThat(countMatches(CREATE_VIEW, sql)).isEqualTo(8);
    assertThat(sql)
        .contains("CREATE EXTENSION IF NOT EXISTS pg_trgm WITH SCHEMA public;")
        .contains("IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'vector')")
        .doesNotContain("SET transaction_timeout")
        .doesNotContain("\\restrict");

    var v2 =
        java.util.Arrays.stream(resources)
            .filter(r -> "V2__document_shares.sql".equals(r.getFilename()))
            .findFirst()
            .orElseThrow();
    assertThat(v2.getContentAsString(StandardCharsets.UTF_8))
        .contains("CREATE TABLE public.document_shares");

    var v3 =
        java.util.Arrays.stream(resources)
            .filter(r -> "V3__drop_db_business_logic_and_constraints.sql".equals(r.getFilename()))
            .findFirst()
            .orElseThrow();
    assertThat(v3.getContentAsString(StandardCharsets.UTF_8))
        .contains("DROP TRIGGER IF EXISTS")
        .contains("DROP FUNCTION IF EXISTS")
        .contains("DROP VIEW IF EXISTS")
        .contains("con.contype IN ('f', 'c')");

    var v4 =
        java.util.Arrays.stream(resources)
            .filter(r -> "V4__agent_task_superseded_by.sql".equals(r.getFilename()))
            .findFirst()
            .orElseThrow();
    String v4Sql = v4.getContentAsString(StandardCharsets.UTF_8);
    assertThat(v4Sql)
        .contains("ADD COLUMN superseded_by_task_id")
        .contains("idx_agent_tasks_superseded_by_task_id")
        .contains("idx_agent_tasks_conversation_active_lineage")
        .contains("ADD COLUMN auto_titled_task_id")
        .doesNotContainIgnoringCase("FOREIGN KEY")
        .doesNotContainIgnoringCase("REFERENCES ")
        .doesNotContainIgnoringCase("CHECK (")
        .doesNotContainIgnoringCase("TRIGGER")
        .doesNotContainIgnoringCase("FUNCTION")
        .doesNotContainIgnoringCase("CREATE VIEW");

    var v5 =
        java.util.Arrays.stream(resources)
            .filter(r -> "V5__add_asset_reference_indexes.sql".equals(r.getFilename()))
            .findFirst()
            .orElseThrow();
    String v5Sql = v5.getContentAsString(StandardCharsets.UTF_8);
    assertThat(v5Sql)
        .contains("CREATE INDEX IF NOT EXISTS idx_agent_proposals_asset_id")
        .contains("CREATE INDEX IF NOT EXISTS idx_agent_task_materials_asset_id")
        .contains("CREATE INDEX IF NOT EXISTS idx_agent_workspace_outputs_asset_owner")
        .contains("CREATE INDEX IF NOT EXISTS idx_capture_assets_asset_owner")
        .contains("CREATE INDEX IF NOT EXISTS idx_capture_snapshots_cover_asset_owner")
        .contains("CREATE INDEX IF NOT EXISTS idx_knowledge_document_attachments_asset_owner")
        .contains("CREATE INDEX IF NOT EXISTS idx_knowledge_document_content_assets_asset_owner")
        .contains("CREATE INDEX IF NOT EXISTS idx_knowledge_document_version_assets_asset_owner")
        .contains("CREATE INDEX IF NOT EXISTS idx_publishing_preview_assets_asset_owner")
        .contains("CREATE INDEX IF NOT EXISTS idx_publishing_version_assets_asset_owner")
        .doesNotContainIgnoringCase("FOREIGN KEY")
        .doesNotContainIgnoringCase("REFERENCES ")
        .doesNotContainIgnoringCase("CHECK (")
        .doesNotContainIgnoringCase("TRIGGER")
        .doesNotContainIgnoringCase("FUNCTION")
        .doesNotContainIgnoringCase("CREATE VIEW");

    var v6 =
        java.util.Arrays.stream(resources)
            .filter(r -> "V6__agent_delivery_revision_identity.sql".equals(r.getFilename()))
            .findFirst()
            .orElseThrow();
    assertThat(v6.getContentAsString(StandardCharsets.UTF_8))
        .contains("ADD PRIMARY KEY (task_id, goal_revision, id)");

    var v7 =
        java.util.Arrays.stream(resources)
            .filter(r -> "V7__agent_revision_scoped_evidence.sql".equals(r.getFilename()))
            .findFirst()
            .orElseThrow();
    assertThat(v7.getContentAsString(StandardCharsets.UTF_8))
        .contains(
            "ADD PRIMARY KEY (owner_id, task_id, goal_revision, document_id, revision)",
            "(task_id, document_id, revision)",
            "(task_id, capture_id, revision)");

    var v8 =
        java.util.Arrays.stream(resources)
            .filter(r -> "V8__identity_account_profile.sql".equals(r.getFilename()))
            .findFirst()
            .orElseThrow();
    assertThat(v8.getContentAsString(StandardCharsets.UTF_8))
        .contains(
            "RENAME COLUMN username TO email",
            "ALTER COLUMN email TYPE character varying(254)",
            "RENAME CONSTRAINT identity_accounts_username_key TO identity_accounts_email_key",
            "ADD COLUMN display_name",
            "ADD COLUMN avatar_asset_id",
            "idx_identity_accounts_avatar_asset_id")
        .doesNotContainIgnoringCase("FOREIGN KEY")
        .doesNotContainIgnoringCase("REFERENCES ")
        .doesNotContainIgnoringCase("CHECK (")
        .doesNotContainIgnoringCase("TRIGGER")
        .doesNotContainIgnoringCase("FUNCTION")
        .doesNotContainIgnoringCase("CREATE VIEW");

    var v9 =
        java.util.Arrays.stream(resources)
            .filter(r -> "V9__capture_subscriptions.sql".equals(r.getFilename()))
            .findFirst()
            .orElseThrow();
    String subscriptions = v9.getContentAsString(StandardCharsets.UTF_8);
    assertThat(countMatches(CREATE_TABLE, subscriptions)).isEqualTo(5);
    assertThat(subscriptions)
        .contains("UNIQUE (owner_id, feed_key)", "UNIQUE (owner_id, source_id, item_key)")
        .doesNotContainIgnoringCase("FOREIGN KEY")
        .doesNotContainIgnoringCase("REFERENCES ")
        .doesNotContainIgnoringCase("CHECK (")
        .doesNotContainIgnoringCase("TRIGGER")
        .doesNotContainIgnoringCase("FUNCTION")
        .doesNotContainIgnoringCase("CREATE VIEW");

    var v11 =
        java.util.Arrays.stream(resources)
            .filter(
                r -> "V11__subscription_conditional_fetch_and_index.sql".equals(r.getFilename()))
            .findFirst()
            .orElseThrow();
    assertThat(v11.getContentAsString(StandardCharsets.UTF_8))
        .contains(
            "ADD COLUMN etag text",
            "ADD COLUMN last_modified text",
            "capture_subscription_entries_source_unread_idx")
        .doesNotContainIgnoringCase("FOREIGN KEY")
        .doesNotContainIgnoringCase("REFERENCES ")
        .doesNotContainIgnoringCase("CHECK (")
        .doesNotContainIgnoringCase("TRIGGER")
        .doesNotContainIgnoringCase("FUNCTION")
        .doesNotContainIgnoringCase("CREATE VIEW");

    var v12 =
        java.util.Arrays.stream(resources)
            .filter(r -> "V12__subscription_source_customization.sql".equals(r.getFilename()))
            .findFirst()
            .orElseThrow();
    assertThat(v12.getContentAsString(StandardCharsets.UTF_8))
        .contains("ADD COLUMN custom_title text")
        .doesNotContainIgnoringCase("FOREIGN KEY")
        .doesNotContainIgnoringCase("REFERENCES ")
        .doesNotContainIgnoringCase("CHECK (")
        .doesNotContainIgnoringCase("TRIGGER")
        .doesNotContainIgnoringCase("FUNCTION")
        .doesNotContainIgnoringCase("CREATE VIEW");
  }

  private static int countMatches(Pattern pattern, String input) {
    int count = 0;
    Matcher matcher = pattern.matcher(input);
    while (matcher.find()) {
      count++;
    }
    return count;
  }
}
