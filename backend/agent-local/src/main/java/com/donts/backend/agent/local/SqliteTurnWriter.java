package com.donts.backend.agent.local;

import static com.donts.backend.agent.local.LocalDatabase.update;

import com.donts.backend.agent.application.model.dto.ModelTokenUsage;
import com.donts.backend.agent.local.Conversation.Effect;
import com.donts.backend.agent.local.Conversation.Input;
import com.donts.backend.agent.local.Conversation.Step;
import com.donts.backend.agent.local.Conversation.Turn;
import com.donts.backend.common.json.JsonUtils;
import java.sql.Connection;
import java.sql.SQLException;
import java.util.List;
import java.util.Objects;
import lombok.RequiredArgsConstructor;

/** 在会话修订已锁定的同一事务内增量更新一轮。任务输入、授权和审批请求一经创建不可改写。 */
@RequiredArgsConstructor
final class SqliteTurnWriter {
  /** 持有当前账号的短事务。 */
  private final Connection db;

  /** 本轮所属的本机会话。 */
  private final String conversation;

  void write(Turn before, Turn next) throws SQLException {
    if (before == null) {
      if (!next.waking()) {
        admitTask(next);
      }
      insert(next);
    } else {
      requireOriginal(before, next);
      if (progressChanged(before, next)) {
        progress(next);
      }
    }
    steps(next.operation(), "", before == null ? List.of() : before.steps(), next.steps());
    effects(next.operation(), before == null ? List.of() : before.effects(), next.effects());
    children(next.operation(), before == null ? List.of() : before.children(), next.children());
    if (before != null && before.live() && !next.live()) {
      update(
          db,
          "DELETE FROM model_context WHERE conversation_id=? AND operation_id=?",
          conversation,
          next.operation());
    }
  }

  private static void requireOriginal(Turn before, Turn next) {
    if (before.ordinal() != next.ordinal()
        || !before.input().equals(next.input())
        || !before.taskId().equals(next.taskId())
        || !Objects.equals(before.wakeFrom(), next.wakeFrom())
        || before.deadlineMillis() != next.deadlineMillis()) {
      throw new LocalFailure("operation_conflict");
    }
  }

  private static boolean progressChanged(Turn before, Turn next) {
    return !before.status().equals(next.status())
        || !before.answer().equals(next.answer())
        || !Objects.equals(before.code(), next.code())
        || before.requests() != next.requests()
        || before.settled() != next.settled()
        || before.toolCount() != next.toolCount()
        || !Objects.equals(before.usage(), next.usage())
        || !Objects.equals(before.finishedAt(), next.finishedAt());
  }

  private void admitTask(Turn next) throws SQLException {
    Input input = next.input();
    LocalModel model = input.model();
    update(
        db,
        """
        INSERT INTO tasks(conversation_id,task_id,user_text,api_style,model,model_profile_id,
          model_version,model_options,model_effective_efforts,access,command_mode,mcp_fingerprint,deadline_millis)
        VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)
        """,
        conversation,
        next.taskId(),
        input.text(),
        model.apiStyle(),
        model.modelName(),
        model.profileId(),
        model.version(),
        JsonUtils.toJson(model.options()),
        JsonUtils.toJson(model.effectiveSupportedEfforts()),
        input.access(),
        input.commandMode(),
        input.mcpFingerprint(),
        next.deadlineMillis());
  }

  private void insert(Turn next) throws SQLException {
    ModelTokenUsage usage = next.usage();
    update(
        db,
        """
        INSERT INTO turns(conversation_id,operation_id,task_id,ordinal,wake_from,status,answer,code,
          requests,settled,tool_count,input_tokens,output_tokens,cached_tokens,started_at,finished_at)
        VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
        """,
        conversation,
        next.operation(),
        next.taskId(),
        next.ordinal(),
        next.wakeFrom(),
        next.status(),
        next.answer(),
        next.code(),
        next.requests(),
        next.settled(),
        next.toolCount(),
        usage == null ? null : usage.inputTokens(),
        usage == null ? null : usage.outputTokens(),
        usage == null ? null : usage.cachedTokens(),
        next.startedAt(),
        next.finishedAt());
  }

  private void progress(Turn next) throws SQLException {
    ModelTokenUsage usage = next.usage();
    int changed =
        update(
            db,
            """
            UPDATE turns SET status=?,answer=?,code=?,requests=?,settled=?,tool_count=?,
              input_tokens=?,output_tokens=?,cached_tokens=?,finished_at=?
            WHERE conversation_id=? AND operation_id=? AND task_id=?
            """,
            next.status(),
            next.answer(),
            next.code(),
            next.requests(),
            next.settled(),
            next.toolCount(),
            usage == null ? null : usage.inputTokens(),
            usage == null ? null : usage.outputTokens(),
            usage == null ? null : usage.cachedTokens(),
            next.finishedAt(),
            conversation,
            next.operation(),
            next.taskId());
    if (changed != 1) {
      throw new LocalFailure(LocalFailure.STORAGE);
    }
  }

  private void steps(String op, String child, List<Step> before, List<Step> current)
      throws SQLException {
    for (int i = 0; i < current.size(); i++) {
      Step item = current.get(i);
      if (i < before.size() && item.equals(before.get(i))) {
        continue;
      }
      update(
          db,
          """
          INSERT INTO steps(conversation_id,operation_id,child_id,ordinal,tool,path,status,call_id,duration_ms)
          VALUES(?,?,?,?,?,?,?,?,?)
          ON CONFLICT(conversation_id,operation_id,child_id,ordinal)
          DO UPDATE SET status=excluded.status,tool=excluded.tool,path=excluded.path,
            call_id=excluded.call_id,duration_ms=excluded.duration_ms
          """,
          conversation,
          op,
          child,
          i + 1,
          item.tool(),
          item.path(),
          item.status(),
          item.callId(),
          item.durationMs());
    }
  }

  private void effects(String op, List<Effect> before, List<Effect> current) throws SQLException {
    for (int i = 0; i < current.size(); i++) {
      Effect item = current.get(i);
      if (i < before.size() && item.equals(before.get(i))) {
        continue;
      }
      update(
          db,
          """
          INSERT INTO effects(conversation_id,operation_id,id,ordinal,tool,path,digest,state,git_read,runtime,
            exit_code,command_code,call_id,basis,approved) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
          ON CONFLICT(conversation_id,operation_id,id) DO UPDATE SET
            state=excluded.state,exit_code=excluded.exit_code,command_code=excluded.command_code,
            approved=excluded.approved
          """,
          conversation,
          op,
          item.id(),
          i + 1,
          item.tool(),
          item.path(),
          item.digest(),
          item.approval().name(),
          item.gitRead(),
          item.runtime(),
          item.command() == null ? null : item.command().exitCode(),
          item.command() == null ? null : item.command().code(),
          item.callId(),
          item.basis(),
          item.approved());
    }
  }

  private void children(String op, List<LocalChildReport> before, List<LocalChildReport> current)
      throws SQLException {
    for (int i = 0; i < current.size(); i++) {
      LocalChildReport child = current.get(i);
      LocalChildReport old = i < before.size() ? before.get(i) : null;
      if (child.equals(old)) {
        continue;
      }
      ModelTokenUsage usage = child.usage();
      update(
          db,
          """
          INSERT INTO children(conversation_id,operation_id,child_id,ordinal,title,status,requests,settled,
            input_tokens,output_tokens,cached_tokens,error_code,call_id,fingerprint,job_id,wake_id,iteration)
          VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
          ON CONFLICT(conversation_id,child_id) DO UPDATE SET
            status=excluded.status,requests=excluded.requests,settled=excluded.settled,
            input_tokens=excluded.input_tokens,output_tokens=excluded.output_tokens,cached_tokens=excluded.cached_tokens,
            error_code=excluded.error_code,job_id=excluded.job_id,wake_id=excluded.wake_id,iteration=excluded.iteration
          """,
          conversation,
          op,
          child.childId(),
          child.ordinal(),
          child.title(),
          child.status(),
          child.requests(),
          child.settled(),
          usage == null ? null : usage.inputTokens(),
          usage == null ? null : usage.outputTokens(),
          usage == null ? null : usage.cachedTokens(),
          child.errorCode(),
          child.callId(),
          child.fingerprint(),
          child.jobId(),
          child.wakeId(),
          child.iteration());
      steps(op, child.childId(), old == null ? List.of() : old.steps(), child.steps());
    }
  }
}
