package com.donts.backend.desktop;

import com.donts.backend.agent.domain.task.delegation.DelegationAdmission.Receipt;
import com.donts.backend.common.json.JsonUtils;
import java.util.List;

/**
 * 同一任务下的调用回执。复用旧分工的调用没有自己的子任务行，只保存指纹和至多三个有序标识。
 *
 * @param conversation 当前账号内的会话
 * @param task 含原回答及其全部后台接续的任务
 * @param call 主模型的委派调用号
 */
record SqliteDelegationCall(String conversation, String task, String call) {
  Receipt find(DesktopDatabase database) {
    return database.read(
        db -> {
          try (var query =
              db.prepareStatement(
                  """
                  SELECT fingerprint,child_ids FROM delegation_calls
                  WHERE conversation_id=? AND task_id=? AND call_id=?
                  """)) {
            DesktopDatabase.bind(query, conversation, task, call);
            try (var row = query.executeQuery()) {
              return row.next()
                  ? new Receipt(
                      row.getString(1),
                      List.of(JsonUtils.fromJson(row.getString(2), String[].class)))
                  : null;
            }
          }
        });
  }

  DesktopDatabase.Work<Void> append(Receipt receipt) {
    return db -> {
      DesktopDatabase.update(
          db,
          """
          INSERT INTO delegation_calls(conversation_id,task_id,call_id,fingerprint,child_ids)
          VALUES(?,?,?,?,?)
          """,
          conversation,
          task,
          call,
          receipt.fingerprint(),
          JsonUtils.toJson(receipt.childIds()));
      return null;
    };
  }
}
