package com.donts.backend.agent.application.model.cloud.port;

import com.donts.backend.agent.application.model.cloud.dto.ModelCatalogCursor;
import com.donts.backend.agent.application.model.cloud.dto.ModelCatalogHead;
import com.donts.backend.agent.application.model.cloud.dto.ModelProfileReceipt;
import com.donts.backend.agent.application.model.cloud.dto.ModelProviderRecord;
import com.donts.backend.agent.application.model.cloud.dto.ModelProviderView;
import com.donts.backend.agent.application.model.cloud.dto.ModelSelection;
import com.donts.backend.agent.application.model.dto.ModelConfiguration;
import com.donts.backend.agent.application.model.dto.ModelProfileView;
import java.util.List;
import java.util.Optional;

public interface ModelProfileStore {
  long lock(String owner);

  /** 在会话、版本和参数核验通过后登记本机发来的单次调用。 */
  void recordInvocation(String owner, String requestId, String modelName);

  /** 仅填入原账号、原请求的首份可信总用量。 */
  void settleInvocation(String owner, String requestId, long tokens);

  Optional<ModelProviderRecord> provider(String owner, String id);

  List<ModelProviderRecord> providers(String owner);

  List<ModelProfileView> providerProfiles(String owner, String provider);

  void insertProvider(ModelProviderRecord provider);

  void updateProvider(ModelProviderRecord provider);

  void updateProviderHead(ModelProviderRecord provider);

  void advance(String owner, long revision);

  Optional<String> providerOperationHash(String owner, String operation);

  Optional<ModelProviderView> providerOperationReceipt(String owner, String operation);

  void recordProviderOperation(
      String owner, String operation, String hash, ModelProviderView receipt);

  int activeCount(String owner);

  ModelCatalogHead head(String owner);

  List<ModelProfileView> list(String owner, String after, int limit);

  Optional<ModelCatalogCursor> cursor(String owner, String cursor);

  void insertCursor(String owner, String cursor, long revision, String after);

  long nextConfigurationRevision(String owner);

  Optional<ModelProfileView> find(String owner, String profileId);

  default Optional<String> apiStyle(String owner, String profileId) {
    return Optional.empty();
  }

  Optional<ModelConfiguration> configuration(String owner, String versionId);

  Optional<ModelProfileReceipt> operation(String owner, String operation);

  void save(
      String owner,
      long catalogRevision,
      ModelProfileView profile,
      ModelConfiguration configuration);

  void record(String owner, String operation, ModelProfileReceipt receipt);

  void selectDefault(String owner, ModelSelection selection, long catalogRevision);

  void archive(
      String owner, ModelProfileView profile, long catalogRevision, ModelSelection replacement);
}
