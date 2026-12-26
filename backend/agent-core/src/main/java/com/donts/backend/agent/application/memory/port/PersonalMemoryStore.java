package com.donts.backend.agent.application.memory.port;

import com.donts.backend.agent.application.memory.dto.MemorySettings;
import com.donts.backend.agent.application.memory.dto.PersonalMemory;
import com.donts.backend.agent.application.memory.dto.PreferenceEvidence;
import com.donts.backend.agent.application.memory.dto.PreferenceListPage;
import com.donts.backend.agent.application.memory.dto.PreferenceOutcome;
import com.donts.backend.agent.application.memory.dto.PreferenceReceipt;
import com.donts.backend.agent.application.task.dto.RunLease;
import java.util.List;

public interface PersonalMemoryStore extends MemoryRecall {
  /** 已由宿主限定账号与项目的查询。业务规则不得选择或扩大查询范围。 */
  interface Scope {
    PersonalMemory byTopic(String key);

    boolean hasContent(String scope, String normalized, String except);

    int activeCount();
  }

  List<PersonalMemory> list(String owner);

  PersonalMemory correct(String owner, String operation, String id, long revision, String content);

  PersonalMemory revoke(String owner, String operation, String id, long revision);

  int clear(String owner, String operation);

  MemorySettings settings(String owner);

  MemorySettings settings(String owner, String operation, long revision, boolean enabled);

  PreferenceListPage listActive(RunLease lease, String query, int offset, int limit);

  PreferenceOutcome observe(RunLease lease, PreferenceEvidence evidence);

  PreferenceReceipt observeReceipt(RunLease lease, PreferenceEvidence evidence);

  PreferenceOutcome correct(RunLease lease, String id, long revision, PreferenceEvidence evidence);

  PreferenceReceipt correctReceipt(
      RunLease lease, String id, long revision, PreferenceEvidence evidence);

  PreferenceOutcome forget(RunLease lease, String id, long revision);

  PreferenceReceipt forgetReceipt(RunLease lease, String id, long revision);
}
