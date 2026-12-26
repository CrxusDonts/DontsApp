package com.donts.backend.agent.infrastructure.engine.memory;

import com.donts.backend.agent.application.execution.dto.ToolAccessMode;
import com.donts.backend.agent.application.execution.dto.ToolCall;
import com.donts.backend.agent.application.execution.dto.ToolFailureCategory;
import com.donts.backend.agent.application.execution.dto.ToolOutcome;
import com.donts.backend.agent.application.execution.tool.ToolHandler;
import com.donts.backend.agent.application.execution.tool.ToolInputSchema;
import com.donts.backend.agent.application.memory.EpisodeMemorySearch;
import com.donts.backend.agent.application.memory.dto.EpisodeMemoryHit;
import com.donts.backend.agent.application.memory.dto.PreferenceEvidence;
import com.donts.backend.agent.application.memory.dto.SemanticDuplicateMatch;
import com.donts.backend.agent.application.memory.port.PersonalMemorySemanticGuard;
import com.donts.backend.agent.application.memory.port.PersonalMemoryStore;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import java.util.concurrent.CancellationException;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Component;

/** 统一长期记忆与跨会话情景召回工具（{@code memory}）：合并 {@code save}/{@code correct}/{@code forget}/{@code list}/{@code recall} 五动作。 */
@Component
public class MemoryToolHandler extends MemoryToolProtocol
    implements ToolHandler<MemoryToolProtocol.Input, Object> {
  /** 服务端增加跨会话情景召回，个人记忆的其余四个动作与本机共用。 */
  private static final ToolInputSchema<Input> SCHEMA =
      schema(
          new EpisodeLimits(
              EpisodeMemorySearch.MAX_QUERY_LENGTH, EpisodeMemorySearch.MAX_QUERIES,
              EpisodeMemorySearch.MIN_RECENT_DAYS, EpisodeMemorySearch.MAX_RECENT_DAYS));

  /** 个人长期偏好存储端口。 */
  private final PersonalMemoryStore preferences;

  /** 跨会话情景记忆检索服务。 */
  private final EpisodeMemorySearch episodes;

  /** 可选写时语义去重门控，在保存前拦截语义高度重复的新增记忆并引导合并更正。 */
  private final PersonalMemorySemanticGuard semanticGuard;

  /** Spring 自动装配构造器。 */
  @Autowired
  public MemoryToolHandler(
      PersonalMemoryStore preferences,
      EpisodeMemorySearch episodes,
      ObjectProvider<PersonalMemorySemanticGuard> semanticGuardProvider) {
    this(
        preferences,
        episodes,
        semanticGuardProvider == null ? null : semanticGuardProvider.getIfAvailable());
  }

  /** 兼容既有测试的二参数构造器（不启用写时语义去重门控）。 */
  public MemoryToolHandler(PersonalMemoryStore preferences, EpisodeMemorySearch episodes) {
    this(preferences, episodes, (PersonalMemorySemanticGuard) null);
  }

  MemoryToolHandler(
      PersonalMemoryStore preferences,
      EpisodeMemorySearch episodes,
      PersonalMemorySemanticGuard semanticGuard) {
    this.preferences = preferences;
    this.episodes = episodes;
    this.semanticGuard = semanticGuard;
  }

  @Override
  public String name() {
    return AgentToolNames.MEMORY;
  }

  @Override
  public String description() {
    return "list 查长期记忆，recall 查其他会话的任务。仅保存稳定事实和长期偏好，写入立即生效。不要保存一次性指令或凭据。";
  }

  @Override
  public ToolInputSchema<Input> inputSchema(boolean readOnly) {
    return SCHEMA;
  }

  @Override
  public ToolAccessMode accessMode() {
    return ToolAccessMode.MEMORY_MUTATION;
  }

  @Override
  public boolean traceArguments() {
    return false;
  }

  @Override
  public ToolOutcome<Object> invoke(Input input, ToolCall call) {
    if (!call.isActive()) {
      throw new CancellationException();
    }
    RunLease lease = call.lease();
    return switch (input.action()) {
      case ACTION_SAVE -> saveOutcome(lease, input.evidence());
      case ACTION_CORRECT ->
          preferenceOutcome(
              preferences.correctReceipt(lease, input.id(), input.revision(), input.evidence()));
      case ACTION_FORGET ->
          preferenceOutcome(preferences.forgetReceipt(lease, input.id(), input.revision()));
      case ACTION_LIST ->
          listOutcome(preferences.listActive(lease, input.query(), input.offset(), input.limit()));
      case ACTION_RECALL -> {
        List<EpisodeMemoryHit> hits =
            episodes.search(
                UUID.fromString(lease.ownerId()),
                UUID.fromString(lease.conversationId()),
                input.queries(),
                input.recentDays());
        yield new ToolOutcome.Succeeded<>(hits, "已完成以往任务检索。", List.of(), Map.of());
      }
      default -> throw new IllegalArgumentException("不支持的 memory action: " + input.action());
    };
  }

  private ToolOutcome<Object> saveOutcome(RunLease lease, PreferenceEvidence evidence) {
    if (semanticGuard != null) {
      Optional<SemanticDuplicateMatch> duplicate =
          semanticGuard.findNearDuplicate(lease.ownerId(), evidence);
      if (duplicate.isPresent()) {
        return semanticDuplicateOutcome(duplicate.get());
      }
    }
    return preferenceOutcome(preferences.observeReceipt(lease, evidence));
  }

  private static ToolOutcome<Object> semanticDuplicateOutcome(SemanticDuplicateMatch match) {
    String diagnostic =
        "已存在语义高度相近的个人记忆（id="
            + match.id()
            + "，revision="
            + match.revision()
            + "，topic="
            + match.topic()
            + "，摘要："
            + match.contentExcerpt()
            + "），已阻止重复新增。";
    String suggestedAction =
        "请改用 memory(action=\"correct\", id=\""
            + match.id()
            + "\", revision="
            + match.revision()
            + ", assertion=...) 将新规则合并到既有记忆中，切勿重复创建。";
    return new ToolOutcome.Failed<>(
        ToolFailureCategory.INVALID_ARGUMENTS,
        "memory_semantic_duplicate",
        diagnostic,
        true,
        suggestedAction);
  }
}
