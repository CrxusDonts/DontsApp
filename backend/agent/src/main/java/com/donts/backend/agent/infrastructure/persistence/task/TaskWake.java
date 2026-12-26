package com.donts.backend.agent.infrastructure.persistence.task;

import com.donts.backend.agent.application.conversation.dto.ConversationMessageView;
import com.donts.backend.agent.application.task.dto.BackgroundCompletion;
import com.donts.backend.agent.application.task.dto.BackgroundCompletion.Outcome;
import com.donts.backend.agent.application.task.dto.TaskRunBinding;
import com.donts.backend.agent.domain.task.model.TaskStatus;
import com.donts.backend.agent.infrastructure.persistence.conversation.ConversationMapper;
import com.donts.backend.agent.infrastructure.persistence.conversation.ConversationMessageRow;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.identity.api.ExecutionIdentity;
import com.donts.backend.identity.api.ExecutionIdentity.SessionReference;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;

/** 原任务在同一目标与预算周期下接纳一组分工结果。每个子项最多归属于一次主回合。 */
@Component
@RequiredArgsConstructor
public class TaskWake {
  /** 业务分工结果与原任务的归属条件。 */
  private final TaskWakeMapper mapper;

  /** 开始接续时重新核验原始设备会话。 */
  private final ExecutionIdentity identity;

  /** 先前主回答的独立助手消息。 */
  private final ConversationMapper messages;

  /** 任一分工未结束时等待其框架完成通知；全部失败或取消不能触发新的主运行。 */
  public String ready(String owner, String task) {
    return key(mapper.outcomes(owner, task, null));
  }

  private static String key(List<Outcome> items) {
    return BackgroundCompletion.ready(items) ? BackgroundCompletion.requestId(items) : null;
  }

  /** 调用方已锁定会话，且会在本事务内执行新代次绑定。 */
  boolean begin(TaskRunBinding binding, TaskRow row) {
    if (!TaskStatus.COMPLETED.getCode().equals(row.getStatus())
        || row.getGoalRevision() != binding.wakeGoalRevision()
        || !identity.isActive(new SessionReference(row.getOwnerId(), row.getSessionDigest()))) {
      return false;
    }
    List<Outcome> items = mapper.outcomes(row.getOwnerId(), row.getId(), null);
    if (!binding.wakeId().equals(key(items))) {
      return false;
    }
    mapper.archive(binding);
    if (mapper.consume(binding, items) != items.size()) {
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    return true;
  }

  BackgroundCompletion load(TaskRow row) {
    if (row.getWakeId() == null) {
      return null;
    }
    List<Outcome> items = mapper.outcomes(row.getOwnerId(), row.getId(), row.getWakeId());
    if (items.isEmpty()) {
      if (mapper.revised(row.getOwnerId(), row.getId(), row.getWakeId(), row.getGoalRevision())) {
        return null;
      }
      // 原目标的接续证据缺失或授权不符，绝不能退化成无证据的普通主运行。
      throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
    }
    ConversationMessageView archive = previous(row, row.getWakeId());
    return new BackgroundCompletion(
        row.getWakeId(), archive == null ? null : archive.content(), items);
  }

  ConversationMessageView previous(TaskRow row, String wakeId) {
    ConversationMessageRow message =
        messages.findMessageById(row.getOwnerId(), row.getConversationId(), wakeId);
    return message == null ? null : message.view();
  }
}
