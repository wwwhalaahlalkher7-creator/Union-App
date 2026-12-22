import '../../core/network/api_client.dart';
import '../models/material_item.dart';
import 'repository_parser.dart';

class MaterialsRepository {
  MaterialsRepository(this._client);
  final ApiClient _client;

  Future<List<Map<String, dynamic>>> semesters() async {
    final json = await _client.getJson('/api/v1/semesters');
    return RepositoryParser.maps(json);
  }

  Future<List<Map<String, dynamic>>> subjects({required String semesterId}) async {
    final json = await _client.getJson(
      '/api/v1/subjects',
      query: {'semesterId': semesterId},
    );
    return RepositoryParser.maps(json);
  }

  Future<MaterialItem> getById(String materialId) async {
    final json = await _client.getJson(
      '/api/v1/materials/${Uri.encodeComponent(materialId)}',
      forceRefresh: true,
    );
    final data = json['data'] is Map
        ? Map<String, dynamic>.from(json['data'] as Map)
        : json;
    return MaterialItem.fromJson(data);
  }

  Future<List<MaterialItem>> exams({String? semesterId, String? subjectId}) async {
    final query = <String, String>{'limit': '500'};
    if (semesterId != null && semesterId.isNotEmpty) query['semesterId'] = semesterId;
    if (subjectId != null && subjectId.isNotEmpty) query['subjectId'] = subjectId;
    final json = await _client.getJson('/api/v1/exams', query: query, forceRefresh: true);
    return RepositoryParser.maps(json).map(MaterialItem.fromJson).toList(growable: false);
  }

  Future<List<MaterialItem>> list({String? semesterId, String? subjectId}) async {
    const pageSize = 100;
    const maxPages = 1000;
    final items = <MaterialItem>[];
    var offset = 0;

    for (var page = 0; page < maxPages; page++) {
      final query = <String, String>{
        'limit': '$pageSize',
        'offset': '$offset',
      };
      if (semesterId != null && semesterId.isNotEmpty) {
        query['semesterId'] = semesterId;
      }
      if (subjectId != null && subjectId.isNotEmpty) {
        query['subjectId'] = subjectId;
      }

      // Every page is network-first; ApiClient may still use that exact page's
      // persistent snapshot when offline, without silently truncating results.
      final json = await _client.getJson(
        '/api/v1/materials',
        query: query,
        forceRefresh: true,
      );
      final rows = RepositoryParser.maps(json);
      items.addAll(rows.map(MaterialItem.fromJson));

      final meta = json['meta'] is Map
          ? Map<String, dynamic>.from(json['meta'] as Map)
          : const <String, dynamic>{};
      final hasMore = meta['hasMore'] is bool
          ? meta['hasMore'] as bool
          : rows.length == pageSize;
      if (!hasMore || rows.isEmpty) {
        return items.toList(growable: false);
      }

      final nextOffset = int.tryParse(meta['nextOffset']?.toString() ?? '') ??
          (offset + rows.length);
      if (nextOffset <= offset) {
        throw const FormatException('Invalid materials pagination cursor.');
      }
      offset = nextOffset;
    }

    throw const FormatException(
      'The materials catalogue exceeded the supported pagination window.',
    );
  }
}
