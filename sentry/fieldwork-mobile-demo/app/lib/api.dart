// The demo API client. The API is Express with tRPC 11 and no data
// transformer, so each procedure is a plain HTTP call:
// a query is `GET /api/trpc/<path>?input=<json>`, a mutation is
// `POST /api/trpc/<path>` with the input as the JSON body.
//
// Each call makes a new package:http client. The Oodle SDK records the
// dart:io HttpClient under it, and the Sentry SDK wraps it with
// SentryHttpClient (see [httpClientWrapper]). A new client for each call
// makes sure that both SDKs see requests made after they start.
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'config.dart';

/// Wraps each HTTP client of the app, or null. The Sentry adapter sets
/// it to `SentryHttpClient`, which adds `sentry-trace`, `baggage` and
/// `traceparent` to API requests and records an `http.client` span.
http.Client Function(http.Client inner)? httpClientWrapper;

/// A failed API call. [code] is the tRPC error code, such as
/// `UNAUTHORIZED` or `BAD_REQUEST`, when the server sent one.
class ApiException implements Exception {
  ApiException(this.message, {this.code, this.status});
  final String message;
  final String? code;
  final int? status;

  /// A transport failure or a server failure can succeed on a retry. A
  /// rule failure (`BAD_REQUEST`, `CONFLICT`, ...) cannot.
  bool get retryable =>
      code == null ||
      const {
        'TIMEOUT',
        'INTERNAL_SERVER_ERROR',
        'SERVICE_UNAVAILABLE',
      }.contains(code);

  @override
  String toString() => message;
}

const Duration _timeout = Duration(seconds: 12);

Future<T> _send<T>(
  Future<http.Response> Function(http.Client client) request,
  T Function(int status, Object? body) read,
) async {
  final inner = http.Client();
  final client = httpClientWrapper?.call(inner) ?? inner;
  try {
    final response = await request(client).timeout(_timeout);
    Object? body;
    try {
      body = response.body.isEmpty ? null : jsonDecode(response.body);
    } on FormatException {
      body = null;
    }
    return read(response.statusCode, body);
  } on TimeoutException {
    throw ApiException('The API did not respond. Check the connection.');
  } on ApiException {
    rethrow;
  } on Exception {
    throw ApiException('The API is unreachable. Check the connection.');
  } finally {
    client.close();
  }
}

Map<String, String> _headers(String? token) => {
  'Content-Type': 'application/json',
  if (token != null) 'Authorization': 'Bearer $token',
};

Object? _trpcResult(int status, Object? body) {
  if (body is Map && body['error'] is Map) {
    final error = body['error'] as Map;
    final data = error['data'] is Map ? error['data'] as Map : const {};
    throw ApiException(
      error['message'] as String? ?? 'The request failed. Try again.',
      code: data['code'] as String?,
      status: status,
    );
  }
  if (status >= 400 || body is! Map || body['result'] is! Map) {
    throw ApiException(
      'The request failed (HTTP $status).',
      code: status >= 500 ? 'INTERNAL_SERVER_ERROR' : null,
      status: status,
    );
  }
  return (body['result'] as Map)['data'];
}

/// Calls a tRPC query procedure.
Future<Object?> trpcQuery(String path, String token, [Object? input]) {
  final query = input == null
      ? ''
      : '?input=${Uri.encodeQueryComponent(jsonEncode(input))}';
  return _send(
    (c) => c.get(
      Uri.parse('$apiUrl/api/trpc/$path$query'),
      headers: _headers(token),
    ),
    _trpcResult,
  );
}

/// Calls a tRPC mutation procedure.
Future<Object?> trpcMutation(String path, String token, Object input) => _send(
  (c) => c.post(
    Uri.parse('$apiUrl/api/trpc/$path'),
    headers: _headers(token),
    body: jsonEncode(input),
  ),
  _trpcResult,
);

/// Calls a plain JSON route, such as the demo sign-in routes.
Future<Map<String, dynamic>> authPost(String path, Object body) => _send(
  (c) => c.post(
    Uri.parse('$apiUrl$path'),
    headers: _headers(null),
    body: jsonEncode(body),
  ),
  (status, json) {
    final map = json is Map<String, dynamic> ? json : <String, dynamic>{};
    if (status >= 400) {
      throw ApiException(
        map['error'] as String? ?? 'The request failed. Try again.',
        code: status == 401 ? 'UNAUTHORIZED' : 'BAD_REQUEST',
        status: status,
      );
    }
    return map;
  },
);

/// The office report (Redis-cached on the Compose stack).
Future<Map<String, dynamic>?> fetchReport(String token) => _send(
  (c) => c.get(Uri.parse('$apiUrl/api/report'), headers: _headers(token)),
  (status, json) => status == 200 && json is Map<String, dynamic> ? json : null,
);
