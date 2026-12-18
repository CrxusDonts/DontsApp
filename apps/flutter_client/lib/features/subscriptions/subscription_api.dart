import '../../data/api_client.dart';
import 'subscription_models.dart';

class SubscriptionApi {
  const SubscriptionApi(this.client);
  final ApiClient client;
  static const _base = '/api/v1/subscriptions';

  String _entry(String id) => '$_base/entries/${Uri.encodeComponent(id)}';
  String _source(String id) => '$_base/sources/${Uri.encodeComponent(id)}';
  String _group(String id) => '$_base/groups/${Uri.encodeComponent(id)}';

  Future<SubscriptionOverview> overview() async =>
      SubscriptionOverview.fromJson(
        await client.get(_base) as SubscriptionJson,
      );

  Future<List<SubscriptionCandidate>> discover(String url) async {
    final json =
        await client.post('$_base/discover', data: {'url': url})
            as SubscriptionJson;
    return (json['candidates'] as List)
        .cast<SubscriptionJson>()
        .map(SubscriptionCandidate.fromJson)
        .toList();
  }

  Future<SubscriptionSource> subscribe(String feedUrl, String? groupId) async =>
      SubscriptionSource.fromJson(
        await client.post(
              '$_base/sources',
              data: {'feedUrl': feedUrl, 'groupId': ?groupId},
            )
            as SubscriptionJson,
      );

  Future<SubscriptionSource> moveSource(String id, String? groupId) =>
      _updateSource(id, {'groupId': groupId});

  Future<SubscriptionSource> renameSource(String id, String? title) =>
      _updateSource(id, {'title': title});

  Future<SubscriptionSource> setSourceActive(String id, bool active) =>
      _updateSource(id, {'active': active});

  Future<void> deleteSource(String id) => client.delete(_source(id));

  Future<SubscriptionSource> _updateSource(
    String id,
    SubscriptionJson patch,
  ) async => SubscriptionSource.fromJson(
    await client.patch(_source(id), data: patch) as SubscriptionJson,
  );

  Future<SubscriptionGroup> saveGroup(String name, {String? id}) async {
    final data = {'name': name};
    final json = id == null
        ? await client.post('$_base/groups', data: data)
        : await client.patch(_group(id), data: data);
    return SubscriptionGroup.fromJson(json as SubscriptionJson);
  }

  Future<void> deleteGroup(String id) => client.delete(_group(id));

  Future<int> refresh(String? sourceId) async => _count(
    await client.post('$_base/refresh', data: {'sourceId': ?sourceId}),
  );

  Map<String, dynamic> _scope(
    SubscriptionScope scope,
    SubscriptionView view, {
    String? query,
  }) {
    final trimmed = query?.trim();
    return {
      'view': view.name,
      'sourceId': ?scope.sourceId,
      'groupId': ?scope.groupId,
      if (scope.archived) 'archived': true,
      if (trimmed != null && trimmed.isNotEmpty) 'q': trimmed,
    };
  }

  Future<SubscriptionPage> entries(
    SubscriptionScope scope,
    SubscriptionView view, {
    String? query,
    String? cursor,
  }) async {
    final json =
        await client.get(
              '$_base/entries',
              query: {
                ..._scope(scope, view, query: query),
                'cursor': ?cursor,
              },
            )
            as SubscriptionJson;
    final items = (json['items'] as List).cast<SubscriptionJson>();
    return (
      items: items.map(SubscriptionEntry.fromJson).toList(),
      nextCursor: json['nextCursor'] as String?,
    );
  }

  Future<SubscriptionDetail> detail(String id) async =>
      SubscriptionDetail.fromJson(
        await client.get(_entry(id)) as SubscriptionJson,
      );

  Future<SubscriptionEntry> updateEntry(
    String id, {
    bool? read,
    bool? starred,
  }) async => SubscriptionEntry.fromJson(
    await client.patch(_entry(id), data: {'read': ?read, 'starred': ?starred})
        as SubscriptionJson,
  );

  Future<SubscriptionDetail> extract(String id) async =>
      SubscriptionDetail.fromJson(
        await client.post('${_entry(id)}/extract') as SubscriptionJson,
      );

  Future<SubscriptionSaved> save(
    SubscriptionDetail detail, {
    required bool extracted,
    String? excerpt,
  }) async {
    final json =
        await client.post(
              '${_entry(detail.entry.id)}/save',
              data: {
                'version': detail.version,
                'contentSource': extracted ? 'extracted' : 'feed',
                'excerpt': ?excerpt,
              },
            )
            as SubscriptionJson;
    return (
      captureId: json['captureId'] as String,
      trashed: json['trashed'] as bool,
    );
  }

  Future<SubscriptionBatch> previewBatch(
    SubscriptionScope scope,
    SubscriptionView view, {
    String? query,
  }) async {
    final json =
        await client.post(
              '$_base/read-batches',
              data: _scope(scope, view, query: query),
            )
            as SubscriptionJson;
    return (id: json['id'] as String, count: json['count'] as int);
  }

  Future<int> applyBatch(String id) async => _count(
    await client.post('$_base/read-batches/${Uri.encodeComponent(id)}/apply'),
  );

  Future<int> undoBatch(String id) async => _count(
    await client.post('$_base/read-batches/${Uri.encodeComponent(id)}/undo'),
  );

  Future<SubscriptionOpmlExport> exportOpml() async {
    final json = await client.get('$_base/opml') as SubscriptionJson;
    return (
      opmlXml: json['opmlXml'] as String,
      sourceCount: json['sourceCount'] as int,
    );
  }

  Future<SubscriptionOpmlImportResult> importOpml(String opmlXml) async {
    final json =
        await client.post('$_base/opml/import', data: {'opmlXml': opmlXml})
            as SubscriptionJson;
    final failed = (json['failed'] as List).cast<SubscriptionJson>().map((row) {
      return (
        title: row['title'] as String,
        feedUrl: row['feedUrl'] as String,
        reason: row['reason'] as String,
      );
    }).toList();
    return (
      total: json['total'] as int,
      added: json['added'] as int,
      reactivated: json['reactivated'] as int,
      skipped: json['skipped'] as int,
      failed: failed,
    );
  }

  int _count(Object? json) => (json as SubscriptionJson)['count'] as int;
}
