package com.donts.testing.agent;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;

/** 同一组用户操作、模型脚本与业务断言。两个宿主只负责连接实际入口及读取落盘结果。 */
public interface ConversationContract {
  record Input(String operation, String text) {
    public Input(String text) {
      this(UUID.randomUUID().toString(), text);
    }
  }

  record Exchange(String operation, String task, String question, String answer) {}

  record Receipt(int compactedTurns, int summaryChars) {}

  record Charge(long requests, long inputTokens, long outputTokens) {}

  record Approval(
      String task, String operation, String id, String digest, String decision, String turnId) {}

  ContractModel script();

  String post(Input message) throws Exception;

  void expectConflict(Input changed) throws Exception;

  void reopen() throws Exception;

  List<Exchange> history() throws Exception;

  Receipt compact(String operation) throws Exception;

  String terminal(String task) throws Exception;

  Approval waiting(String task, String operation) throws Exception;

  void reopenForDecision(Approval approval) throws Exception;

  void approve(Approval approval, boolean replay) throws Exception;

  void cancel(Approval approval) throws Exception;

  Charge charge(String task) throws Exception;

  List<String> writes() throws Exception;

  void awaitWake(String task) throws Exception;

  @Test
  default void replayAfterReopenAndCompactionPreservesAllOriginalExchanges() throws Exception {
    List<Exchange> expected = new ArrayList<>();
    // 比桌面单页多一轮。第一页读不到最早的 operationId 仍必须在持久层去重。
    for (int index = 1; index <= 31; index++) {
      Input input = new Input("核对档案第 " + index + " 项");
      String answer = "归档编号 MC-" + (1000 + index);
      script().reply(answer);
      String task = post(input);
      assertThat(terminal(task)).isEqualTo("completed");
      expected.add(new Exchange(input.operation(), task, input.text(), answer));
    }
    assertThat(expected).extracting(Exchange::task).doesNotHaveDuplicates();
    reopen();
    Exchange first = expected.getFirst();
    assertThat(post(new Input(first.operation(), first.question()))).isEqualTo(first.task());
    expectConflict(new Input(first.operation(), "篡改已经受理的指令"));
    assertThat(history()).containsExactlyElementsOf(expected);
    assertThat(script().prompts()).hasSize(expected.size());

    String operation = UUID.randomUUID().toString();
    Receipt receipt = compact(operation);
    assertThat(receipt).isEqualTo(new Receipt(expected.size(), ContractModel.SUMMARY.length()));
    reopen();
    assertThat(compact(operation)).isEqualTo(receipt);
    assertThat(script().transcripts())
        .singleElement()
        .asString()
        .contains(first.question(), first.answer(), expected.getLast().answer());
    Input next = new Input("按交接决定继续核验");
    script().reply("核验通过");
    String task = post(next);
    assertThat(terminal(task)).isEqualTo("completed");
    assertThat(script().prompts().getLast())
        .contains(ContractModel.SUMMARY, next.text())
        .doesNotContain(first.answer(), expected.getLast().answer());
    expected.add(new Exchange(next.operation(), task, next.text(), "核验通过"));
    assertThat(history()).containsExactlyElementsOf(expected);
    assertThat(script().prompts()).hasSize(expected.size());
  }

  @Test
  default void approvalAndCancellationAreBoundToOneOperationAndRetainTheOriginalBudget()
      throws Exception {
    String accepted = "收录编号 CN-714";
    Input first = new Input("把“" + accepted + "”保存成新文档");
    script().write(accepted);
    String task = post(first);
    Approval approval = waiting(task, first.operation());
    assertThat(writes()).isEmpty();
    int beforeReopen = script().prompts().size();
    Charge reserved = charge(task);
    assertThat(reserved.requests()).isPositive();
    assertThat(reserved).isEqualTo(metered(beforeReopen));

    assertThat(post(first)).isEqualTo(task);
    reopenForDecision(approval);
    assertThat(script().prompts()).hasSize(beforeReopen);
    assertThat(charge(task)).isEqualTo(reserved);
    assertThat(writes()).isEmpty();
    approve(approval, false);
    assertThat(terminal(task)).isEqualTo("completed");
    Charge settled = charge(task);
    // 模型脚本已交出写入调用，批准后只需读取一次结果并作答。
    assertThat(script().prompts()).hasSize(beforeReopen + 1);
    assertThat(settled).isEqualTo(metered(beforeReopen + 1));
    assertThat(writes()).containsExactly(accepted);
    approve(approval, true);
    assertThat(charge(task)).isEqualTo(settled);
    assertThat(writes()).containsExactly(accepted);
    reopen();
    assertThat(post(first)).isEqualTo(task);
    assertThat(charge(task)).isEqualTo(settled);
    assertThat(script().prompts()).hasSize(beforeReopen + 1);
    assertThat(writes()).containsExactly(accepted);

    // 前一轮的决定迟到，不能越权批准当前回合。取消也不得撤销已经成功的第一项。
    String cancelled = "撤销编号 CN-715";
    Input second = new Input("把“" + cancelled + "”保存成新文档");
    script().write(cancelled);
    String laterTask = post(second);
    assertThat(laterTask).isNotEqualTo(task);
    Approval later = waiting(laterTask, second.operation());
    assertThat(later.id()).isNotEqualTo(approval.id());
    assertThat(later.turnId()).isNotEqualTo(approval.turnId());
    int calls = script().prompts().size();
    Charge beforeCancellation = charge(laterTask);
    approve(approval, true);
    assertThat(writes()).containsExactly(accepted);
    cancel(later);
    assertThat(terminal(laterTask)).isEqualTo("cancelled");
    assertThat(script().prompts()).hasSize(calls);
    assertThat(charge(laterTask)).isEqualTo(beforeCancellation);
    reopen();
    assertThat(post(second)).isEqualTo(laterTask);
    assertThat(charge(task)).isEqualTo(settled);
    assertThat(charge(laterTask)).isEqualTo(beforeCancellation);
    assertThat(writes()).containsExactly(accepted);
    assertThat(history()).extracting(Exchange::task).containsExactly(task, laterTask);
    assertThat(script().prompts()).hasSize(calls);
  }

  @Test
  default void backgroundResultContinuesTheOriginalTaskAfterAnInterveningQuestion()
      throws Exception {
    Input first = new Input("在后台核实蓝本并告诉我结果");
    Runnable completeReader = script().delegate("核对蓝本编号", "蓝本编号 GW-907", "已交给后台核实");
    String parent = post(first);
    assertThat(terminal(parent)).isEqualTo("completed");

    Input middle = new Input("中间问题：会议几点开始");
    script().reply("会议十点开始");
    String other = post(middle);
    assertThat(other).isNotEqualTo(parent);
    assertThat(terminal(other)).isEqualTo("completed");
    assertThat(charge(other)).isEqualTo(metered(1));

    script().reply("已确认 GW-907");
    completeReader.run();
    awaitWake(parent);
    assertThat(terminal(parent)).isEqualTo("completed");
    assertThat(script().prompts().getLast())
        .contains(first.text(), "已交给后台核实", "蓝本编号 GW-907")
        .doesNotContain(middle.text(), "会议十点开始");
    assertThat(script().prompts()).hasSize(5);
    assertThat(charge(parent)).isEqualTo(metered(4));
    assertThat(charge(other)).isEqualTo(metered(1));
    reopen();
    assertThat(post(first)).isEqualTo(parent);
    var saved = history();
    assertThat(saved).hasSize(3);
    assertThat(saved.getFirst())
        .isEqualTo(new Exchange(first.operation(), parent, first.text(), "已交给后台核实"));
    assertThat(saved.get(1))
        .isEqualTo(new Exchange(middle.operation(), other, middle.text(), "会议十点开始"));
    Exchange continuation = saved.getLast();
    assertThat(continuation.operation())
        .isNotBlank()
        .isNotIn(first.operation(), middle.operation());
    assertThat(continuation.task()).isEqualTo(parent);
    assertThat(continuation.question()).isNull();
    assertThat(continuation.answer()).isEqualTo("已确认 GW-907");
    assertThat(script().prompts()).hasSize(5);
    assertThat(compact(UUID.randomUUID().toString()).compactedTurns()).isEqualTo(3);
    assertThat(script().transcripts())
        .singleElement()
        .asString()
        .containsSubsequence(first.text(), "已交给后台核实", middle.text(), "会议十点开始", "已确认 GW-907")
        .containsOnlyOnce(first.text());
  }

  @Test
  default void secondWakeRetainsBothBatchesAcrossAnInterveningQuestion() throws Exception {
    Input original = new Input("先核对蓝本编号，再查签发月份，最后一起汇报");
    String first = "已请同事核对编号";
    String second = "已收到第一项，等待第二项";
    String number = "蓝本编号 GW-907";
    String month = "签发月份 2024-03";
    Runnable completeNumber = script().delegate("核对蓝本编号", number, first);
    String parent = post(original);
    assertThat(terminal(parent)).isEqualTo("completed");

    // 第一批证据只存在于主执行上下文，不能靠复述上一条答复找回。
    Runnable completeMonth = script().delegate("查询签发月份", month, second);
    completeNumber.run();
    awaitWake(parent);
    assertThat(terminal(parent)).isEqualTo("completed");
    assertThat(script().prompts())
        .anySatisfy(prompt -> assertThat(prompt).contains(original.text(), number));

    Input question = new Input("中间问题：下一班船几点出发");
    String departure = "明天八点开船";
    script().reply(departure);
    String other = post(question);
    assertThat(other).isNotEqualTo(parent);
    assertThat(terminal(other)).isEqualTo("completed");
    assertThat(charge(other)).isEqualTo(metered(1));

    String report = "编号和签发月份均已核实";
    script().reply(report);
    completeMonth.run();
    awaitWake(parent);
    assertThat(terminal(parent)).isEqualTo("completed");
    assertThat(script().prompts().getLast())
        .contains(original.text(), number, second, month)
        .doesNotContain(question.text(), departure);
    assertThat(script().prompts()).hasSize(8);
    assertThat(charge(parent)).isEqualTo(metered(7));
    assertThat(charge(other)).isEqualTo(metered(1));

    reopen();
    assertThat(post(original)).isEqualTo(parent);
    assertThat(script().prompts()).hasSize(8);
    assertThat(compact(UUID.randomUUID().toString()).compactedTurns()).isEqualTo(4);
    assertThat(script().transcripts())
        .singleElement()
        .asString()
        .containsSubsequence(original.text(), first, second, question.text(), departure, report)
        .containsOnlyOnce(original.text());
  }

  @Test
  default void askingForAnAlreadyConsumedResultReturnsTheEvidenceWithoutAnotherWorker()
      throws Exception {
    Input original = new Input("查明原始记录编号，完成后告诉我");
    Runnable complete = script().delegate("查原始编号", "记录编号 WS-142", "正在查原始编号");
    String parent = post(original);
    assertThat(terminal(parent)).isEqualTo("completed");

    // 接续时主模型换了调用号和首尾空白，仍是同一授权周期内已经完成的工作。
    script().delegate("  查原始编号  ", "重复请求不应发出", "已核实 WS-142").run();
    complete.run();
    awaitWake(parent);
    assertThat(terminal(parent)).isEqualTo("completed");
    assertThat(script().prompts().getLast())
        .contains("本次没有新派分工", "记录编号 WS-142", "truncated")
        .doesNotContain("重复请求不应发出");
    assertThat(charge(parent)).isEqualTo(metered(5));
    reopen();
    assertThat(post(original)).isEqualTo(parent);
    assertThat(history()).extracting(Exchange::answer).containsExactly("正在查原始编号", "已核实 WS-142");
    assertThat(script().prompts()).hasSize(5);
  }

  private static Charge metered(long attempts) {
    return new Charge(attempts, attempts * 10, attempts * 5);
  }
}
