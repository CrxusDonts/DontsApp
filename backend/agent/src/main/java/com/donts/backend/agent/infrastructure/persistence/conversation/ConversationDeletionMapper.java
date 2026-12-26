package com.donts.backend.agent.infrastructure.persistence.conversation;

import java.util.List;
import org.apache.ibatis.annotations.Delete;
import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Options;
import org.apache.ibatis.annotations.Param;
import org.apache.ibatis.annotations.Select;
import org.apache.ibatis.annotations.Update;

/** 单条会话删除时锁校验、活跃任务检测与关联表级联清理的专属 MyBatis Mapper。 */
@Mapper
public interface ConversationDeletionMapper {
  /** 归属指定会话的任务标识子查询片段。 */
  String CONVERSATION_TASK_IDS =
      "SELECT id FROM agent_tasks WHERE owner_id = #{ownerId} AND conversation_id ="
          + " #{conversationId}";

  /** 归属指定会话的持久化消息标识子查询片段。 */
  String CONVERSATION_MESSAGE_IDS =
      "SELECT id FROM agent_conversation_messages WHERE owner_id = #{ownerId} AND"
          + " conversation_id = #{conversationId}";

  @Options(useCache = false, flushCache = Options.FlushCachePolicy.TRUE)
  @Select(
      "SELECT id FROM agent_conversations WHERE owner_id = #{ownerId} AND id = #{conversationId}"
          + " FOR UPDATE")
  String lockConversation(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Select(
      """
      SELECT (
        EXISTS (
          SELECT 1 FROM agent_tasks
          WHERE owner_id = #{ownerId}
            AND conversation_id = #{conversationId}
            AND superseded_by_task_id IS NULL
            AND status IN ('queued', 'running', 'stopping', 'waiting_confirmation')
        )
        OR EXISTS (
          SELECT 1 FROM agent_runs r
          JOIN agent_tasks t ON t.id = r.task_id
          WHERE t.owner_id = #{ownerId}
            AND t.conversation_id = #{conversationId}
            AND r.status = 'running'
        )
        OR EXISTS (
          SELECT 1 FROM agent_delegated_tasks d
          JOIN agent_tasks t ON t.id = d.parent_task_id
          WHERE t.owner_id = #{ownerId}
            AND t.conversation_id = #{conversationId}
            AND d.owner_id = #{ownerId}
            AND d.status = 'running'
        )
      )
      """)
  boolean hasActiveWork(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Update(
      "UPDATE agent_memories SET source_conversation_id = NULL, source_task_id = NULL,"
          + " source_message_id = NULL WHERE owner_id = #{ownerId} AND (source_conversation_id ="
          + " #{conversationId} OR source_task_id IN ("
          + CONVERSATION_TASK_IDS
          + ") OR source_message_id IN ("
          + CONVERSATION_MESSAGE_IDS
          + "))")
  int clearMemorySources(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_memory_reviews WHERE owner_id = #{ownerId} AND message_id IN ("
          + CONVERSATION_MESSAGE_IDS
          + ")")
  int deleteMemoryReviews(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_idempotency_operations WHERE owner_id = #{ownerId} AND scope ="
          + " 'conversation_model' AND scope_key = #{conversationId}")
  int deleteConversationModelIdempotency(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_idempotency_operations WHERE owner_id = #{ownerId} AND scope ="
          + " 'stream_batch' AND scope_key IN (SELECT r.id FROM agent_runs r JOIN agent_tasks t"
          + " ON t.id = r.task_id WHERE t.owner_id = #{ownerId} AND t.conversation_id ="
          + " #{conversationId})")
  int deleteStreamBatchIdempotency(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_scope_session_state WHERE session_id = #{conversationId} OR session_id"
          + " IN ("
          + CONVERSATION_TASK_IDS
          + ") OR EXISTS (SELECT 1 FROM agent_tasks t WHERE t.owner_id = #{ownerId} AND"
          + " t.conversation_id = #{conversationId} AND (session_id LIKE t.id || ':goal:%'"
          + " OR session_id = #{ownerId} || ':' || t.id"
          + " OR session_id LIKE #{ownerId} || ':' || t.id || ':goal:%'))")
  int deleteScopeSessionState(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  /** 框架关闭会话只阻止新输入。用户显式删除时连同业务内容在同一事务内移除所有原生检查点。 */
  @Delete(
      """
      <script>
      WITH owned AS (
        SELECT record_key FROM durable_records WHERE record_key IN
        <foreach collection="keys" item="key" open="(" separator="," close=")">#{key}</foreach>
        ORDER BY record_key FOR UPDATE
      ), removed_work AS (
        DELETE FROM durable_work WHERE record_key IN (SELECT record_key FROM owned)
      ), removed_parts AS (
        DELETE FROM durable_parts WHERE record_key IN (SELECT record_key FROM owned)
      )
      DELETE FROM durable_records WHERE record_key IN (SELECT record_key FROM owned)
      </script>
      """)
  int deleteDurableSession(@Param("keys") List<String> keys);

  @Delete(
      "DELETE FROM agent_task_material_reads WHERE owner_id = #{ownerId} AND (task_id IN ("
          + CONVERSATION_TASK_IDS
          + ") OR source_task_id IN ("
          + CONVERSATION_TASK_IDS
          + "))")
  int deleteTaskMaterialReads(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_task_materials WHERE owner_id = #{ownerId} AND task_id IN ("
          + CONVERSATION_TASK_IDS
          + ")")
  int deleteTaskMaterials(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_task_mcp_business_access WHERE owner_id = #{ownerId} AND task_id IN ("
          + CONVERSATION_TASK_IDS
          + ")")
  int deleteTaskMcpAccess(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_task_deliveries WHERE owner_id = #{ownerId} AND task_id IN ("
          + CONVERSATION_TASK_IDS
          + ")")
  int deleteTaskDeliveries(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_task_revisions WHERE owner_id = #{ownerId} AND task_id IN ("
          + CONVERSATION_TASK_IDS
          + ")")
  int deleteTaskRevisions(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_task_actions WHERE task_id IN ("
          + CONVERSATION_TASK_IDS
          + ") OR target_task_id IN ("
          + CONVERSATION_TASK_IDS
          + ")")
  int deleteTaskActions(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_stream_messages WHERE owner_id = #{ownerId} AND task_id IN ("
          + CONVERSATION_TASK_IDS
          + ")")
  int deleteStreamMessages(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_execution_items WHERE owner_id = #{ownerId} AND task_id IN ("
          + CONVERSATION_TASK_IDS
          + ")")
  int deleteExecutionItems(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_execution_results WHERE owner_id = #{ownerId} AND task_id IN ("
          + CONVERSATION_TASK_IDS
          + ")")
  int deleteExecutionResults(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_delegated_tasks WHERE owner_id = #{ownerId} AND parent_task_id IN ("
          + CONVERSATION_TASK_IDS
          + ")")
  int deleteDelegatedTasks(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_external_operations WHERE owner_id = #{ownerId} AND task_id IN ("
          + CONVERSATION_TASK_IDS
          + ")")
  int deleteExternalOperations(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_proposals WHERE owner_id = #{ownerId} AND task_id IN ("
          + CONVERSATION_TASK_IDS
          + ")")
  int deleteProposals(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_tool_calls WHERE owner_id = #{ownerId} AND task_id IN ("
          + CONVERSATION_TASK_IDS
          + ")")
  int deleteToolCalls(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_model_calls WHERE owner_id = #{ownerId} AND task_id IN ("
          + CONVERSATION_TASK_IDS
          + ")")
  int deleteModelCalls(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete("DELETE FROM agent_runs WHERE task_id IN (" + CONVERSATION_TASK_IDS + ")")
  int deleteRuns(@Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_sandbox_runs WHERE owner_id = #{ownerId} AND (conversation_id ="
          + " #{conversationId} OR task_id IN ("
          + CONVERSATION_TASK_IDS
          + "))")
  int deleteSandboxRuns(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_workspace_checkpoints WHERE owner_id = #{ownerId} AND task_id IN ("
          + CONVERSATION_TASK_IDS
          + ")")
  int deleteWorkspaceCheckpoints(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_workspace_output_versions WHERE owner_id = #{ownerId} AND output_id IN"
          + " (SELECT id FROM agent_workspace_outputs WHERE owner_id = #{ownerId} AND"
          + " (conversation_id = #{conversationId} OR task_id IN ("
          + CONVERSATION_TASK_IDS
          + ")))")
  int deleteWorkspaceOutputVersions(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_workspace_outputs WHERE owner_id = #{ownerId} AND (conversation_id ="
          + " #{conversationId} OR task_id IN ("
          + CONVERSATION_TASK_IDS
          + "))")
  int deleteWorkspaceOutputs(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_episode_embeddings WHERE owner_id = #{ownerId} AND (conversation_id ="
          + " #{conversationId} OR task_id IN ("
          + CONVERSATION_TASK_IDS
          + "))")
  int deleteEpisodeEmbeddings(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_conversation_document_reads WHERE owner_id = #{ownerId} AND"
          + " conversation_id = #{conversationId}")
  int deleteConversationDocumentReads(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_conversation_compactions WHERE owner_id = #{ownerId} AND conversation_id"
          + " = #{conversationId}")
  int deleteConversationCompactions(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_conversation_references WHERE owner_id = #{ownerId} AND conversation_id ="
          + " #{conversationId}")
  int deleteConversationReferences(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_conversation_messages WHERE owner_id = #{ownerId} AND conversation_id ="
          + " #{conversationId}")
  int deleteConversationMessages(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_fork_messages WHERE owner_id = #{ownerId} AND conversation_id ="
          + " #{conversationId}")
  int deleteForkMessages(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete("DELETE FROM agent_events WHERE conversation_id = #{conversationId}")
  int deleteEvents(@Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_capture_grants WHERE owner_id = #{ownerId} AND conversation_id ="
          + " #{conversationId}")
  int deleteCaptureGrants(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_model_private_context WHERE owner_id = #{ownerId} AND conversation_id ="
          + " #{conversationId}")
  int deleteModelPrivateContext(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_schedules WHERE owner_id = #{ownerId} AND conversation_id ="
          + " #{conversationId}")
  int deleteSchedules(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete(
      "DELETE FROM agent_tasks WHERE owner_id = #{ownerId} AND conversation_id ="
          + " #{conversationId}")
  int deleteTasks(@Param("ownerId") String ownerId, @Param("conversationId") String conversationId);

  @Delete("DELETE FROM agent_conversations WHERE owner_id = #{ownerId} AND id = #{conversationId}")
  int deleteConversation(
      @Param("ownerId") String ownerId, @Param("conversationId") String conversationId);
}
