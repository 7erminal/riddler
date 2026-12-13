import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ridlers/core/api_services/requestTracingConfig.dart';
import 'package:ridlers/core/api_services/requestTracingInterceptor.dart';
import 'package:ridlers/core/errors/exceptions.dart';
import 'package:ridlers/core/services/sessionService.dart';
import 'package:ridlers/core/utils/appLogger.dart';
import 'package:ridlers/core/utils/trace.dart';

const _backendUrl = 'https://api.ridlers.com/core/api/receipts/';
final _uuidV4Pattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-4[0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('adds three UUIDv4 headers to an allowlisted backend request', () async {
    final sessions = SessionService();
    await sessions.initialize();
    final adapter = _RecordingAdapter();
    final dio = _dio(sessions, adapter);

    await dio.get<dynamic>(_backendUrl);

    final request = adapter.requests.single;
    final sessionId = request.headers[RequestTraceKeys.sessionHeader] as String;
    final traceId = request.headers[RequestTraceKeys.traceHeader] as String;
    final requestId = request.headers[RequestTraceKeys.requestHeader] as String;
    expect(_uuidV4Pattern.hasMatch(sessionId), isTrue);
    expect(_uuidV4Pattern.hasMatch(traceId), isTrue);
    expect(_uuidV4Pattern.hasMatch(requestId), isTrue);
    expect(sessions.currentSessionId, sessionId);
  });

  test('replayed retry gets a new request ID but keeps its trace ID', () async {
    final sessions = SessionService();
    final adapter = _RecordingAdapter(statuses: [503, 200]);
    final dio = _dio(sessions, adapter);

    await Trace.run('pay', () async {
      try {
        await dio.post<dynamic>(_backendUrl, data: {'amount': 10});
      } on DioException {
        // No retry policy exists in this app; this simulates a caller retry.
      }
      await dio.post<dynamic>(_backendUrl, data: {'amount': 10});
    });

    final first = adapter.requests[0];
    final retry = adapter.requests[1];
    expect(
      first.headers[RequestTraceKeys.requestHeader],
      isNot(retry.headers[RequestTraceKeys.requestHeader]),
    );
    expect(
      first.headers[RequestTraceKeys.traceHeader],
      retry.headers[RequestTraceKeys.traceHeader],
    );
    expect(
      first.headers[RequestTraceKeys.sessionHeader],
      retry.headers[RequestTraceKeys.sessionHeader],
    );
  });

  test('Trace.run reuses a trace ID across multiple calls', () async {
    final sessions = SessionService();
    final adapter = _RecordingAdapter();
    final dio = _dio(sessions, adapter);

    await Trace.run('load-wallet', () async {
      await dio.get<dynamic>(_backendUrl);
      await dio.get<dynamic>('https://api.ridlers.com/core/api/units/');
    });

    expect(adapter.requests, hasLength(2));
    expect(
      adapter.requests[0].headers[RequestTraceKeys.traceHeader],
      adapter.requests[1].headers[RequestTraceKeys.traceHeader],
    );
    expect(
      adapter.requests[0].headers[RequestTraceKeys.requestHeader],
      isNot(adapter.requests[1].headers[RequestTraceKeys.requestHeader]),
    );
  });

  test('explicit Trace.run trace ID is used as a Zone fallback', () async {
    final sessions = SessionService();
    final adapter = _RecordingAdapter();
    final dio = _dio(sessions, adapter);
    const explicitId = '3f6a4d22-c7a4-4b1a-a9e0-305c0e91849a';

    await Trace.run(
      'background-sync',
      () => dio.get<dynamic>(_backendUrl),
      traceId: explicitId,
    );

    expect(
      adapter.requests.single.headers[RequestTraceKeys.traceHeader],
      explicitId,
    );
  });

  test('logout Dio request keeps the old session ID after inactivity', () async {
    var now = DateTime.utc(2026, 11, 12, 12);
    final sessions = SessionService(clock: () => now);
    final oldSessionId = await sessions.recordActivity();
    now = now.add(const Duration(minutes: 31));
    final adapter = _RecordingAdapter();
    final dio = _dio(sessions, adapter);

    await sessions.endSession(
      logoutRequest: () async {
        await dio.post<dynamic>(_backendUrl);
      },
    );

    expect(
      adapter.requests.single.headers[RequestTraceKeys.sessionHeader],
      oldSessionId,
    );
    expect(sessions.currentSessionId, isNull);
  });

  test('does not add tracing headers to lookalike third-party hosts', () async {
    final sessions = SessionService();
    final adapter = _RecordingAdapter();
    final dio = _dio(sessions, adapter);

    await dio.get<dynamic>(
      'https://api.ridlers.com.evil.example/core/api/receipts/123456789',
      options: Options(
        headers: {
          RequestTraceKeys.sessionHeader: 'must-not-leak',
          RequestTraceKeys.traceHeader: 'must-not-leak',
          RequestTraceKeys.requestHeader: 'must-not-leak',
        },
      ),
    );

    final headers = adapter.requests.single.headers;
    expect(headers[RequestTraceKeys.sessionHeader], isNull);
    expect(headers[RequestTraceKeys.traceHeader], isNull);
    expect(headers[RequestTraceKeys.requestHeader], isNull);
  });

  test('logs redact ID-like path segments and omit all query values', () async {
    final sessions = SessionService();
    final adapter = _RecordingAdapter();
    final dio = _dio(sessions, adapter);
    AppLogger.instance.ringBuffer.clear();

    await dio.get<dynamic>(
      'https://api.ridlers.com/core/api/receipts/0241234567',
      queryParameters: {'email': 'name@example.com', 'token': 'private-token'},
    );

    final logs = AppLogger.instance.ringBuffer.lines.join('\n');
    expect(logs, contains('/core/api/receipts/:param'));
    expect(logs, isNot(contains('0241234567')));
    expect(logs, isNot(contains('name@example.com')));
    expect(logs, isNot(contains('private-token')));
  });

  test('sanitizes UUID, long-token, and email-like path segments', () async {
    final sessions = SessionService();
    final adapter = _RecordingAdapter();
    final dio = _dio(sessions, adapter);
    AppLogger.instance.ringBuffer.clear();

    await dio.get<dynamic>(
      'https://api.ridlers.com/core/api/records/'
      '550e8400-e29b-41d4-a716-446655440000/'
      'a1b2c3d4e5f6g7h8/name@example.com',
    );

    final logs = AppLogger.instance.ringBuffer.lines.join('\n');
    expect(logs, contains('/core/api/records/:param/:param/:param'));
    expect(logs, isNot(contains('550e8400-e29b-41d4-a716-446655440000')));
    expect(logs, isNot(contains('a1b2c3d4e5f6g7h8')));
    expect(logs, isNot(contains('name@example.com')));
  });

  test('TRACING_ENABLED false disables header injection', () async {
    final sessions = SessionService();
    final adapter = _RecordingAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    dio.interceptors.add(
      RequestTracingInterceptor(
        sessionService: sessions,
        config: RequestTracingConfig(
          allowedBackendHosts: const ['api.ridlers.com'],
          enabled: false,
        ),
      ),
    );

    await dio.get<dynamic>(_backendUrl);

    final headers = adapter.requests.single.headers;
    expect(headers[RequestTraceKeys.sessionHeader], isNull);
    expect(headers[RequestTraceKeys.traceHeader], isNull);
    expect(headers[RequestTraceKeys.requestHeader], isNull);
  });

  test('request ID extraction follows header, nested body, then client ID', () {
    final headerFirst = _dioError(
      responseHeaders: {'X-Request-Id': ['header-id']},
      body: {
        'error': {'request_id': 'body-id'},
      },
    );
    expect(Exceptions.requestId(headerFirst), 'header-id');

    final nestedBody = _dioError(
      body: {
        'error': {'request_id': 'nested-id'},
      },
    );
    expect(Exceptions.requestId(nestedBody), 'nested-id');
    final jsonStringBody = _dioError(
      body: jsonEncode({
        'error': {'request_id': 'json-string-id'},
      }),
    );
    expect(Exceptions.requestId(jsonStringBody), 'json-string-id');

    final legacyTopLevel = _dioError(body: {'request_id': 'legacy-id'});
    expect(Exceptions.requestId(legacyTopLevel), 'client-id');

    final callerProvidedHeader = DioException(
      requestOptions: RequestOptions(
        path: '/failure',
        headers: {RequestTraceKeys.requestHeader: 'untrusted-client-id'},
      ),
    );
    expect(Exceptions.requestId(callerProvidedHeader), isNull);

    final nonJson = _dioError(body: 'not json');
    expect(Exceptions.requestId(nonJson), 'client-id');

    final malformed = DioException(
      requestOptions: RequestOptions(path: '/failure'),
      response: Response<dynamic>(
        requestOptions: RequestOptions(path: '/failure'),
        statusCode: 500,
        data: const [1, 2, 3],
      ),
    );
    expect(() => Exceptions.requestId(malformed), returnsNormally);
    expect(Exceptions.requestId(malformed), isNull);
  });

  test('HTTP 200 status bodies are passed through unchanged', () async {
    final sessions = SessionService();
    final payload = {'StatusCode': 400, 'StatusDesc': 'Business error'};
    final adapter = _RecordingAdapter(body: jsonEncode(payload));
    final dio = _dio(sessions, adapter);

    final response = await dio.get<dynamic>(_backendUrl);

    expect(response.data, payload);
  });
}

Dio _dio(SessionService sessions, _RecordingAdapter adapter) {
  final dio = Dio()..httpClientAdapter = adapter;
  dio.interceptors.add(
    RequestTracingInterceptor(
      sessionService: sessions,
      config: RequestTracingConfig(),
    ),
  );
  return dio;
}

DioException _dioError({
  Map<String, List<String>> responseHeaders = const {},
  required Object? body,
}) {
  final options = RequestOptions(
    path: '/failure',
    headers: {RequestTraceKeys.requestHeader: 'client-id'},
    extra: {RequestTraceKeys.requestIdExtra: 'client-id'},
  );
  final response = Response<dynamic>(
    requestOptions: options,
    statusCode: 500,
    data: body,
    headers: Headers.fromMap(responseHeaders),
  );
  return DioException(requestOptions: options, response: response);
}

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter({
    this.statuses = const [],
    this.body = '{"ok":true}',
  });

  final List<int> statuses;
  final String body;
  final List<RequestOptions> requests = [];
  var _callCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final index = _callCount++;
    final status = index < statuses.length ? statuses[index] : 200;
    return ResponseBody.fromString(
      body,
      status,
      headers: {Headers.contentTypeHeader: ['application/json']},
    );
  }

  @override
  void close({bool force = false}) {}
}
