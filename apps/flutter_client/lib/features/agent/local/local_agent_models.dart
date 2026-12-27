import 'package:flutter/foundation.dart';

import '../agent_effort_options.dart';
import '../agent_model_profiles.dart';
import 'local_agent_process.dart';

/// Immutable reference to the account configuration selected for a turn.
/// The local host needs model limits for context sizing, never the service URL,
/// provider credentials or the app's authentication header.
typedef LocalModel = ({
  String profileId,
  String version,
  String modelName,
  String apiStyle,
  LocalModelEfforts effectiveSupportedEfforts,
  int maxOutputTokens,
  int requestTimeoutSeconds,
  String outputCapSource,
  String? reasoningEffort,
  int? contextWindowTokens,
});

/// Resume targets are compared by value across separate JSON replies. An
/// ordinary Dart list would give otherwise identical targets different keys.
@immutable
final class LocalModelEfforts {
  const LocalModelEfforts._(this.values);

  factory LocalModelEfforts.read(Object? data) {
    if (data == null) return const LocalModelEfforts._([]);
    if (data is! List || !data.every(agentEffortOrder.contains)) {
      throw const LocalAgentFailure('incompatible');
    }
    return LocalModelEfforts._(List<String>.unmodifiable(data));
  }

  final List<String> values;

  @override
  bool operator ==(Object other) =>
      other is LocalModelEfforts && listEquals(values, other.values);

  @override
  int get hashCode => Object.hashAll(values);
}

LocalModel readLocalModel(Object? data) {
  if (data
      case {
        'profileId': final String id,
        'version': final String version,
        'modelName': final String name,
        'apiStyle': final String style,
        'options': final LocalPayload options,
      }
      when id.isNotEmpty &&
          version.isNotEmpty &&
          name.isNotEmpty &&
          (style == 'responses' || style == 'gemini')) {
    if (options case {
      'maxOutputTokens': final int output,
      'requestTimeoutSeconds': final int timeout,
      'outputCapSource': final String source,
    }) {
      return (
        profileId: id,
        version: version,
        modelName: name,
        apiStyle: style,
        effectiveSupportedEfforts: LocalModelEfforts.read(
          data['effectiveSupportedEfforts'],
        ),
        maxOutputTokens: output,
        requestTimeoutSeconds: timeout,
        outputCapSource: source,
        reasoningEffort: options['reasoningEffort'] as String?,
        contextWindowTokens: options['contextWindowTokens'] as int?,
      );
    }
  }
  throw const LocalAgentFailure('incompatible');
}

extension LocalModelWire on LocalModel {
  LocalPayload toJson() => {
    'profileId': profileId,
    'version': version,
    'modelName': modelName,
    'apiStyle': apiStyle,
    'effectiveSupportedEfforts': effectiveSupportedEfforts.values,
    'options': {
      'maxOutputTokens': maxOutputTokens,
      'requestTimeoutSeconds': requestTimeoutSeconds,
      'outputCapSource': outputCapSource,
      'reasoningEffort': ?reasoningEffort,
      'contextWindowTokens': ?contextWindowTokens,
    },
  };
}

extension LocalAccountProfiles on AgentModelCatalogSource {
  LocalPayload? profile(String? id) =>
      availableAgentProfiles(catalog).where((p) => p['id'] == id).firstOrNull;

  LocalModel bind(String id, {String? effort}) {
    final selected = profile(id);
    if (selected == null) throw const LocalAgentFailure('model_changed');
    final supported = resolveProfileEffectiveEfforts(selected).efforts;
    return readLocalModel({
      'profileId': id,
      'version': selected['configurationVersionId'],
      'modelName': selected['modelName'],
      'apiStyle': selected['providerApiStyle'],
      'effectiveSupportedEfforts': selected['effectiveSupportedEfforts'],
      'options': {
        ...selected['options'] as LocalPayload,
        if (effort != null && supported.contains(effort))
          'reasoningEffort': effort,
      },
    });
  }

  /// A changed default never redirects an existing turn or a staged message.
  bool containsVersion(LocalModel target) {
    final selected = profile(target.profileId);
    return selected != null &&
        selected['configurationVersionId'] == target.version &&
        selected['modelName'] == target.modelName &&
        selected['providerApiStyle'] == target.apiStyle;
  }
}
