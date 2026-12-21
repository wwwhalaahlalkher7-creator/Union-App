import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:leo_association/core/network/api_transport.dart';

void main() {
  test('PATCH requests use the PATCH HTTP verb and preserve the JSON body', () async {
    var observedMethod = '';
    Map<String, dynamic>? observedBody;
    final client = MockClient((request) async {
      observedMethod = request.method;
      observedBody = jsonDecode(request.body) as Map<String, dynamic>;
      return http.Response('{"success":true,"data":{}}', 200);
    });
    final transport = ApiTransport(client);

    final response = await transport.send(
      'PATCH',
      Uri.https('example.test', '/api/v1/student/profile'),
      headers: const {'Content-Type': 'application/json'},
      body: const {'bio': 'Engineering student', 'showBio': true},
      timeout: const Duration(seconds: 5),
    );

    expect(response.statusCode, 200);
    expect(observedMethod, 'PATCH');
    expect(observedBody, {'bio': 'Engineering student', 'showBio': true});
    transport.dispose();
  });
}
