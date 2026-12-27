package com.donts.backend.agent;

import static org.assertj.core.api.Assertions.assertThat;

import com.donts.backend.agent.application.conversation.CompactionTranscriptFormatter;
import com.donts.backend.agent.application.conversation.cloud.ConversationHistory;
import com.donts.backend.agent.application.conversation.cloud.dto.ConversationCompactionRecord;
import com.donts.backend.agent.application.conversation.cloud.dto.ConversationMessageView;
import com.donts.backend.agent.application.conversation.dto.CompactableHistory;
import com.donts.backend.agent.application.task.cloud.dto.TaskView;
import com.donts.backend.agent.domain.task.model.ConversationExchange;
import java.time.Instant;
import java.util.List;
import java.util.stream.IntStream;
import org.junit.jupiter.api.Test;

class ConversationHistoryTest {
  @Test
  void freezesOnlyTerminalActualExplanationsAndNeverInventsMissingReasons() {
    var done = TaskView.builder().id("done").goal("问题").status("completed").answer("答案").build();
    var blocked =
        TaskView.builder()
            .id("blocked")
            .goal("修改")
            .status("blocked")
            .answer("未能完成")
            .blocker("document_candidate_pending")
            .build();
    var cancelled = TaskView.builder().id("cancelled").goal("取消").status("cancelled").build();
    var pending =
        TaskView.builder().id("pending").goal("等待").status("waiting_confirmation").build();
    var result = ConversationHistory.freeze(List.of(done, blocked, cancelled, pending));
    assertThat(result.exchanges()).hasSize(3);
    assertThat(result.exchanges().get(1).answer()).isEqualTo("未能完成");
    assertThat(result.exchanges().get(1).status()).isEqualTo("blocked");
    assertThat(result.exchanges().get(2).answer()).isNull();
    assertThat(result.exchanges().get(2).reason()).isNull();
  }

  @Test
  void preservesAnActualInterruptedExplanationWithoutInventingOne() {
    var cancelled =
        TaskView.builder()
            .id("cancelled")
            .goal("中止")
            .status("cancelled")
            .currentText("已经读取但未保存")
            .build();
    var noOutput =
        TaskView.builder().id("empty").goal("无输出").status("blocked").currentText("").build();
    var result = ConversationHistory.freeze(List.of(cancelled, noOutput));
    assertThat(result.exchanges().getFirst().answer()).isEqualTo("已经读取但未保存");
    assertThat(result.exchanges().getLast().answer()).isNull();
  }

  @Test
  void excludesSupersededAndDisposedTasksFromFreezeAndCompaction() {
    var kept = TaskView.builder().id("t-1").goal("第一轮").status("completed").answer("回答一").build();
    var superseded =
        TaskView.builder()
            .id("t-2")
            .goal("被替换的旧问题")
            .status("completed")
            .answer("旧回答")
            .supersededByTaskId("t-3")
            .build();
    var removedQueued =
        TaskView.builder()
            .id("t-removed")
            .goal("已撤回排队")
            .status("cancelled")
            .queueDisposition("removed")
            .build();
    var replacement =
        TaskView.builder().id("t-3").goal("修改后的问题").status("completed").answer("新回答").build();

    var frozen = ConversationHistory.freeze(List.of(kept, superseded, removedQueued, replacement));
    assertThat(frozen.exchanges())
        .extracting(exchange -> exchange.question())
        .containsExactly("第一轮", "修改后的问题");

    var compactable =
        ConversationHistory.collectForCompaction(
            List.of(), List.of(kept, superseded, removedQueued, replacement), null);
    assertThat(compactable.exchanges())
        .extracting(exchange -> exchange.question())
        .containsExactly("第一轮", "修改后的问题");
    assertThat(compactable.anchorTaskId()).isEqualTo("t-3");
  }

  @Test
  void completedWakeKeepsOriginalAndIntermediateTurnsInActualOrder() {
    var first = Instant.parse("2026-12-26T09:00:00Z");
    var parent =
        TaskView.builder()
            .id("parent")
            .goal("安排复核")
            .status("completed")
            .createdAt(first)
            .wakeStartedAt(first.plusSeconds(40))
            .answer("复核结果")
            .build();
    var other =
        TaskView.builder()
            .id("other")
            .goal("查看状态")
            .status("completed")
            .createdAt(first.plusSeconds(20))
            .answer("正在复核")
            .build();
    var receipt =
        ConversationMessageView.builder()
            .role("assistant")
            .kind("background_reply")
            .linkedTaskId("parent")
            .createdAt(first.plusSeconds(10))
            .content("已分工")
            .build();
    var tasks = List.of(parent, other);
    var sources = List.of(receipt);
    var frozen = ConversationHistory.freeze(sources, tasks);
    assertThat(frozen.exchanges())
        .extracting(ConversationExchange::question)
        .containsExactly("安排复核", "查看状态", null);
    assertThat(frozen.exchanges())
        .extracting(ConversationExchange::answer)
        .containsExactly("已分工", "正在复核", "复核结果");
    var compactable = ConversationHistory.collectForCompaction(sources, tasks, null);
    assertThat(compactable.exchanges()).isEqualTo(frozen.exchanges());
    var earlier =
        ConversationCompactionRecord.builder()
            .anchorTaskId("other")
            .summaryText("已安排复核")
            .createdAt(first.plusSeconds(30))
            .build();
    var resumed = ConversationHistory.freeze(sources, tasks, earlier);
    assertThat(resumed.exchanges()).containsExactly(frozen.exchanges().getLast());
  }

  @Test
  void compactLongHistoryKeepsNewestGoalAndDisclosesOmittedTurnsInTheSavedSummary() {
    var exchanges =
        IntStream.rangeClosed(1, 24)
            .mapToObj(
                i -> new ConversationExchange("task-" + i, "目标[" + i + "]", "长".repeat(11_000)))
            .toList();
    var slice = new CompactableHistory("前序摘要", exchanges, "task-24", null, "task-24");
    var transcript = CompactionTranscriptFormatter.formatSourceTranscript(slice);
    assertThat(transcript.text())
        .hasSizeLessThanOrEqualTo(200_000)
        .containsSubsequence("前序摘要", "省略", "目标[23]", "目标[24]")
        .doesNotContain("目标[1]");
    assertThat(transcript.summary("最新目标已记录")).contains("省略", "最新目标已记录");
  }
}
