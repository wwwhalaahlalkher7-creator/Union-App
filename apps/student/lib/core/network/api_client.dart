import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import '../storage/auth_storage.dart';
import 'offline_cache.dart';
import 'offline_state.dart';
import 'api_transport.dart';
import 'api_response_decoder.dart';
import 'api_error_messages.dart';
import 'session_refresher.dart';
import '../errors/app_error.dart';
export '../errors/app_error.dart' show ApiException, ApiErrorKind;

class _CachedResponse {
  const _CachedResponse(this.value, this.expiresAt);

  final Map<String, dynamic> value;
  final DateTime expiresAt;
}

class ApiClient {
  static final Map<String, _CachedResponse> _publicCache = <String, _CachedResponse>{};
  static const _maxPublicCacheEntries = 80;

  ApiClient({required this.baseUrl, http.Client? client, this.authStorage}) : _client = client ?? http.Client();
  final String baseUrl;
  final http.Client _client;
  final AuthStorage? authStorage;
  late final ApiTransport _transport = ApiTransport(_client);
  late final ApiResponseDecoder _decoder = const ApiResponseDecoder();
  late final SessionRefresher _sessionRefresher = SessionRefresher(
    client: _client,
    storage: authStorage,
    uri: _buildUri('/api/v1/auth/refresh'),
  );

  static const _offlineCacheMaxStale = Duration(days: 7);

  bool _offlineCacheAllowed(String path) {
    final p = path.toLowerCase();
    if (!p.startsWith('/api/v1/')) return false;
    if (p.contains('/auth/')) return false;
    if (p.contains('/eino/')) return false;
    return p.startsWith('/api/v1/public/') ||
        p.startsWith('/api/v1/departments') ||
        p.startsWith('/api/v1/semesters') ||
        p.startsWith('/api/v1/subjects') ||
        p.startsWith('/api/v1/materials') ||
        p.startsWith('/api/v1/schedule') ||
        p.startsWith('/api/v1/student/stats') ||
        p.startsWith('/api/v1/progress') ||
        p.startsWith('/api/v1/xp');
  }


  Future<Map<String, dynamic>> getJson(String path, {Map<String, String>? query, Duration? cacheTtl, bool forceRefresh = false}) async => _request('GET', path, query: query, cacheTtl: cacheTtl, forceRefresh: forceRefresh);
  Future<Map<String, dynamic>> postJson(String path, {Map<String, dynamic> body = const {}}) async => _request('POST', path, body: body);

  /// POST JSON and return the decoded UTF-8 body as an incremental stream.
  /// Used only by endpoints that explicitly negotiate Server-Sent Events.
  Future<Stream<String>> postSseJson(String path, {Map<String, dynamic> body = const {}}) async {
    final uri = _buildUri(path);
    Future<http.StreamedResponse> send() async {
      final request = http.Request('POST', uri)
        ..headers['Accept'] = 'text/event-stream'
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode(body);
      final token = await authStorage?.accessToken;
      if (token != null && token.isNotEmpty) request.headers['Authorization'] = 'Bearer $token';
      return _client.send(request).timeout(const Duration(seconds: 65));
    }

    try {
      var response = await send();
      if (response.statusCode == 401 && (await authStorage?.refreshToken)?.isNotEmpty == true) {
        await response.stream.drain<void>();
        final refreshed = await _sessionRefresher.refresh();
        if (refreshed) response = await send();
      }
      OfflineState.instance.markOnline();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final failed = await http.Response.fromStream(response);
        _decoder.decode(failed); // Throws the same structured ApiException as JSON requests.
        throw const ApiException(ApiErrorMessages.requestFailed);
      }
      final contentType = response.headers['content-type']?.toLowerCase() ?? '';
      if (!contentType.contains('text/event-stream')) {
        final unexpected = await http.Response.fromStream(response);
        _decoder.decode(unexpected);
        throw const ApiException('The server did not return a streaming response.', statusCode: 502);
      }
      return response.stream
          .transform(utf8.decoder)
          .timeout(const Duration(seconds: 65));
    } on ApiException {
      rethrow;
    } on TimeoutException catch (e) {
      throw ApiException(ApiErrorMessages.timeout, cause: e, kind: ApiErrorKind.timeout, retryable: true);
    } on SocketException catch (e) {
      OfflineState.instance.markOffline();
      throw ApiException(ApiErrorMessages.offline, cause: e, kind: ApiErrorKind.offline, retryable: true);
    } on http.ClientException catch (e) {
      OfflineState.instance.markOffline();
      throw ApiException(ApiErrorMessages.offline, cause: e, kind: ApiErrorKind.offline, retryable: true);
    }
  }
  Future<Map<String, dynamic>> patchJson(String path, {Map<String, dynamic> body = const {}}) async => _request('PATCH', path, body: body);
  Future<Map<String, dynamic>> deleteJson(String path, {Map<String, dynamic>? body}) async => _request('DELETE', path, body: body);
  Future<Map<String, dynamic>> postMultipartBytes(
    String path, {
    required List<int> bytes,
    required String filename,
    required String fieldName,
    String contentType = 'application/octet-stream',
    Map<String, String> fields = const {},
  }) async {
    final uri = _buildUri(path);
    Future<Map<String, dynamic>> send() async {
      final request = http.MultipartRequest('POST', uri);
      request.headers['Accept'] = 'application/json';
      final token = await authStorage?.accessToken;
      if (token != null && token.isNotEmpty) request.headers['Authorization'] = 'Bearer $token';
      request.fields.addAll(fields);
      request.files.add(http.MultipartFile.fromBytes(fieldName, bytes, filename: filename, contentType: _mediaType(contentType)));
      final streamed = await request.send().timeout(const Duration(seconds: 90));
      final response = await http.Response.fromStream(streamed);
      return _decoder.decode(response);
    }
    try {
      final result = await send();
      return result;
    } on ApiException catch (e) {
      if (e.statusCode == 401 && (await authStorage?.refreshToken)?.isNotEmpty == true) {
        final refreshed = await _sessionRefresher.refresh();
        if (refreshed) return send();
      }
      rethrow;
    } on TimeoutException catch (e) {
      throw ApiException(ApiErrorMessages.fileTimeout, cause: e, kind: ApiErrorKind.timeout, retryable: true);
    } on SocketException catch (e) {
      throw ApiException(ApiErrorMessages.offline, cause: e, kind: ApiErrorKind.offline, retryable: true);
    } on http.ClientException catch (e) {
      throw ApiException(ApiErrorMessages.offline, cause: e, kind: ApiErrorKind.offline, retryable: true);
    }
  }

  http.MediaType? _mediaType(String value) {
    final parts = value.split('/');
    if (parts.length != 2 || parts.any((p) => p.isEmpty)) return null;
    return http.MediaType(parts[0], parts[1]);
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
    bool retry = true,
    Duration? cacheTtl,
    bool forceRefresh = false,
  }) async {
    final uri = _buildUri(path, query);
    final cacheKey = uri.toString();
    final persistentCacheKey = method == 'GET' && _offlineCacheAllowed(path)
        ? await _persistentCacheKey(cacheKey)
        : null;
    final canCachePublic = method == 'GET' &&
        cacheTtl != null &&
        cacheTtl > Duration.zero &&
        _publicCacheAllowed(path);
    final cacheScope = canCachePublic ? await _publicCacheScope() : null;
    final publicCacheKey = cacheScope == null ? null : '$cacheScope|$cacheKey';

    // Network-first policy: every request still reaches the server. The short-
    // lived in-memory cache is only a fallback when a public GET cannot reach
    // the server; it must never hide a newer server response.
    try {
      final headers = <String, String>{'Accept': 'application/json'};
      final token = await authStorage?.accessToken;
      if (token != null && token.isNotEmpty) headers['Authorization'] = 'Bearer $token';
      if (body != null) { headers['Content-Type'] = 'application/json'; }
      final timeout = _requestTimeout(path);
      final response = await _transport.send(
        method,
        uri,
        headers: headers,
        body: body,
        timeout: timeout,
      );
      if (response.statusCode == 401 && retry && _canRefreshFor(path) && (await authStorage?.refreshToken)?.isNotEmpty == true) {
        final refreshed = await _sessionRefresher.refresh();
        if (refreshed) {
          return await _request(method, path, query: query, body: body, retry: false, cacheTtl: cacheTtl, forceRefresh: forceRefresh);
        }
      }
      // Receiving any HTTP response proves that the device can reach the
      // server, even when the server returns 4xx/5xx. Clear the offline banner
      // before decoding the payload so server errors never look like offline mode.
      OfflineState.instance.markOnline();
      final decoded = _decoder.decode(response);
      if (_invalidatesPublicContent(method, path)) {
        await _invalidatePublicContentCache();
      }
      if (publicCacheKey != null) {
        _writePublicCache(publicCacheKey, decoded, cacheTtl);
      }
      if (persistentCacheKey != null) {
        // A local cache failure must not turn a successful server response
        // into an apparent API failure.
        try {
          await OfflineCache.instance.write(persistentCacheKey, decoded);
        } catch (_) {}
      }
      return decoded;
    } on ApiException { rethrow; }
      on TimeoutException catch (e) {
        return _offlineFallbackOrThrow(
          persistentCacheKey,
          path,
          ApiException(ApiErrorMessages.timeout, cause: e, kind: ApiErrorKind.timeout, retryable: true),
          publicCacheKey: publicCacheKey,
          forceRefresh: forceRefresh,
          markOffline: false,
        );
      }
      on SocketException catch (e) {
        return _offlineFallbackOrThrow(
          persistentCacheKey,
          path,
          ApiException(ApiErrorMessages.offline, cause: e, kind: ApiErrorKind.offline, retryable: true),
          publicCacheKey: publicCacheKey,
          forceRefresh: forceRefresh,
        );
      }
      on http.ClientException catch (e) {
        return _offlineFallbackOrThrow(
          persistentCacheKey,
          path,
          ApiException(ApiErrorMessages.offline, cause: e, kind: ApiErrorKind.offline, retryable: true),
          publicCacheKey: publicCacheKey,
          forceRefresh: forceRefresh,
        );
      }
  }

  bool _invalidatesPublicContent(String method, String path) {
    if (method == 'GET') return false;
    final normalized = path.toLowerCase();
    return normalized.startsWith('/api/v1/content/') ||
        normalized.startsWith('/api/v1/comments/') ||
        normalized.startsWith('/api/v1/replies/');
  }

  Future<void> _invalidatePublicContentCache() async {
    bool isPublicContentKey(String key) =>
        key.contains('/api/v1/public/news') ||
        key.contains('/api/v1/public/announcements') ||
        key.contains('/api/v1/public/events') ||
        key.contains('/api/v1/public/activities') ||
        key.contains('/api/v1/public/achievements');

    _publicCache.removeWhere((key, _) => isPublicContentKey(key));
    // Keep offline fallback consistent with successful comment/reaction
    // mutations. Removing other students' public-content snapshots is safe;
    // each account will repopulate its own namespace on the next GET.
    try {
      await OfflineCache.instance.removeWhere(isPublicContentKey);
    } catch (_) {}
  }

  bool _publicCacheAllowed(String path) {
    final normalized = path.toLowerCase();
    // Public content can include a per-student `myReaction` field, so cache
    // entries are additionally namespaced by the authenticated student.
    // Marketplace listings are also public and do not vary by session.
    return normalized.startsWith('/api/v1/public/') ||
        normalized == '/api/v1/market/items';
  }

  Future<String?> _publicCacheScope() async {
    try {
      final token = await authStorage?.accessToken;
      if (token == null || token.isEmpty) return 'anonymous';

      // A logged-in public-content response may contain personalized reaction
      // state. Do not cache it if the identity needed to isolate that state is
      // unavailable (for example, a partially restored session).
      final studentNumber = (await authStorage?.studentNumber)?.trim();
      if (studentNumber == null || studentNumber.isEmpty) return null;
      return 'student:$studentNumber';
    } catch (_) {
      // Cache bookkeeping must never prevent a valid network request.
      return null;
    }
  }

  void _writePublicCache(String key, Map<String, dynamic> value, Duration? ttl) {
    if (ttl == null || ttl <= Duration.zero) return;
    final now = DateTime.now();
    _publicCache.removeWhere((_, entry) => !entry.expiresAt.isAfter(now));
    _publicCache.remove(key);
    _publicCache[key] = _CachedResponse(
      _copyJsonMap(value),
      now.add(ttl),
    );
    while (_publicCache.length > _maxPublicCacheEntries) {
      _publicCache.remove(_publicCache.keys.first);
    }
  }

  Map<String, dynamic>? _readPublicCache(String? key) {
    if (key == null) return null;
    final entry = _publicCache[key];
    if (entry == null) return null;
    if (!entry.expiresAt.isAfter(DateTime.now())) {
      _publicCache.remove(key);
      return null;
    }

    // Refresh insertion order so the bounded map behaves as a small LRU cache.
    _publicCache.remove(key);
    _publicCache[key] = entry;
    return _copyJsonMap(entry.value);
  }

  Map<String, dynamic> _copyJsonMap(Map<String, dynamic> value) {
    final decoded = jsonDecode(jsonEncode(value));
    return Map<String, dynamic>.from(decoded as Map);
  }

  Future<String?> _persistentCacheKey(String uri) async {
    try {
      final token = await authStorage?.accessToken;
      if (token == null || token.isEmpty) return 'public|$uri';

      final studentNumber = (await authStorage?.studentNumber)?.trim();
      // Never place authenticated data in the shared anonymous namespace.
      if (studentNumber == null || studentNumber.isEmpty) return null;
      return 'student:$studentNumber|$uri';
    } catch (_) {
      // A missing cache identity disables persistence without blocking the API.
      return null;
    }
  }

  Future<Map<String, dynamic>> _offlineFallbackOrThrow(
    String? cacheKey,
    String path,
    ApiException error, {
    String? publicCacheKey,
    bool forceRefresh = false,
    bool markOffline = true,
  }) async {
    if (markOffline) OfflineState.instance.markOffline();

    // Forced refresh always tries the network first and skips the short-lived
    // in-memory fallback. The persistent offline cache remains available for
    // routes explicitly approved by _offlineCacheAllowed.
    if (!forceRefresh) {
      final publicCached = _readPublicCache(publicCacheKey);
      if (publicCached != null) return publicCached;
    }

    if (cacheKey != null && _offlineCacheAllowed(path)) {
      try {
        final cached = await OfflineCache.instance.read(cacheKey, maxStale: _offlineCacheMaxStale);
        if (cached != null) return cached;
      } catch (_) {}
    }
    throw error;
  }

  Duration _requestTimeout(String path) {
    final normalized = path.toLowerCase();
    // The Worker gives Eino up to 30s for chat/vision/TTS and up to 60s for
    // OCR/STT. A 20s Flutter timeout would make the app report a failure
    // while the backend is still processing a valid request.
    if (normalized.contains('/eino/ocr') || normalized.contains('/eino/stt') || normalized.contains('/eino/file-analysis')) {
      return const Duration(seconds: 90);
    }
    if (normalized.contains('/eino/chat') ||
        normalized.contains('/eino/vision') ||
        normalized.contains('/eino/tts')) {
      return const Duration(seconds: 45);
    }
    if (normalized.contains('/eino/image')) {
      return const Duration(seconds: 90);
    }
    return const Duration(seconds: 20);
  }

  bool _canRefreshFor(String path) {
    final normalized = path.toLowerCase();
    // Authentication endpoints must never be retried through an existing
    // student session. Doing so can rotate an unrelated refresh token while
    // the user is trying to log in/register, producing confusing auth failures.
    return !normalized.contains('/auth/login') &&
        !normalized.contains('/auth/register') &&
        !normalized.contains('/auth/staff/login') &&
        !normalized.contains('/auth/staff/bootstrap') &&
        !normalized.contains('/auth/refresh') &&
        !normalized.contains('/auth/logout');
  }

  Uri _buildUri(String path, [Map<String, String>? query]) {
    final base = Uri.parse(baseUrl);
    final basePath = base.path.endsWith('/') ? base.path.substring(0, base.path.length - 1) : base.path;
    final cleanPath = path.trim();
    final normalizedPath = cleanPath.startsWith('/') ? cleanPath : '/$cleanPath';
    final rawCombined = '$basePath$normalizedPath';
    final combined = rawCombined.replaceAll(RegExp(r'/+'), '/');
    return base.replace(
      path: combined.isEmpty ? '/' : combined,
      queryParameters: {...base.queryParameters, ...?query},
    );
  }
  void dispose() => _transport.dispose();
}
