import '../../core/network/api_client.dart';
import 'repository_parser.dart';

class GeneralChatRepository {
  GeneralChatRepository(this._client);
  final ApiClient _client;

  Future<List<Map<String, dynamic>>> messages({int limit = 50, String? aroundMessageId, String? afterMessageId}) async {
    final response = await _client.getJson('/api/v1/chat/messages', query: {
      'limit': '$limit',
      if (aroundMessageId != null && aroundMessageId.isNotEmpty) 'around': aroundMessageId,
      if (afterMessageId != null && afterMessageId.isNotEmpty) 'after': afterMessageId,
    }, forceRefresh: true);
    return RepositoryParser.maps(response);
  }

  Future<List<Map<String, dynamic>>> sendBatch(List<Map<String, dynamic>> messages) async {
    final response = await _client.postJson('/api/v1/chat/messages/batch', body: {
      'messages': messages,
    });
    return RepositoryParser.maps(response);
  }

  Future<void> delete(String id) async {
    await _client.deleteJson('/api/v1/chat/messages/${Uri.encodeComponent(id)}');
  }

  Future<void> report(String id, {required String reason, String? details}) async {
    await _client.postJson('/api/v1/chat/messages/${Uri.encodeComponent(id)}/report', body: {
      'reason': reason,
      if (details != null && details.trim().isNotEmpty) 'details': details.trim(),
    });
  }
}
