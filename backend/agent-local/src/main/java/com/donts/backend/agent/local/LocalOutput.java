package com.donts.backend.agent.local;

import com.donts.backend.agent.application.task.dto.RunLease;
import com.donts.backend.agent.application.task.port.AnswerControl;
import com.donts.backend.agent.application.task.port.StreamSink;
import java.time.Duration;
import java.util.Map;

/** 本轮可见回答。模型回调与停止、审批共用本轮的锁，私有思考只转换为一次状态提示。 */
final class LocalOutput implements StreamSink, AnswerControl {
  /** 连续输出时最多每半秒保存一次快照，控制事件之前另行刷新。 */
  private static final long SAVE_INTERVAL = Duration.ofMillis(500).toNanos();

  /** 持有本轮的执行权、输出顺序与持久化边界。 */
  private final LocalRun run;

  /** 尚未持久化的片段和已恢复的正文。 */
  private final StringBuilder text;

  /** 两段正文之间只发送一次思考状态。 */
  private boolean thinking;

  LocalOutput(LocalRun run, String answer) {
    this.run = run;
    text = new StringBuilder(answer);
  }

  String text() {
    return text.toString();
  }

  @Override
  public void accept(String delta) {
    synchronized (run) {
      run.assertActive(run.lease());
      if (delta == null || delta.isEmpty()) {
        return;
      }
      text.append(delta);
      thinking = false;
      if (System.nanoTime() - run.getSavedAt() >= SAVE_INTERVAL) {
        flush();
      }
      run.emit("delta", Map.of("text", delta));
    }
  }

  @Override
  public void thinking(String ignored) {
    synchronized (run) {
      if (!thinking && run.keepRunning()) {
        run.execution().progress(run.lease(), "thinking");
        thinking = true;
      }
    }
  }

  @Override
  public void boundary() {
    synchronized (run) {
      flush();
    }
  }

  private void flush() {
    if (run.keepRunning() && !run.turn().answer().contentEquals(text)) {
      run.persist(run.snapshot(), null);
    }
  }

  @Override
  public void retryAnswer(RunLease current) {
    synchronized (run) {
      run.assertActive(current);
      flush();
    }
  }

  @Override
  public void discardAnswer(RunLease current) {
    synchronized (run) {
      run.assertActive(current);
      replace("");
      flush();
    }
  }

  /** 主循环撤回候选或提交最终答复时，按原轮次修正已显示的增量。 */
  void replace(String value) {
    if (!value.contentEquals(text)) {
      text.setLength(0);
      text.append(value);
      run.emit("reset", Map.of("text", value));
    }
  }
}
