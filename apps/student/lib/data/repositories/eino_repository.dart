import 'dart:async';
import 'dart:convert';

import '../../core/network/api_client.dart';

class EinoRepository {
  EinoRepository(this._client);

  final ApiClient _client;

  /// Incremental chat response over SSE. Each delta is plain visible text;
  /// the final event carries the authoritative sanitized message and actions.
  Stream<EinoChatStreamEvent> chatStream({required String prompt, String context = '', String? conversationId}) async* {
    final chunks = await _client.postSseJson('/api/v1/eino/chat/stream', body: {
      'message': prompt,
      'stream': true,
      if (context.trim().isNotEmpty) 'context': context,
      if (conversationId != null && conversationId.trim().isNotEmpty) 'conversationId': conversationId,
    });
    var buffer = '';
    var completed = false;

    EinoChatStreamEvent? decodeRecord(String record) {
      var eventName = 'message';
      final dataLines = <String>[];
      for (final line in record.split('\n')) {
        if (line.startsWith('event:')) {
          eventName = line.substring(6).trim();
        } else if (line.startsWith('data:')) {
          dataLines.add(line.substring(5).trimLeft());
        }
      }
      if (dataLines.isEmpty) return null;
      final raw = dataLines.join('\n');
      dynamic decoded;
      try { decoded = jsonDecode(raw); } catch (_) { return null; }
      final data = decoded is Map ? Map<String, dynamic>.from(decoded) : <String, dynamic>{};
      switch (eventName) {
        case 'start':
          return EinoChatStreamEvent(type: 'start', provider: data['provider']?.toString(), model: data['model']?.toString());
        case 'delta':
          final text = data['text']?.toString() ?? '';
          return text.isEmpty ? null : EinoChatStreamEvent(type: 'delta', text: text);
        case 'done':
          final message = data['message']?.toString() ?? '';
          final response = EinoChatResponse(
            message,
            data['conversationId']?.toString(),
            sources: [...(data['sources'] is List ? (data['sources'] as List).whereType<Map>().map((value) => EinoSource.fromJson(Map<String, dynamic>.from(value))) : const <EinoSource>[]), ...(data['webSources'] is List ? (data['webSources'] as List).whereType<Map>().map((value) => EinoSource.fromJson(Map<String, dynamic>.from(value))) : const <EinoSource>[])],
            grounded: data['grounding'] is Map,
            actions: data['actions'] is List
                ? (data['actions'] as List).whereType<Map>().map((value) => EinoSuggestedAction.fromJson(Map<String, dynamic>.from(value))).where((action) => action.isValid).toList(growable: false)
                : const [],
          );
          return EinoChatStreamEvent(type: 'done', response: response, provider: data['provider']?.toString(), model: data['model']?.toString());
        case 'error':
          throw ApiException(
            data['message']?.toString() ?? 'انقطع تدفق إجابة Eino. أعد المحاولة.',
            code: data['code']?.toString(),
            retryable: data['retryable'] == true,
          );
        default:
          return null;
      }
    }

    await for (final chunk in chunks) {
      buffer += chunk.replaceAll('\r\n', '\n');
      int boundary;
      while ((boundary = buffer.indexOf('\n\n')) >= 0) {
        final record = buffer.substring(0, boundary);
        buffer = buffer.substring(boundary + 2);
        final event = decodeRecord(record);
        if (event != null) {
          if (event.type == 'done') completed = true;
          yield event;
        }
      }
    }
    if (buffer.trim().isNotEmpty) {
      final event = decodeRecord(buffer);
      if (event != null) {
        if (event.type == 'done') completed = true;
        yield event;
      }
    }
    if (!completed) throw const ApiException('انتهى اتصال Eino قبل اكتمال الإجابة.', retryable: true);
  }

  /// Queue a generation on the Worker so it survives app/process termination.
  /// The Worker persists both sides of the turn; callers must not append them again.
  Future<EinoChatResponse?> chatInBackground({required String prompt, required String context, required String conversationId, required String clientRequestId, bool Function()? shouldStop}) async {
    final queued = await _client.postJson('/api/v1/eino/chat', body: {
      'message': prompt,
      'context': context,
      'conversationId': conversationId,
      'background': true,
      'clientRequestId': clientRequestId,
    });
    final queuedData = queued['data'];
    if (queuedData is! Map || queuedData['jobId'] == null) {
      throw const ApiException('تعذر إنشاء مهمة إينو الخلفية.');
    }
    final jobId = queuedData['jobId'].toString();
    final deadline = DateTime.now().add(const Duration(minutes: 12));
    var pollSeconds = 2;
    while (DateTime.now().isBefore(deadline)) {
      if (shouldStop?.call() == true) return null;
      await Future<void>.delayed(Duration(seconds: pollSeconds));
      if (pollSeconds < 8) pollSeconds += 1;
      if (shouldStop?.call() == true) return null;
      Map<String, dynamic> statusJson;
      try {
        statusJson = await _client.getJson('/api/v1/eino/jobs/$jobId', forceRefresh: true);
      } on ApiException catch (error) {
        if (error.isOffline || error.retryable || (error.statusCode != null && error.statusCode! >= 500)) continue;
        rethrow;
      }
      final data = statusJson['data'];
      if (data is! Map) continue;
      final status = data['status']?.toString();
      if (status == 'completed' && data['result'] is Map) {
        final result = Map<String, dynamic>.from(data['result'] as Map);
        return EinoChatResponse(
          result['message']?.toString() ?? '',
          conversationId,
          sources: [...(result['sources'] is List ? (result['sources'] as List).whereType<Map>().map((v) => EinoSource.fromJson(Map<String, dynamic>.from(v))) : const <EinoSource>[]), ...(result['webSources'] is List ? (result['webSources'] as List).whereType<Map>().map((v) => EinoSource.fromJson(Map<String, dynamic>.from(v))) : const <EinoSource>[])],
          grounded: result['grounding'] is Map,
          actions: result['actions'] is List ? (result['actions'] as List).whereType<Map>().map((v) => EinoSuggestedAction.fromJson(Map<String, dynamic>.from(v))).where((a) => a.isValid).toList(growable: false) : const [],
        );
      }
      if (status == 'failed') {
        final code = data['errorCode']?.toString() ?? 'EINO_JOB_FAILED';
        throw ApiException(
          code == 'EINO_JOB_INTERRUPTED' ? 'توقفت مهمة إينو بسبب انقطاع أثناء التنفيذ. يمكنك إعادة المحاولة.' : 'تعذر إكمال إجابة إينو في الخلفية. يمكنك إعادة المحاولة.',
          code: code,
          retryable: true,
        );
      }
    }
    throw const ApiException('ما زالت مهمة إينو تعمل في الخلفية. افتح المحادثة لاحقاً لمشاهدة النتيجة.', retryable: true);
  }


  Future<EinoChatResponse> chat({required String prompt, String context = '', String? conversationId}) async {
    final json = await _client.postJson('/api/v1/eino/chat', body: {
      'message': prompt,
      if (context.trim().isNotEmpty) 'context': context,
      if (conversationId != null && conversationId.trim().isNotEmpty) 'conversationId': conversationId,
    });
    final data = json['data'];
    if (data is Map && data['message'] != null) {
      return EinoChatResponse(
        data['message'].toString().trim(),
        data['conversationId']?.toString(),
        sources: [...(data['sources'] is List ? (data['sources'] as List).whereType<Map>().map((v) => EinoSource.fromJson(Map<String, dynamic>.from(v))) : const <EinoSource>[]), ...(data['webSources'] is List ? (data['webSources'] as List).whereType<Map>().map((v) => EinoSource.fromJson(Map<String, dynamic>.from(v))) : const <EinoSource>[])],
        grounded: data['grounding'] is Map,
        actions: data['actions'] is List
            ? (data['actions'] as List).whereType<Map>().map((value) => EinoSuggestedAction.fromJson(Map<String, dynamic>.from(value))).where((action) => action.isValid).toList(growable: false)
            : const [],
      );
    }
    throw const ApiException('No valid Eino response was received.');
  }

  Future<String> createConversation({String? title}) async {
    final json = await _client.postJson('/api/v1/eino/chats', body: {
      if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
    });
    final data = json['data'];
    if (data is Map && data['id'] != null) return data['id'].toString();
    throw const ApiException('No valid Eino conversation was created.');
  }

  Future<List<EinoConversation>> conversations({int limit = 30}) async {
    final json = await _client.getJson('/api/v1/eino/chats', query: {'limit': '$limit'}, forceRefresh: true);
    final data = json['data'];
    final values = data is Map && data['conversations'] is List ? data['conversations'] as List : const [];
    return values.whereType<Map>().map((v) => EinoConversation.fromJson(Map<String, dynamic>.from(v))).toList(growable: false);
  }

  Future<EinoConversationDetail> conversation(String id) async {
    final json = await _client.getJson('/api/v1/eino/chats/$id/messages', forceRefresh: true);
    final data = json['data'];
    if (data is Map) return EinoConversationDetail.fromJson(Map<String, dynamic>.from(data));
    throw const ApiException('No valid Eino conversation was received.');
  }

  Future<void> deleteConversation(String id) async {
    await _client.deleteJson('/api/v1/eino/chats/$id');
  }

  Future<void> appendConversationMessage({required String conversationId, required bool user, required String content}) async {
    await _client.postJson('/api/v1/eino/chats/$conversationId/messages', body: {
      'role': user ? 'user' : 'assistant',
      'content': content,
    });
  }

  Future<String> imageAnalysis({required String imageDataUrl, String prompt = 'حلل هذه الصورة بدقة، واقرأ النصوص والمخططات والعناصر المهمة فيها. إذا كانت أكاديمية فاشرح ما يظهر فيها دون اختلاق معلومات.', String? conversationId, String? attachmentName}) async {
    final json = await _client.postJson('/api/v1/eino/vision', body: {
      'image': imageDataUrl,
      'mode': prompt,
      if (conversationId != null && conversationId.trim().isNotEmpty) 'conversationId': conversationId,
      if (attachmentName != null && attachmentName.trim().isNotEmpty) 'attachmentName': attachmentName,
    });
    return _textFrom(json, 'No valid image analysis result was received from Eino.');
  }

  Future<String> vision({required String imageDataUrl, String mode = 'describe', String? conversationId, String? attachmentName}) => imageAnalysis(
    imageDataUrl: imageDataUrl,
    prompt: mode,
    conversationId: conversationId,
    attachmentName: attachmentName,
  );

  Future<String> fileAnalysis({required List<int> bytes, required String filename, required String contentType, String? conversationId, String? prompt, int? pageNumber}) async {
    final json = await _client.postMultipartBytes(
      '/api/v1/eino/file-analysis',
      bytes: bytes,
      filename: filename,
      fieldName: 'file',
      contentType: contentType,
      fields: {
        if (conversationId != null && conversationId.trim().isNotEmpty) 'conversationId': conversationId,
        if (prompt != null && prompt.trim().isNotEmpty) 'prompt': prompt.trim(),
        if (pageNumber != null) 'pageNumber': '$pageNumber',
      },
    );
    return _textFrom(json, 'No valid file analysis result was received from Eino.');
  }

  Future<String> longSummary({required String text, String? conversationId}) async {
    final json = await _client.postJson('/api/v1/eino/long-summary', body: {
      'text': text,
      if (conversationId != null && conversationId.trim().isNotEmpty) 'conversationId': conversationId,
    });
    return _textFrom(json, 'No valid long summary was received from Eino.');
  }

  Future<String> ocr({required List<int> bytes, required String filename, required String contentType, String? conversationId}) async {
    final json = await _client.postMultipartBytes(
      '/api/v1/eino/ocr',
      bytes: bytes,
      filename: filename,
      fieldName: 'file',
      contentType: contentType,
      fields: {
        if (conversationId != null && conversationId.trim().isNotEmpty) 'conversationId': conversationId,
      },
    );
    return _textFrom(json, 'No valid document analysis result was received from Eino.');
  }

  Future<String> stt({required List<int> bytes, required String filename, required String contentType, String language = 'ar'}) async {
    final json = await _client.postMultipartBytes(
      '/api/v1/eino/stt',
      bytes: bytes,
      filename: filename,
      fieldName: 'file',
      contentType: contentType,
      fields: {'language': language},
    );
    return _textFrom(json, 'No valid speech transcription was received.');
  }

  Future<EinoTtsAudio?> tts({required String text, String? voice}) async {
    final json = await _client.postJson('/api/v1/eino/tts', body: {
      'text': text,
      if (voice != null && voice.trim().isNotEmpty) 'voice': voice.trim(),
    });
    final data = json['data'];
    if (data is Map) {
      final url = data['audioUrl'] ?? data['url'] ?? data['audio_url'];
      final base64 = data['audioBase64'] ?? data['audio_base64'];
      if (url != null || base64 != null) {
        return EinoTtsAudio(
          url: url?.toString(),
          base64: base64?.toString(),
          contentType: data['contentType']?.toString() ?? 'audio/mpeg',
        );
      }
    }
    return null;
  }

  Future<EinoCapabilities> capabilities() async {
    final json = await _client.getJson('/api/v1/eino/capabilities');
    return EinoCapabilities.fromJson(json);
  }


  Future<List<EinoMemory>> memories({int limit = 30}) async {
    final json = await _client.getJson('/api/v1/eino/memory', query: {'limit': '$limit'});
    final data = json['data'];
    final values = data is Map && data['memories'] is List ? data['memories'] as List : const [];
    return values.whereType<Map>().map((value) => EinoMemory.fromJson(Map<String, dynamic>.from(value))).toList(growable: false);
  }

  Future<EinoMemory> remember({required String content, String category = 'general'}) async {
    final json = await _client.postJson('/api/v1/eino/memory', body: {'content': content, 'category': category});
    final data = json['data'];
    if (data is Map) return EinoMemory.fromJson(Map<String, dynamic>.from(data));
    throw const ApiException('No valid Eino memory response was received.');
  }

  Future<EinoMemory> updateMemory({required String id, required String content, String category = 'general'}) async {
    final json = await _client.postJson('/api/v1/eino/memory/$id', body: {'content': content, 'category': category});
    final data = json['data'];
    if (data is Map) return EinoMemory.fromJson(Map<String, dynamic>.from(data));
    throw const ApiException('No valid Eino memory response was received.');
  }

  Future<void> forgetMemory(String id) async {
    await _client.deleteJson('/api/v1/eino/memory/$id');
  }

  Future<Map<String, dynamic>> learningProgress({int limit = 100}) async {
    final response = await _client.getJson('/api/v1/eino/learning/progress', query: {'limit': '$limit'}, forceRefresh: true);
    final data = response['data'];
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  Future<void> recordLearningEvent({required String topic, String eventType = 'study', int minutes = 0, double? score, String? notes}) async {
    final normalizedNotes = notes?.trim();
    await _client.postJson('/api/v1/eino/learning/events', body: {
      'topic': topic,
      'eventType': eventType,
      'minutes': minutes,
      'score': ?score,
      'notes': ?(normalizedNotes?.isNotEmpty == true ? normalizedNotes : null),
    });
  }

  Future<List<Map<String, dynamic>>> quizzes({int limit = 30}) async {
    final response = await _client.getJson('/api/v1/eino/quizzes', query: {'limit': '$limit'}, forceRefresh: true);
    final data = response['data'];
    final values = data is Map && data['quizzes'] is List ? data['quizzes'] as List : const [];
    return values.whereType<Map>().map((value) => Map<String, dynamic>.from(value)).toList(growable: false);
  }

  Future<Map<String, dynamic>> createQuiz({required String title, String? subject, required List<Map<String, dynamic>> questions}) async {
    final response = await _client.postJson('/api/v1/eino/quizzes', body: {
      'title': title, 'subject': ?subject, 'questions': questions,
    });
    final data = response['data'];
    if (data is Map) return Map<String, dynamic>.from(data);
    throw const ApiException('تعذر حفظ الاختبار.');
  }

  Future<Map<String, dynamic>> generateQuizFromPdf({required List<int> bytes, required String filename, int questionCount = 10, String difficulty = 'mixed', String? subject}) async {
    final response = await _client.postMultipartBytes(
      '/api/v1/eino/quizzes/generate-from-file',
      bytes: bytes,
      filename: filename,
      fieldName: 'file',
      contentType: 'application/pdf',
      fields: {
        'questionCount': '$questionCount',
        'difficulty': difficulty,
        if (subject != null && subject.trim().isNotEmpty) 'subject': subject.trim(),
      },
    );
    final data = response['data'];
    if (data is Map) return Map<String, dynamic>.from(data);
    throw const ApiException('تعذر إنشاء اختبار من المحاضرة.');
  }

  Future<Map<String, dynamic>> createRemedialQuiz({String? topic}) async {
    final response = await _client.postJson('/api/v1/eino/learning/remedial-quiz', body: {
      if (topic != null && topic.trim().isNotEmpty) 'topic': topic.trim(),
    });
    final data = response['data'];
    if (data is Map) return Map<String, dynamic>.from(data);
    throw const ApiException('تعذر إنشاء الاختبار العلاجي.');
  }

  Future<Map<String, dynamic>> submitQuiz({required String quizId, required List<int?> answers}) async {
    final response = await _client.postJson('/api/v1/eino/quizzes/$quizId/submit', body: {'answers': answers});
    final data = response['data'];
    if (data is Map) return Map<String, dynamic>.from(data);
    throw const ApiException('تعذر تصحيح الاختبار.');
  }

  Future<Map<String, dynamic>> calculateEngineering(Map<String, dynamic> input) async {
    final response = await _client.postJson('/api/v1/eino/engineering/calculate', body: input);
    final data = response['data'];
    if (data is Map) return Map<String, dynamic>.from(data);
    throw const ApiException('تعذر تنفيذ الحساب الهندسي.');
  }

  Future<Map<String, dynamic>> advancedMath(Map<String, dynamic> input) async {
    final response = await _client.postJson('/api/v1/eino/math/advanced', body: input);
    final data = response['data'];
    if (data is Map) return Map<String, dynamic>.from(data);
    throw const ApiException('تعذر تنفيذ العملية الرياضية المتقدمة.');
  }

  Future<double> verifyArithmetic(String expression) async {
    final response = await _client.postJson('/api/v1/eino/math/check', body: {'expression': expression});
    final data = response['data'];
    if (data is Map && data['result'] is num) return (data['result'] as num).toDouble();
    throw const ApiException('تعذر التحقق من العملية الحسابية.');
  }

  String _textFrom(Map<String, dynamic> json, String fallback) {
    final data = json['data'];
    if (data is Map) {
      final value = data['text'] ?? data['transcript'] ?? data['message'];
      if (value != null && value.toString().trim().isNotEmpty) return value.toString().trim();
    }
    throw ApiException(fallback);
  }
}


class EinoTtsAudio {
  const EinoTtsAudio({this.url, this.base64, this.contentType = 'audio/mpeg'});
  final String? url;
  final String? base64;
  final String contentType;
}

class EinoChatStreamEvent {
  const EinoChatStreamEvent({required this.type, this.text = '', this.response, this.provider, this.model});
  final String type;
  final String text;
  final EinoChatResponse? response;
  final String? provider;
  final String? model;
}

class EinoChatResponse {
  const EinoChatResponse(this.message, this.conversationId, {this.sources = const [], this.grounded = false, this.actions = const []});
  final String message;
  final String? conversationId;
  final List<EinoSource> sources;
  final bool grounded;
  final List<EinoSuggestedAction> actions;
}

class EinoSuggestedAction {
  const EinoSuggestedAction({required this.type, this.target, this.guide = false, this.featureId, this.guideTitle, this.steps = const [], this.ids = const [], required this.label});

  final String type;
  final String? target;
  final bool guide;
  final String? featureId;
  final String? guideTitle;
  final List<String> steps;
  final List<String> ids;
  final String label;

  bool get isValid =>
      (type == 'navigate' && const {
        'home', 'schedule', 'materials', 'downloads', 'media', 'student',
        'notifications', 'tools', 'market', 'xp', 'more', 'settings',
        'general-chat', 'feedback', 'account-settings',
      }.contains(target) && (!guide || const {'home', 'schedule', 'materials', 'downloads', 'media', 'student', 'notifications', 'tools', 'market', 'xp', 'more', 'settings', 'account-settings', 'general-chat', 'feedback'}.contains(target))) ||
      (type == 'show_feature_guide' && const {'downloads', 'schedule', 'password', 'notifications', 'home', 'media', 'student', 'tools', 'market', 'xp', 'materials', 'settings', 'more', 'general-chat', 'feedback'}.contains(featureId) && (guideTitle?.trim().isNotEmpty ?? false) && steps.isNotEmpty && steps.length <= 8) ||
      (type == 'mark_notifications_read' && ids.isNotEmpty && ids.length <= 10);

  String get key => '$type:${target ?? ''}:${ids.join(',')}';

  factory EinoSuggestedAction.fromJson(Map<String, dynamic> json) => EinoSuggestedAction(
        type: json['type']?.toString() ?? '',
        target: json['target']?.toString(),
        guide: json['guide'] == true,
        featureId: json['featureId']?.toString(),
        guideTitle: json['title']?.toString(),
        steps: json['steps'] is List ? (json['steps'] as List).map((value) => value.toString()).where((value) => value.trim().isNotEmpty).take(8).toList(growable: false) : const [],
        ids: json['ids'] is List ? (json['ids'] as List).map((value) => value.toString()).where((value) => value.isNotEmpty).toList(growable: false) : const [],
        label: json['label']?.toString() ?? '',
      );
}

class EinoSource {
  const EinoSource({this.title, this.subjectName, this.url, this.materialId, this.subjectId, this.pageNumber, this.year});
  final String? title;
  final String? subjectName;
  final String? url;
  final String? materialId;
  final String? subjectId;
  final int? pageNumber;
  final int? year;
  factory EinoSource.fromJson(Map<String, dynamic> json) => EinoSource(
    title: json['title']?.toString(),
    subjectName: (json['subjectName'] ?? json['source'])?.toString(),
    url: json['url']?.toString(),
    materialId: json['materialId']?.toString(),
    subjectId: json['subjectId']?.toString(),
    pageNumber: json['pageNumber'] is num ? (json['pageNumber'] as num).toInt() : int.tryParse(json['pageNumber']?.toString() ?? ''),
    year: json['year'] is num ? (json['year'] as num).toInt() : int.tryParse(json['year']?.toString() ?? ''),
  );
}

class EinoConversation {
  const EinoConversation({required this.id, required this.title, this.lastMessage, this.updatedAt});
  final String id;
  final String title;
  final String? lastMessage;
  final String? updatedAt;
  factory EinoConversation.fromJson(Map<String, dynamic> json) => EinoConversation(
    id: json['id']?.toString() ?? '',
    title: json['title']?.toString() ?? 'محادثة Eino',
    lastMessage: json['lastMessage']?.toString(),
    updatedAt: json['updatedAt']?.toString(),
  );
}

class EinoConversationMessage {
  const EinoConversationMessage({required this.user, required this.content, this.createdAt});
  final bool user;
  final String content;
  final String? createdAt;
  factory EinoConversationMessage.fromJson(Map<String, dynamic> json) => EinoConversationMessage(
    user: json['role']?.toString() == 'user',
    content: json['content']?.toString() ?? '',
    createdAt: json['createdAt']?.toString(),
  );
}

class EinoConversationDetail {
  const EinoConversationDetail({required this.conversation, required this.messages});
  final EinoConversation conversation;
  final List<EinoConversationMessage> messages;
  factory EinoConversationDetail.fromJson(Map<String, dynamic> json) {
    final c = json['conversation'];
    final values = json['messages'];
    return EinoConversationDetail(
      conversation: EinoConversation.fromJson(c is Map ? Map<String, dynamic>.from(c) : const {}),
      messages: values is List ? values.whereType<Map>().map((v) => EinoConversationMessage.fromJson(Map<String, dynamic>.from(v))).toList(growable: false) : const [],
    );
  }
}

class EinoCapabilities {
  const EinoCapabilities({
    required this.online,
    required this.provider,
    required this.providers,
    required this.capabilities,
    required this.model,
    required this.offlineAvailable,
    required this.offlineReason,
  });

  final bool online;
  final String? provider;
  final Map<String, bool> providers;
  final List<String> capabilities;
  final String model;
  final bool offlineAvailable;
  final String? offlineReason;

  factory EinoCapabilities.fromJson(Map<String, dynamic> json) {
    final data = json['data'];
    final map = data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
    final providerMap = map['providers'];
    final offline = map['offline'];
    return EinoCapabilities(
      online: map['online'] == true,
      provider: map['provider']?.toString(),
      providers: providerMap is Map
          ? providerMap.map((key, value) => MapEntry(key.toString(), value == true))
          : const <String, bool>{},
      capabilities: (map['capabilities'] is List)
          ? (map['capabilities'] as List).map((value) => value.toString()).toList(growable: false)
          : const <String>[],
      model: map['model']?.toString() ?? '',
      offlineAvailable: offline is Map && offline['available'] == true,
      offlineReason: offline is Map ? offline['reason']?.toString() : null,
    );
  }
}

class EinoMemory {
  const EinoMemory({required this.id, required this.content, required this.category, this.source, this.createdAt, this.updatedAt});

  final String id;
  final String content;
  final String category;
  final String? source;
  final String? createdAt;
  final String? updatedAt;

  factory EinoMemory.fromJson(Map<String, dynamic> json) => EinoMemory(
        id: json['id']?.toString() ?? '',
        content: json['content']?.toString() ?? '',
        category: json['category']?.toString() ?? 'general',
        source: json['source']?.toString(),
        createdAt: json['createdAt']?.toString(),
        updatedAt: json['updatedAt']?.toString(),
      );
}
