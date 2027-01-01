import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Backend endpoints.
///
/// Resolution order:
/// 1. `--dart-define=API_BASE=http://192.168.1.10:8080` (physical device / custom host)
/// 2. Web build served by the Spring Boot monolith -> same origin (zero config)
/// 3. Android emulator default host alias 10.0.2.2 / localhost elsewhere
String get apiBase {
  const fromEnv = String.fromEnvironment('API_BASE');
  if (fromEnv.isNotEmpty) return fromEnv;
  if (kIsWeb) return Uri.base.origin;
  return 'http://10.0.2.2:8080';
}

String get wsUrl {
  final base = apiBase.replaceFirst('http', 'ws');
  return '$base/ws';
}

/// Thin REST client. Realtime goes over WebSocket (see app_state.dart).
class Api {
  Api({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  String? token;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Future<dynamic> get(String path) async {
    final res = await _client.get(Uri.parse('$apiBase$path'), headers: _headers);
    return _decode(res);
  }

  Future<dynamic> post(String path, [Map<String, dynamic>? body]) async {
    final res = await _client.post(Uri.parse('$apiBase$path'),
        headers: _headers, body: jsonEncode(body ?? {}));
    return _decode(res);
  }

  Future<dynamic> put(String path, Map<String, dynamic> body) async {
    final res = await _client.put(Uri.parse('$apiBase$path'),
        headers: _headers, body: jsonEncode(body));
    return _decode(res);
  }

  dynamic _decode(http.Response res) {
    final data = res.body.isEmpty ? null : jsonDecode(res.body);
    if (res.statusCode >= 400) {
      final message = (data is Map && data['error'] != null)
          ? '${data['error']}'
          : 'Request failed (${res.statusCode})';
      throw ApiException(message, statusCode: res.statusCode);
    }
    return data;
  }
}

class ApiException implements Exception {
  final String message;
  final int? statusCode;
  ApiException(this.message, {this.statusCode});
  @override
  String toString() => message;
}
