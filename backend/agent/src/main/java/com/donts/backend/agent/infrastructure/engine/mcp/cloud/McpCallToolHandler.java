package com.donts.backend.agent.infrastructure.engine.mcp.cloud;

import com.donts.backend.agent.application.approval.ApprovalService;
import com.donts.backend.agent.application.approval.dto.McpAccessDetail;
import com.donts.backend.agent.application.approval.dto.ProposalSummary;
import com.donts.backend.agent.application.execution.tool.ToolActionSchema;
import com.donts.backend.agent.application.execution.tool.ToolInputSchema;
import com.donts.backend.agent.application.execution.tool.ToolSchemas;
import com.donts.backend.agent.application.material.KnowledgeMaterials;
import com.donts.backend.agent.application.material.MaterialCards;
import com.donts.backend.agent.application.material.dto.MaterialCard;
import com.donts.backend.agent.application.material.dto.MaterialContent;
import com.donts.backend.agent.application.material.dto.MaterialView;
import com.donts.backend.agent.application.material.port.TaskMaterialStore;
import com.donts.backend.agent.application.mcp.cloud.McpAccessRequests;
import com.donts.backend.agent.application.mcp.cloud.McpBusinessAccess;
import com.donts.backend.agent.application.mcp.cloud.dto.McpActionContent;
import com.donts.backend.agent.application.mcp.cloud.dto.McpCallStatus;
import com.donts.backend.agent.application.mcp.cloud.dto.McpConnectionData;
import com.donts.backend.agent.application.mcp.cloud.port.ExternalActionStore;
import com.donts.backend.agent.application.mcp.cloud.port.McpConnectionStore;
import com.donts.backend.agent.application.mcp.dto.McpToolRisk;
import com.donts.backend.agent.application.mcp.dto.McpToolView;
import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.TaskFence;
import com.donts.backend.agent.domain.task.model.AgentToolNames;
import com.donts.backend.agent.domain.task.model.ApprovalMode;
import com.donts.backend.agent.infrastructure.engine.NativeToolFailure;
import com.donts.backend.agent.infrastructure.engine.context.BoundedToolOutput;
import com.donts.backend.agent.infrastructure.mcp.McpGateway;
import com.donts.backend.agent.infrastructure.persistence.mcp.MybatisMcpConnectionStore;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import com.google.common.base.Utf8;
import io.agentscope.core.message.ToolResultBlock;
import io.agentscope.core.message.ToolUseBlock;
import io.agentscope.core.tool.ToolBase;
import io.agentscope.core.tool.ToolCallParam;
import io.agentscope.core.tool.ToolSuspendException;
import io.agentscope.core.tool.Toolkit;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import java.util.function.Function;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;
import reactor.core.publisher.Mono;
import reactor.core.scheduler.Scheduler;

/**
 * 统一 MCP 调用工具（{@code mcp_call}）：按 {@code mode} 分派至只读查询（{@code query}，16 KiB 有界截断）、
 * 外部写入提案（{@code action}，Bypass 自动入队 / Default 挂起）或业务授权申请（{@code request_access}，始终挂起）。
 */
@Component
@RequiredArgsConstructor
public class McpCallToolHandler {
  /** 挂起原因编码。 */
  private static final String SUSPEND_REASON = "awaiting_approval";

  /** 参数名：调用模式。 */
  private static final String FIELD_MODE = "mode";

  /** 参数名：连接标识。 */
  private static final String FIELD_CONNECTION_ID = "connectionId";

  /** 参数名：远端工具名称。 */
  private static final String FIELD_TOOL_NAME = "toolName";

  /** 参数名：远端工具参数对象。 */
  private static final String FIELD_ARGUMENTS = "arguments";

  /** 参数名：访问申请目标服务名。 */
  private static final String FIELD_SERVICE = "service";

  /** 参数名：访问申请用途说明。 */
  private static final String FIELD_REASON = "reason";

  /** 参数名：访问申请建议资源范围。 */
  private static final String FIELD_RESOURCE = "resource";

  /** 调用模式：只读查询。 */
  private static final String MODE_QUERY = "query";

  /** 调用模式：外部写入提案。 */
  private static final String MODE_ACTION = "action";

  /** 调用模式：申请外部连接业务范围。 */
  private static final String MODE_REQUEST_ACCESS = "request_access";

  /** 远端工具参数 UTF-8 最大字节数（16 KiB）。 */
  private static final int MAX_ARG_BYTES = 16_384;

  /** 三种模式的说明和入参校验共用同一份签名。 */
  private static final ToolInputSchema<Map<String, Object>> INPUT = schema();

  /** 连接授权与审计存储。 */
  private final McpConnectionStore connections;

  /** 受部署 ACL 与传输预算约束的 MCP 网关。 */
  private final McpGateway gateway;

  /** 任务租约围栏端口。 */
  private final TaskFence fence;

  /** 冻结材料存储端口。 */
  private final TaskMaterialStore materialStore;

  /** 外部材料冻结服务。 */
  private final KnowledgeMaterials materials;

  /** 审批提案服务。 */
  private final ApprovalService approvals;

  /** 任务已授权业务范围的参数级核对。 */
  private final McpBusinessAccess businessAccess;

  /** 显式访问申请服务。 */
  private final McpAccessRequests accessRequests;

  /** 隔离阻塞 I/O 的有界调度器。 */
  private final Scheduler agentBlockingScheduler;

  /**
   * 构造只含 {@code mcp_call} 的工具箱。
   *
   * @param lease 当前运行可信租约
   * @param approvalMode 当前任务审批模式
   * @param externalActions Bypass 自动入队外部动作存储（可为空）
   * @return 装配好的 Toolkit
   */
  public Toolkit toolkit(
      RunLease lease, ApprovalMode approvalMode, ExternalActionStore externalActions) {
    Toolkit toolkit = new Toolkit();
    ToolBase.Builder definition =
        ToolBase.builder()
            .name(AgentToolNames.MCP_CALL)
            .description(
                "访问外部 MCP 服务。未授权时用 request_access 说明服务和用途，由用户选择连接，勿传 connectionId。"
                    + "获准后用 tool_search 查找可用工具。query 只读并保存证据。action 准备外部写入，默认等待审批，Bypass 自动入队。")
            .readOnly(false)
            .concurrencySafe(false)
            .inputSchema(INPUT.jsonSchema());
    toolkit.registerTool(
        new ToolBase(definition) {
          @Override
          public Mono<ToolResultBlock> callAsync(ToolCallParam param) {
            return Mono.fromCallable(() -> invoke(lease, param, approvalMode, externalActions))
                .subscribeOn(agentBlockingScheduler);
          }
        });
    return toolkit;
  }

  private static ToolInputSchema<Map<String, Object>> schema() {
    List<String> target = List.of(FIELD_CONNECTION_ID, FIELD_TOOL_NAME, FIELD_ARGUMENTS);
    return new ToolActionSchema()
        .action(MODE_REQUEST_ACCESS, List.of(FIELD_SERVICE, FIELD_REASON), FIELD_RESOURCE)
        .action(MODE_QUERY, target)
        .action(MODE_ACTION, target)
        .compileModes(
            Map.of(
                FIELD_SERVICE,
                    ToolSchemas.described(
                        ToolSchemas.stringRange(1, McpAccessDetail.SERVICE_LIMIT), "申请访问的服务名"),
                FIELD_REASON,
                    ToolSchemas.described(
                        ToolSchemas.stringRange(1, McpAccessDetail.REASON_LIMIT), "申请原因和用途"),
                FIELD_RESOURCE,
                    ToolSchemas.described(
                        ToolSchemas.stringMax(150),
                        "建议的授权范围，可以省略。github 填 owner/repo，其他服务只能填 connection"),
                FIELD_CONNECTION_ID,
                    ToolSchemas.described(ToolSchemas.string(), "已授权的连接 ID，仅 query 和 action 使用"),
                FIELD_TOOL_NAME, ToolSchemas.described(ToolSchemas.string(), "已授权的远端工具名"),
                FIELD_ARGUMENTS,
                    ToolSchemas.described(ToolSchemas.openObject(), "按 tool_search 返回的定义构造参数对象")),
            Function.identity());
  }

  private ToolResultBlock invoke(
      RunLease lease,
      ToolCallParam param,
      ApprovalMode approvalMode,
      ExternalActionStore externalActions) {
    Map<String, Object> input;
    try {
      input = INPUT.decode(param.getInput());
    } catch (IllegalArgumentException invalid) {
      return correction(param, invalid.getMessage());
    }
    return switch ((String) input.get(FIELD_MODE)) {
      case MODE_QUERY -> executeQuery(lease, param, input);
      case MODE_ACTION -> {
        ProposalSummary proposal = prepareAction(lease, param.getToolUseBlock(), input);
        if (approvalMode == ApprovalMode.BYPASS && externalActions != null) {
          externalActions.markAutoApproved(lease, proposal.id());
        }
        throw new ToolSuspendException(SUSPEND_REASON);
      }
      case MODE_REQUEST_ACCESS -> {
        McpAccessDetail request;
        try {
          request =
              new McpAccessDetail(
                  ToolInputSchema.text(input, FIELD_SERVICE),
                  ToolInputSchema.text(input, FIELD_REASON),
                  ToolInputSchema.text(input, FIELD_RESOURCE));
        } catch (BusinessException failure) {
          if (failure.getCode() != ErrorCode.INVALID_INPUT) {
            throw failure;
          }
          yield correction(
              param, "核对 service 和 reason。resource 可省略，github 使用 owner/repo，其他服务仅支持 connection。");
        }
        accessRequests.prepare(lease, param.getToolUseBlock().getId(), request);
        throw new ToolSuspendException(SUSPEND_REASON);
      }
      default -> throw new BusinessException(ErrorCode.INVALID_INPUT);
    };
  }

  private static ToolResultBlock correction(ToolCallParam param, String message) {
    return NativeToolFailure.NEEDS_CORRECTION.result(
        param.getToolUseBlock().getId(), AgentToolNames.MCP_CALL, "invalid_argument", message);
  }

  private ToolResultBlock executeQuery(
      RunLease lease, ToolCallParam param, Map<String, Object> input) {
    String connectionId = ToolInputSchema.text(input, FIELD_CONNECTION_ID);
    String toolName = ToolInputSchema.text(input, FIELD_TOOL_NAME);
    String callId = param.getToolUseBlock().getId();
    Map<String, Object> args = parseArguments(input);
    if (callId.length() > 200) {
      throw new BusinessException(ErrorCode.PAYLOAD_TOO_LARGE);
    }
    McpConnectionData conn =
        fence.fenced(
            lease,
            () -> {
              McpConnectionData authorized = authorizeRead(lease, connectionId, toolName, args);
              String canonical = JsonUtils.toCanonicalJson(List.of(connectionId, toolName, args));
              connections.begin(
                  lease, callId, connectionId, toolName, MybatisMcpConnectionStore.hash(canonical));
              return authorized;
            });
    List<McpToolView> catalog = List.of(JsonUtils.fromJson(conn.catalog(), McpToolView[].class));
    McpToolView entry =
        catalog.stream()
            .filter(t -> t.name().equals(toolName) && McpToolRisk.READ.getCode().equals(t.risk()))
            .findFirst()
            .orElseThrow(() -> new BusinessException(ErrorCode.OPERATION_CONFLICT));
    try {
      ToolCallParam forwarded =
          ToolCallParam.builder()
              .toolUseBlock(param.getToolUseBlock())
              .input(args)
              .runtimeContext(param.getRuntimeContext())
              .agent(param.getAgent())
              .build();
      String materialId =
          UUID.nameUUIDFromBytes(
                  (lease.taskId() + ":" + lease.goalRevision() + ":" + callId)
                      .getBytes(StandardCharsets.UTF_8))
              .toString();
      Optional<MaterialContent> existing =
          materialStore.material(lease, MaterialView.EXTERNAL_PREFIX + materialId);
      String output =
          existing.isPresent()
              ? materials.content(lease.ownerId(), existing.get())
              : gateway.query(
                  conn,
                  entry,
                  forwarded,
                  () ->
                      fence.fenced(
                          lease, () -> authorizeRead(lease, connectionId, toolName, args)));
      MaterialCard card = MaterialCards.mcp(conn.name(), toolName, output);
      MaterialContent saved =
          materials.external(
              lease,
              materialId,
              "mcp:" + connectionId + "/" + toolName,
              toolName,
              output,
              card,
              () -> {
                connections.businessConnection(lease.ownerId(), connectionId);
                authorizeRead(lease, connectionId, toolName, args);
              });
      fence.fenced(
          lease,
          () -> {
            authorizeRead(lease, connectionId, toolName, args);
            connections.audit(
                lease,
                callId,
                connectionId,
                toolName,
                McpCallStatus.SUCCEEDED.getCode(),
                MybatisMcpConnectionStore.hash(output));
            return null;
          });
      BoundedToolOutput.TextSlice slice = BoundedToolOutput.readText(output, 0);
      Map<String, Object> payload = new LinkedHashMap<>();
      payload.put("material", saved.metadata());
      payload.put("text", slice.text());
      if (slice.truncated()) {
        payload.put("truncated", true);
        payload.put("totalChars", slice.totalChars());
        payload.put("nextOffset", slice.nextOffset());
      }
      return ToolResultBlock.text(JsonUtils.toJson(payload))
          .withIdAndName(callId, AgentToolNames.MCP_CALL);
    } catch (RuntimeException error) {
      connections.audit(
          lease, callId, connectionId, toolName, McpCallStatus.FAILED.getCode(), null);
      throw error;
    }
  }

  private ProposalSummary prepareAction(
      RunLease lease, ToolUseBlock call, Map<String, Object> input) {
    String connectionId = ToolInputSchema.text(input, FIELD_CONNECTION_ID);
    String toolName = ToolInputSchema.text(input, FIELD_TOOL_NAME);
    Map<String, Object> args = parseArguments(input);
    McpConnectionData conn =
        fence.fenced(
            lease,
            () -> {
              McpConnectionData authorized =
                  connections.resolveAction(lease, connectionId, toolName);
              businessAccess.requireAllowed(
                  lease.ownerId(), lease.taskId(), connectionId, toolName, args);
              return authorized;
            });
    McpActionContent content = gateway.actionContent(conn, toolName, args);
    return approvals.prepareAction(lease, call.getId(), content);
  }

  @SuppressWarnings("unchecked")
  private static Map<String, Object> parseArguments(Map<String, Object> input) {
    Object raw = input.get(FIELD_ARGUMENTS);
    String json = JsonUtils.toJson(raw);
    if (Utf8.encodedLength(json) > MAX_ARG_BYTES) {
      throw new BusinessException(ErrorCode.PAYLOAD_TOO_LARGE);
    }
    return JsonUtils.fromJson(json, Map.class);
  }

  private McpConnectionData authorizeRead(
      RunLease lease, String connectionId, String toolName, Map<String, Object> args) {
    McpConnectionData data = connections.resolve(lease, connectionId, toolName);
    businessAccess.requireAllowed(lease.ownerId(), lease.taskId(), connectionId, toolName, args);
    return data;
  }
}
