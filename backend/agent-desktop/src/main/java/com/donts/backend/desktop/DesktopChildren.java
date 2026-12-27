package com.donts.backend.desktop;

import com.donts.backend.desktop.Conversation.Step;
import com.donts.backend.desktop.Conversation.Turn;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CancellationException;
import java.util.function.UnaryOperator;
import lombok.RequiredArgsConstructor;

/** 后台分工的本机投影。主回答交付后仍能更新，但每次都从原轮次取最新状态，提交后才发事件。 */
@RequiredArgsConstructor
final class DesktopChildren {
  /** 只使用原任务的写入边界，不另设分工锁。 */
  private final LocalRun run;

  DesktopChildReport get(String id) {
    return run.turn().children().stream()
        .filter(child -> child.childId().equals(id))
        .findFirst()
        .orElseThrow(() -> new DesktopFailure("child_expired"));
  }

  void admit(List<DesktopChildReport> batch, DesktopDatabase.Work<Void> receipt) {
    synchronized (run) {
      run.assertActive(run.lease());
      Turn turn = run.snapshot();
      List<DesktopChildReport> entries = new ArrayList<>(turn.children());
      entries.addAll(batch);
      Turn admitted = turn.toBuilder().children(entries).build();
      run.persist(admitted, receipt);
      batch.forEach(this::emit);
    }
  }

  void update(String id, UnaryOperator<DesktopChildReport> update) {
    synchronized (run) {
      if (run.isDetached()) {
        return;
      }
      DesktopChildReport current = get(id);
      save(current, update.apply(current));
    }
  }

  private void save(DesktopChildReport current, DesktopChildReport next) {
    if (current.equals(next)) {
      return;
    }
    Turn turn = run.snapshot();
    List<DesktopChildReport> entries = new ArrayList<>(turn.children());
    entries.set(entries.indexOf(current), next);
    Turn changed = turn.toBuilder().children(entries).build();
    run.persist(changed, null);
    if (!current.view().equals(next.view())) {
      emit(next);
    }
  }

  private void emit(DesktopChildReport child) {
    run.emit("child", Map.of("child", child.view()));
  }

  int startRead(String id, Step step) {
    synchronized (run) {
      run.requireWorking(run.lease());
      DesktopChildReport current = get(id);
      if (!current.running()) {
        throw new CancellationException();
      }
      List<Step> steps = new ArrayList<>(current.steps());
      steps.add(step);
      DesktopChildReport reading = current.toBuilder().steps(steps).build();
      save(current, reading);
      return steps.size() - 1;
    }
  }

  void finishRead(String id, int index, boolean ok) {
    update(
        id,
        child -> {
          if (!child.running()) {
            return child;
          }
          List<Step> steps = new ArrayList<>(child.steps());
          steps.set(index, steps.get(index).finish(ok));
          return child.toBuilder().steps(steps).build();
        });
  }
}
