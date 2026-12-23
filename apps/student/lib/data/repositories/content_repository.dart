import '../../core/network/api_client.dart';
import '../models/content_item.dart';
import 'repository_parser.dart';

class ContentRepository {
  ContentRepository(this._client);

  final ApiClient _client;

  Future<List<ContentItem>> news({bool forceRefresh = false}) =>
      _list('/api/v1/public/news', forceRefresh: forceRefresh);

  Future<List<ContentItem>> activities({bool forceRefresh = false}) =>
      _list('/api/v1/public/activities', forceRefresh: forceRefresh);

  Future<List<ContentItem>> announcements({bool forceRefresh = false}) =>
      _list('/api/v1/public/announcements', forceRefresh: forceRefresh);

  Future<List<ContentItem>> events({bool forceRefresh = false}) =>
      _list('/api/v1/public/events', forceRefresh: forceRefresh);

  Future<List<ContentItem>> achievements({bool forceRefresh = false}) =>
      _list('/api/v1/public/achievements', forceRefresh: forceRefresh);

  static const pageSize = 20;

  static const newsPath = '/api/v1/public/news';
  static const achievementsPath = '/api/v1/public/achievements';
  static const activitiesPath = '/api/v1/public/activities';

  /// One page of the feed at [path], starting at [offset].
  Future<List<ContentItem>> page(
    String path, {
    int offset = 0,
    bool forceRefresh = false,
  }) =>
      _list(
        path,
        query: {'limit': '$pageSize', 'offset': '$offset'},
        forceRefresh: forceRefresh,
      );

  Future<ContentItem> detail(String type, String id) async {
    final json = await _client.getJson(
      '/api/v1/public/${_publicRoute(type)}/$id',
      cacheTtl: const Duration(seconds: 20),
      forceRefresh: true,
    );
    return ContentItem.fromJson(RepositoryParser.map(json));
  }

  String _publicRoute(String type) => switch (type) {
        'activity' => 'activities',
        'achievement' => 'achievements',
        _ => type,
      };

  Future<List<ContentItem>> _list(
    String path, {
    required bool forceRefresh,
    Map<String, String>? query,
  }) async {
    final json = await _client.getJson(
      path,
      query: query,
      cacheTtl: const Duration(minutes: 3),
      forceRefresh: forceRefresh,
    );
    return RepositoryParser.maps(json)
        .map(ContentItem.fromJson)
        .toList(growable: false);
  }
}
