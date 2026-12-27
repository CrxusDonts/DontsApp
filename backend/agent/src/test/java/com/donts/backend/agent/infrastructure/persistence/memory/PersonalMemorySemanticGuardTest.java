package com.donts.backend.agent.infrastructure.persistence.memory;

import static com.donts.backend.agent.MemoryFixtures.optionalBean;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyDouble;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import com.donts.backend.agent.application.embedding.cloud.dto.QueryEmbeddings;
import com.donts.backend.agent.application.embedding.cloud.port.QueryEmbeddingResolver;
import com.donts.backend.agent.application.execution.dto.ToolCall;
import com.donts.backend.agent.application.execution.dto.ToolOutcome;
import com.donts.backend.agent.application.memory.cloud.EpisodeMemorySearch;
import com.donts.backend.agent.application.memory.cloud.dto.EpisodeSearchQuery;
import com.donts.backend.agent.application.memory.cloud.dto.SemanticDuplicateMatch;
import com.donts.backend.agent.application.memory.cloud.port.PersonalMemorySemanticGuard;
import com.donts.backend.agent.application.memory.dto.MemorySettings;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.memory.model.PreferenceEvidence;
import com.donts.backend.agent.infrastructure.engine.memory.cloud.MemoryToolHandler;
import com.donts.backend.agent.infrastructure.persistence.conversation.ConversationMapper;
import com.donts.backend.agent.infrastructure.persistence.preference.PreferenceKeys;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.identity.api.OwnerLockApi;
import java.time.Clock;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.transaction.support.SimpleTransactionStatus;
import org.springframework.transaction.support.TransactionCallback;
import org.springframework.transaction.support.TransactionOperations;
import org.springframework.transaction.support.TransactionTemplate;

class PersonalMemorySemanticGuardTest {
  private static final String OWNER = UUID.randomUUID().toString();
  private static final String CONVERSATION = UUID.randomUUID().toString();
  private static final String SENSITIVE = "Bearer secret-value";
  private static final PreferenceEvidence RULE = new PreferenceEvidence("周报", null, "先列风险。", null);
  private static final String FINGERPRINT = "fp-1536";
  private static final Instant NOW = Instant.parse("2026-12-07T12:00:00Z");

  private final QueryEmbeddingResolver queryEmbeddings = mock(QueryEmbeddingResolver.class);
  private final HybridMemorySearchMapper hybridMapper = mock(HybridMemorySearchMapper.class);
  private final PersonalMemoryMapper memoryMapper = mock(PersonalMemoryMapper.class);
  private final MemoryReviewMapper reviews = mock(MemoryReviewMapper.class);
  private final ConversationMapper conversations = mock(ConversationMapper.class);
  private final OwnerLockApi ownerLocks = mock(OwnerLockApi.class);
  private final RunLease lease =
      RunLease.builder()
          .ownerId(OWNER)
          .conversationId(CONVERSATION)
          .taskId("task")
          .runId("run")
          .goalRevision(1)
          .build();
  private final MemoryEvidenceSource source =
      MemoryEvidenceSource.builder()
          .id("message")
          .ownerId(OWNER)
          .conversationId(CONVERSATION)
          .taskId("task")
          .createdAt(NOW)
          .userAuthored(true)
          .independent(true)
          .build();
  private boolean inTransaction;
  private final TransactionOperations transactions =
      new TransactionTemplate() {
        @Override
        public <T> T execute(TransactionCallback<T> action) {
          assertThat(inTransaction).isFalse();
          inTransaction = true;
          try {
            return action.doInTransaction(new SimpleTransactionStatus());
          } finally {
            inTransaction = false;
          }
        }
      };
  private final MybatisPersonalMemoryStore memories =
      new MybatisPersonalMemoryStore(
          memoryMapper,
          conversations,
          ownerLocks,
          transactions,
          optionalBean(
              new PersonalMemoryHybridSearch(hybridMapper, queryEmbeddings, Clock.systemUTC())),
          optionalBean(null));
  private final PgvectorPersonalMemorySemanticGuard guard =
      new PgvectorPersonalMemorySemanticGuard(
          queryEmbeddings, hybridMapper, memoryMapper, memories, reviews, transactions);

  @BeforeEach
  void prepare() {
    when(conversations.lockConversation(OWNER, CONVERSATION)).thenReturn(CONVERSATION);
    when(ownerLocks.lockOwner("agent.memory", OWNER)).thenReturn(true);
    when(memoryMapper.lockActiveSource(lease)).thenReturn(source);
  }

  private ToolOutcome<Object> save() {
    var handler =
        new MemoryToolHandler(memories, mock(EpisodeMemorySearch.class), optionalBean(guard));
    var input =
        handler
            .inputSchema(false)
            .decode(Map.of("action", "save", "topic", RULE.topic(), "assertion", RULE.assertion()));
    var call =
        ToolCall.builder()
            .lease(lease)
            .callId("save")
            .toolName("memory")
            .active(() -> true)
            .build();
    return handler.invoke(input, call);
  }

  @Test
  void rejectsSecretsDisabledSettingsAndIneligibleSourcesBeforeEmbedding() {
    for (var fields :
        List.of(
            new PreferenceEvidence(SENSITIVE, null, RULE.assertion(), null),
            new PreferenceEvidence(RULE.topic(), SENSITIVE, RULE.assertion(), null),
            new PreferenceEvidence(RULE.topic(), null, SENSITIVE, null))) {
      assertThat(guard.findNearDuplicate(lease, fields)).isEmpty();
    }
    when(memoryMapper.settings(OWNER)).thenReturn(new MemorySettings(false, 2));
    assertThat(save())
        .isInstanceOfSatisfying(
            ToolOutcome.Failed.class,
            failure -> assertThat(failure.code()).isEqualTo("memory_disabled"));
    when(memoryMapper.settings(OWNER)).thenReturn(new MemorySettings(true, 3));
    when(memoryMapper.lockActiveSource(lease))
        .thenReturn(MemoryEvidenceSource.builder().ownerId(OWNER).userAuthored(false).build());
    assertThat(save())
        .isInstanceOfSatisfying(
            ToolOutcome.Failed.class,
            failure -> assertThat(failure.code()).isEqualTo("memory_rejected"));
    when(memoryMapper.lockActiveSource(lease)).thenReturn(source);
    when(memoryMapper.evidenceWatermark(OWNER))
        .thenReturn(new MemoryEvidenceWatermark(NOW.plusSeconds(1), null));
    assertThat(save()).isInstanceOf(ToolOutcome.Failed.class);
    verifyNoInteractions(queryEmbeddings, hybridMapper);
    verify(memoryMapper, never()).insertPreference(any(), any(), any(), any(), any(), any());
  }

  @Test
  void disablingDuringEmbeddingPreventsBothDuplicateDisclosureAndPersistence() {
    when(queryEmbeddings.embedQueries(eq(OWNER), anyList()))
        .thenAnswer(
            call -> {
              assertThat(inTransaction).isFalse();
              when(memoryMapper.settings(OWNER)).thenReturn(new MemorySettings(false, 2));
              return Optional.of(
                  new QueryEmbeddings(FINGERPRINT, 1536, List.of(new float[] {1.0f})));
            });
    assertThat(save())
        .isInstanceOfSatisfying(
            ToolOutcome.Failed.class,
            failure -> assertThat(failure.code()).isEqualTo("memory_disabled"));
    verify(queryEmbeddings).embedQueries(eq(OWNER), anyList());
    verifyNoInteractions(hybridMapper);
    verify(memoryMapper, never()).activeMatchesByIds(any(), anyList());
    verify(memoryMapper, never()).insertPreference(any(), any(), any(), any(), any(), any());
  }

  @Test
  void losingTheLeaseWhileListingPreferencesDoesNotRevealRows() {
    when(queryEmbeddings.embedQueries(OWNER, List.of("周报")))
        .thenAnswer(
            call -> {
              assertThat(inTransaction).isFalse();
              when(memoryMapper.lockActiveSource(lease)).thenReturn(null);
              return Optional.empty();
            });
    assertThatThrownBy(() -> memories.listActive(lease, "周报", 0, 5))
        .isInstanceOfSatisfying(
            BusinessException.class,
            error -> assertThat(error.getCode()).isEqualTo(ErrorCode.AGENT_LEASE_LOST));
    verify(memoryMapper, never()).listCandidates(any());
    verify(memoryMapper, never()).listCandidateRows(any());
  }

  @Test
  void queriesStayLocalForSensitiveTermsAndEpisodeRecallRechecksPermissionAfterEmbedding() {
    var mapper = mock(EpisodeMemoryMapper.class);
    var episodes =
        new MybatisEpisodeMemoryStore(
            mapper, optionalBean(hybridMapper), optionalBean(queryEmbeddings), optionalBean(null));
    when(mapper.isAllowed(OWNER, CONVERSATION)).thenReturn(true);
    memories.listActive(lease, SENSITIVE, 0, 5);
    episodes.search(
        UUID.fromString(OWNER),
        UUID.fromString(CONVERSATION),
        new EpisodeSearchQuery(List.of(SENSITIVE), List.of(), List.of(), null));
    verifyNoInteractions(queryEmbeddings);
    when(mapper.isAllowed(OWNER, CONVERSATION)).thenReturn(true, false);
    var lookup = new EpisodeSearchQuery(List.of("周报"), List.of("周报"), List.of(), null);
    assertThat(episodes.search(UUID.fromString(OWNER), UUID.fromString(CONVERSATION), lookup))
        .isEmpty();
    verify(queryEmbeddings).embedQueries(OWNER, List.of("周报"));
    verify(mapper, never()).searchSparseCandidates(any(), any(), any(), any(), any(), anyInt());
    verifyNoInteractions(hybridMapper);
  }

  @Test
  void reviewChecksOriginalMessageBeforeAndAfterEmbeddingAndRejectsSensitiveCandidates() {
    var row =
        new MemoryReviewSourceRow(OWNER, CONVERSATION, "task", "message", NOW, "以后周报先列风险", null);
    var original = row.toSource();
    when(reviews.sourceRow(OWNER, "message")).thenReturn(row);
    assertThat(guard.isDuplicate(original, new PreferenceEvidence("周报", null, SENSITIVE, null)))
        .isFalse();
    assertThat(guard.isDuplicate(original.toBuilder().content("另一条消息").build(), RULE)).isFalse();
    when(reviews.taskAlreadyMutatedMemory(OWNER, "task")).thenReturn(true);
    assertThat(guard.isDuplicate(original, RULE)).isFalse();
    verifyNoInteractions(queryEmbeddings);
    when(reviews.taskAlreadyMutatedMemory(OWNER, "task")).thenReturn(false);
    when(queryEmbeddings.embedQueries(eq(OWNER), anyList()))
        .thenAnswer(
            call -> {
              assertThat(inTransaction).isFalse();
              when(reviews.sourceRow(OWNER, "message")).thenReturn(null);
              return Optional.of(
                  new QueryEmbeddings(FINGERPRINT, 1536, List.of(new float[] {1.0f})));
            });
    assertThat(guard.isDuplicate(original, RULE)).isFalse();
    verify(queryEmbeddings).embedQueries(eq(OWNER), anyList());
    verifyNoInteractions(hybridMapper);
  }

  @Test
  void returnsClosestNearDuplicateWithDifferentPreferenceKeyAndEnablesRelaxedHnswScan() {
    PreferenceEvidence candidate =
        new PreferenceEvidence("技术写作风格", "博客", "写技术文章时避免空泛套话，直接给结论与代码示例。", null);
    QueryEmbeddings embeddings =
        new QueryEmbeddings(FINGERPRINT, 1536, List.of(new float[] {1.0f}));
    when(queryEmbeddings.embedQueries(eq(OWNER), anyList())).thenReturn(Optional.of(embeddings));
    when(hybridMapper.searchDenseMemories(
            eq(OWNER),
            eq(FINGERPRINT),
            eq(1536),
            eq("[1.0]"),
            eq(PersonalMemorySemanticGuard.MAX_DEDUP_COSINE_DISTANCE),
            eq(PgvectorPersonalMemorySemanticGuard.DEDUP_CANDIDATE_LIMIT)))
        .thenReturn(List.of(new RankedCandidate("mem-existing", NOW)));
    String otherKey = PreferenceKeys.of("写作风格", null);
    ActiveMemoryMatchRow existingRow =
        ActiveMemoryMatchRow.builder()
            .id("mem-existing")
            .revision(3L)
            .preferenceKey(otherKey)
            .topic("写作风格")
            .scope(null)
            .content("写技术博客时先给结论和代码，不要使用空泛套话。")
            .build();
    when(memoryMapper.activeMatchesByIds(OWNER, List.of("mem-existing")))
        .thenReturn(List.of(existingRow));

    Optional<SemanticDuplicateMatch> match = guard.findNearDuplicate(lease, candidate);

    assertThat(match).isPresent();
    assertThat(match.get().id()).isEqualTo("mem-existing");
    assertThat(match.get().revision()).isEqualTo(3L);
    assertThat(match.get().topic()).isEqualTo("写作风格");
    assertThat(match.get().contentExcerpt()).contains("先给结论和代码");
    verify(hybridMapper).enableRelaxedHnswScan();
  }

  @Test
  void bypassesExactSamePreferenceKeyAndSkipsRelaxedScanForNonHnswDimension() {
    PreferenceEvidence candidate = new PreferenceEvidence("周报", "周报", "先列风险再列进展。", null);
    String sameKey = PreferenceKeys.of("周报", "周报");
    QueryEmbeddings embeddings = new QueryEmbeddings("fp-512", 512, List.of(new float[] {0.5f}));
    when(queryEmbeddings.embedQueries(eq(OWNER), anyList())).thenReturn(Optional.of(embeddings));
    when(hybridMapper.searchDenseMemories(
            eq(OWNER),
            eq("fp-512"),
            eq(512),
            eq("[0.5]"),
            eq(PersonalMemorySemanticGuard.MAX_DEDUP_COSINE_DISTANCE),
            eq(PgvectorPersonalMemorySemanticGuard.DEDUP_CANDIDATE_LIMIT)))
        .thenReturn(List.of(new RankedCandidate("mem-same-key", NOW)));
    ActiveMemoryMatchRow sameKeyRow =
        ActiveMemoryMatchRow.builder()
            .id("mem-same-key")
            .revision(2L)
            .preferenceKey(sameKey)
            .topic("周报")
            .scope("周报")
            .content("周报先列风险。")
            .build();
    when(memoryMapper.activeMatchesByIds(OWNER, List.of("mem-same-key")))
        .thenReturn(List.of(sameKeyRow));

    Optional<SemanticDuplicateMatch> match = guard.findNearDuplicate(lease, candidate);

    assertThat(match).isEmpty();
    verify(hybridMapper, never()).enableRelaxedHnswScan();
  }

  @Test
  void returnsEmptyWhenDenseSearchFindsNoHitWithinThreshold() {
    PreferenceEvidence candidate = new PreferenceEvidence("代码规范", null, "Java 禁止使用 var。", null);
    QueryEmbeddings embeddings =
        new QueryEmbeddings(FINGERPRINT, 1536, List.of(new float[] {1.0f}));
    when(queryEmbeddings.embedQueries(eq(OWNER), anyList())).thenReturn(Optional.of(embeddings));
    when(hybridMapper.searchDenseMemories(
            anyString(), anyString(), anyInt(), anyString(), anyDouble(), anyInt()))
        .thenReturn(List.of());

    Optional<SemanticDuplicateMatch> match = guard.findNearDuplicate(lease, candidate);

    assertThat(match).isEmpty();
    verify(memoryMapper, never()).activeMatchesByIds(anyString(), anyList());
  }

  @Test
  void degradesGracefullyWhenEmbeddingIsUnavailableOrThrows() {
    PreferenceEvidence candidate = new PreferenceEvidence("写作", null, "保持简洁。", null);

    when(queryEmbeddings.embedQueries(eq(OWNER), anyList())).thenReturn(Optional.empty());
    assertThat(guard.findNearDuplicate(lease, candidate)).isEmpty();
    verifyNoInteractions(hybridMapper);
    verify(memoryMapper, never()).activeMatchesByIds(any(), anyList());

    when(queryEmbeddings.embedQueries(eq(OWNER), anyList()))
        .thenThrow(new IllegalStateException("embedding upstream down"));
    assertThat(guard.findNearDuplicate(lease, candidate)).isEmpty();
    verifyNoInteractions(hybridMapper);
    verify(memoryMapper, never()).activeMatchesByIds(any(), anyList());
  }

  @Test
  void degradesGracefullyWhenDenseLookupThrows() {
    PreferenceEvidence candidate = new PreferenceEvidence("写作", null, "保持简洁。", null);
    QueryEmbeddings embeddings =
        new QueryEmbeddings(FINGERPRINT, 1536, List.of(new float[] {1.0f}));
    when(queryEmbeddings.embedQueries(eq(OWNER), anyList())).thenReturn(Optional.of(embeddings));
    when(hybridMapper.searchDenseMemories(
            anyString(), anyString(), anyInt(), anyString(), anyDouble(), anyInt()))
        .thenThrow(new RuntimeException("pgvector temporarily unavailable"));

    assertThat(guard.findNearDuplicate(lease, candidate)).isEmpty();
    verify(memoryMapper, never()).activeMatchesByIds(any(), any());
  }
}
