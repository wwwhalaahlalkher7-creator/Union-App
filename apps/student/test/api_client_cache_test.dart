import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:leo_association/core/network/api_client.dart';
import 'package:leo_association/core/network/offline_state.dart';
import 'package:leo_association/core/storage/auth_storage.dart';

void main() {
  const ttl = Duration(minutes: 3);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    OfflineState.instance.markOnline();
  });

  test('public memory cache never replaces a successful network response', () async {
    var calls = 0;
    final client = ApiClient(
      baseUrl: 'https://cache-network-first.example',
      client: MockClient((request) async {
        calls++;
        return _jsonResponse({'success': true, 'data': calls});
      }),
    );
    addTearDown(client.dispose);

    final first = await client.getJson(
      '/api/v1/market/items',
      cacheTtl: ttl,
    );
    final second = await client.getJson(
      '/api/v1/market/items',
      cacheTtl: ttl,
    );

    expect(first['data'], 1);
    expect(second['data'], 2);
    expect(calls, 2);
  });

  test('public memory cache is available as a fallback with AuthStorage', () async {
    var calls = 0;
    final client = ApiClient(
      baseUrl: 'https://cache-auth-fallback.example',
      authStorage: _FakeAuthStorage(token: 'student-token', studentNumber: 'STU-3001'),
      client: MockClient((request) async {
        calls++;
        if (calls == 1) {
          return _jsonResponse({
            'success': true,
            'data': [
              {'id': 'market-item-1'},
            ],
          });
        }
        throw http.ClientException('simulated offline', request.url);
      }),
    );
    addTearDown(client.dispose);

    final first = await client.getJson(
      '/api/v1/market/items',
      cacheTtl: ttl,
    );
    final fallback = await client.getJson(
      '/api/v1/market/items',
      cacheTtl: ttl,
    );

    expect(first['data'], fallback['data']);
    expect((fallback['data'] as List).single['id'], 'market-item-1');
    expect(calls, 2);
  });

  test('expired public memory entries are not used as offline fallbacks', () async {
    var calls = 0;
    final client = ApiClient(
      baseUrl: 'https://cache-ttl-expiry.example',
      client: MockClient((request) async {
        calls++;
        if (calls == 1) {
          return _jsonResponse({'success': true, 'data': 'expired'});
        }
        throw http.ClientException('simulated offline', request.url);
      }),
    );
    addTearDown(client.dispose);

    await client.getJson(
      '/api/v1/market/items',
      query: const {'case': 'ttl-expiry'},
      cacheTtl: const Duration(milliseconds: 20),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));

    await expectLater(
      client.getJson(
        '/api/v1/market/items',
        query: const {'case': 'ttl-expiry'},
        cacheTtl: const Duration(milliseconds: 20),
      ),
      throwsA(isA<ApiException>()),
    );
    expect(calls, 2);
  });

  test('forced refresh bypasses the in-memory fallback', () async {
    var calls = 0;
    final client = ApiClient(
      baseUrl: 'https://cache-force-refresh.example',
      client: MockClient((request) async {
        calls++;
        if (calls == 1) {
          return _jsonResponse({'success': true, 'data': 'cached'});
        }
        throw http.ClientException('simulated offline', request.url);
      }),
    );
    addTearDown(client.dispose);

    await client.getJson(
      '/api/v1/market/items',
      query: const {'case': 'force-refresh'},
      cacheTtl: ttl,
    );

    await expectLater(
      client.getJson(
        '/api/v1/market/items',
        query: const {'case': 'force-refresh'},
        cacheTtl: ttl,
        forceRefresh: true,
      ),
      throwsA(isA<ApiException>()),
    );
    expect(calls, 2);
  });

  test('authenticated public-content cache is isolated by student', () async {
    const path = '/api/v1/public/news';
    final firstClient = ApiClient(
      baseUrl: 'https://cache-student-isolation.example',
      authStorage: _FakeAuthStorage(token: 'token-a', studentNumber: 'STU-A'),
      client: MockClient((request) async => _jsonResponse({
        'success': true,
        'data': [
          {'id': 'news-1', 'myReaction': 'like'},
        ],
      })),
    );
    addTearDown(firstClient.dispose);

    await firstClient.getJson(
      path,
      query: const {'case': 'student-isolation'},
      cacheTtl: ttl,
    );

    final secondClient = ApiClient(
      baseUrl: 'https://cache-student-isolation.example',
      authStorage: _FakeAuthStorage(token: 'token-b', studentNumber: 'STU-B'),
      client: MockClient((request) async {
        throw http.ClientException('simulated offline', request.url);
      }),
    );
    addTearDown(secondClient.dispose);

    await expectLater(
      secondClient.getJson(
        path,
        query: const {'case': 'student-isolation'},
        cacheTtl: ttl,
      ),
      throwsA(isA<ApiException>()),
    );
  });

  test('successful content mutations invalidate public memory and offline caches', () async {
    var calls = 0;
    final client = ApiClient(
      baseUrl: 'https://cache-mutation-invalidation.example',
      authStorage: _FakeAuthStorage(token: 'student-token', studentNumber: 'STU-5001'),
      client: MockClient((request) async {
        calls++;
        if (request.method == 'POST') {
          return _jsonResponse({'success': true, 'data': {'saved': true}});
        }
        if (calls == 1) {
          return _jsonResponse({
            'success': true,
            'data': [
              {'id': 'news-1', 'myReaction': null},
            ],
          });
        }
        throw http.ClientException('simulated offline', request.url);
      }),
    );
    addTearDown(client.dispose);

    await client.getJson(
      '/api/v1/public/news',
      query: const {'case': 'mutation-invalidation'},
      cacheTtl: ttl,
    );
    await client.postJson(
      '/api/v1/content/news/news-1/reactions',
      body: const {'reaction': 'like'},
    );

    await expectLater(
      client.getJson(
        '/api/v1/public/news',
        query: const {'case': 'mutation-invalidation'},
        cacheTtl: ttl,
      ),
      throwsA(isA<ApiException>()),
    );
    expect(calls, 3);
  });

  test('timeout can use a fresh public fallback without declaring device offline', () async {
    var calls = 0;
    final client = ApiClient(
      baseUrl: 'https://cache-timeout.example',
      client: MockClient((request) async {
        calls++;
        if (calls == 1) {
          return _jsonResponse({'success': true, 'data': 'available'});
        }
        throw TimeoutException('simulated request timeout');
      }),
    );
    addTearDown(client.dispose);

    await client.getJson(
      '/api/v1/market/items',
      cacheTtl: ttl,
    );
    final fallback = await client.getJson(
      '/api/v1/market/items',
      cacheTtl: ttl,
    );

    expect(fallback['data'], 'available');
    expect(OfflineState.instance.isOffline.value, isFalse);
  });

  test('logged-in cache is disabled when the student identity is unavailable', () async {
    var calls = 0;
    final client = ApiClient(
      baseUrl: 'https://cache-missing-identity.example',
      authStorage: _FakeAuthStorage(token: 'student-token', studentNumber: null),
      client: MockClient((request) async {
        calls++;
        if (calls == 1) {
          return _jsonResponse({'success': true, 'data': 'not-shared'});
        }
        throw http.ClientException('simulated offline', request.url);
      }),
    );
    addTearDown(client.dispose);

    await client.getJson('/api/v1/market/items', cacheTtl: ttl);

    await expectLater(
      client.getJson('/api/v1/market/items', cacheTtl: ttl),
      throwsA(isA<ApiException>()),
    );
    expect(calls, 2);
  });

  test('private endpoints do not use the public memory cache', () async {
    var calls = 0;
    final client = ApiClient(
      baseUrl: 'https://cache-private-route.example',
      authStorage: _FakeAuthStorage(token: 'student-token', studentNumber: 'STU-4001'),
      client: MockClient((request) async {
        calls++;
        if (calls == 1) {
          return _jsonResponse({'success': true, 'data': 'private-profile'});
        }
        throw http.ClientException('simulated offline', request.url);
      }),
    );
    addTearDown(client.dispose);

    await client.getJson('/api/v1/student/profile', cacheTtl: ttl);

    await expectLater(
      client.getJson('/api/v1/student/profile', cacheTtl: ttl),
      throwsA(isA<ApiException>()),
    );
    expect(calls, 2);
  });
}

http.Response _jsonResponse(Map<String, dynamic> value) => http.Response(
      jsonEncode(value),
      200,
      headers: const {'content-type': 'application/json'},
    );

class _FakeAuthStorage implements AuthStorage {
  _FakeAuthStorage({
    required String? token,
    required String? studentNumber,
  }) : this._internal(token: token, studentNumber: studentNumber);

  _FakeAuthStorage._internal({
    required this.token,
    required this._studentNumber,
  });

  final String? token;
  final String? _studentNumber;

  @override
  Future<String?> get accessToken async => token;

  @override
  Future<String?> get refreshToken async => null;

  @override
  Future<String?> get studentNumber async => _studentNumber;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
