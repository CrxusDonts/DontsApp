package com.donts.backend.agent.application.task;

import com.donts.backend.agent.application.task.dto.DelegatedAssignment;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import com.donts.backend.common.json.JsonUtils;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Function;
import lombok.Getter;
import org.apache.commons.lang3.StringUtils;

/** 在同一任务和目标修订内决定复用或新建分工。宿主负责锁定任务、验证授权及原子落盘。 */
public final class DelegationAdmission {
  /** 宿主已有的单项分工，不需要读取输入正文和结果。 */
  public interface Previous {
    String fingerprint();

    String status();
  }

  /** @param assignment 已校验的分工
   * @param fingerprint 目标、背景及角色的规范化指纹
   */
  public record Item(DelegatedAssignment assignment, String fingerprint) {}

  /** @param fingerprint 整批请求指纹
   * @param childIds 首次受理时按输入顺序绑定的分工标识
   */
  public record Receipt(String fingerprint, List<String> childIds) {
    public Receipt {
      childIds = List.copyOf(childIds);
    }
  }

  /** 原始模型调用标识。 */
  @Getter private final String callId;

  /** 顺序也是调用幂等契约的一部分。 */
  @Getter private final String fingerprint;

  /** 单批内每个指纹只能出现一次。 */
  private final List<Item> items;

  public DelegationAdmission(String callId, List<DelegatedAssignment> assignments) {
    if (StringUtils.isBlank(callId)
        || callId.codePointCount(0, callId.length()) > 200
        || callId.indexOf(0) >= 0
        || assignments == null
        || assignments.isEmpty()
        || assignments.size() > DelegatedAssignment.MAX_BATCH
        || assignments.stream().anyMatch(java.util.Objects::isNull)) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    this.callId = callId.strip();
    items =
        assignments.stream()
            .map(item -> new Item(item, DigestUtils.sha256Hex(JsonUtils.toJson(item))))
            .toList();
    List<String> keys = items.stream().map(Item::fingerprint).distinct().toList();
    if (keys.size() != items.size()) {
      throw new BusinessException(ErrorCode.INVALID_INPUT);
    }
    fingerprint = DigestUtils.sha256Hex(String.join("", keys));
  }

  /** 原调用始终指向原分工。新调用可以重派失败或已取消的项，成功结果与在途任务直接复用。 */
  public <T extends Previous> List<T> resolve(
      Map<String, T> current, Receipt receipt, Function<Item, T> create) {
    if (receipt != null) {
      if (!fingerprint.equals(receipt.fingerprint()) || receipt.childIds().size() != items.size()) {
        throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
      }
      List<T> original = new ArrayList<>();
      for (int i = 0; i < items.size(); i++) {
        T child = current.get(receipt.childIds().get(i));
        if (child == null || !items.get(i).fingerprint().equals(child.fingerprint())) {
          throw new BusinessException(ErrorCode.OPERATION_CONFLICT);
        }
        original.add(child);
      }
      return List.copyOf(original);
    }
    Map<String, T> usable = new HashMap<>();
    for (T child : current.values()) {
      if ("running".equals(child.status()) || "succeeded".equals(child.status())) {
        usable.put(child.fingerprint(), child);
      }
    }
    long additional =
        items.stream().filter(item -> !usable.containsKey(item.fingerprint())).count();
    if (current.size() + additional > DelegatedAssignment.MAX_PER_GOAL) {
      throw new BusinessException(ErrorCode.PAYLOAD_TOO_LARGE);
    }
    return items.stream()
        .map(item -> usable.computeIfAbsent(item.fingerprint(), ignored -> create.apply(item)))
        .toList();
  }
}
