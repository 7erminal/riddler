import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// One request the fake gateway saw.
class SeenRequest {
  SeenRequest(this.method, this.path, this.headers, this.body, this.query);
  final String method;
  final String path;
  final Map<String, dynamic> headers;
  final dynamic body;
  final Map<String, dynamic> query;
}

/// A stand-in for the network: answers by "METHOD /path" and records calls.
class FakeGateway implements HttpClientAdapter {
  final Map<String, ResponseBody Function(SeenRequest)> routes = {};
  final List<SeenRequest> seen = [];

  void on(String route, ResponseBody Function(SeenRequest) answer) =>
      routes[route] = answer;

  static ResponseBody json(
    int status,
    Map<String, dynamic> body, {
    Map<String, List<String>> headers = const {},
  }) => ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
      ...headers,
    },
  );

  static ResponseBody ok(dynamic result) =>
      json(200, {'Success': true, 'StatusMessage': 'ok', 'Result': result});

  static ResponseBody fail(int status, String code, String message) => json(
    status,
    {
      'Success': false,
      'StatusMessage': message,
      'ErrorCode': code,
      'RequestId': 'req-$code',
    },
    headers: {
      'X-Request-Id': ['req-$code'],
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final request = SeenRequest(
      options.method,
      options.uri.path,
      Map<String, dynamic>.from(options.headers),
      options.data,
      Map<String, dynamic>.from(options.queryParameters),
    );
    seen.add(request);
    final answer = routes['${options.method} ${options.uri.path}'];
    if (answer == null) return fail(404, 'not_found', 'no such route');
    return answer(request);
  }

  @override
  void close({bool force = false}) {}
}

Dio dioWith(FakeGateway gateway) => Dio()..httpClientAdapter = gateway;
