import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:ridlers/core/api_services/api_caller.dart';
import 'package:ridlers/core/api_services/api_paths.dart';
import 'package:ridlers/core/services/tokenStore.dart';
import 'package:ridlers/core/utils/appLogger.dart';

/// What the gateway sent back, in the shape every gateway answer has:
/// `{Success, StatusMessage, Result}` plus `ErrorCode`, `RequestId` and
/// `NextCursor` when they apply.
class GatewayResponse {
  const GatewayResponse({
    required this.status,
    required this.success,
    required this.message,
    this.result,
    this.errorCode,
    this.requestId,
    this.nextCursor,
    this.headers = const {},
  });

  /// HTTP status; 0 when the request never reached the gateway.
  final int status;
  final bool success;
  final String message;
  final dynamic result;
  final String? errorCode;
  final String? requestId;
  final String? nextCursor;

  /// Lower-cased response headers (first value of each).
  final Map<String, String> headers;

  bool get networkFailure => status == 0;

  Map<String, dynamic>? get resultMap =>
      result is Map ? Map<String, dynamic>.from(result as Map) : null;

  List<dynamic> get resultList => result is List ? result as List : const [];

  /// The wallet's version, used for optimistic concurrency (`If-Match`).
  String? get etag => headers['etag'];

  factory GatewayResponse.failure(
    String message, {
    int status = 0,
    String? errorCode,
    String? requestId,
  }) => GatewayResponse(
    status: status,
    success: false,
    message: message,
    errorCode: errorCode,
    requestId: requestId,
  );
}

/// Talks to the Ridlers gateway. It reuses the app's Dio instance so every
/// call carries the session, trace and request IDs (see
/// RequestTracingInterceptor), and adds the signed-in customer's bearer token.
///
/// Nothing here logs request or response bodies, tokens or phone numbers.
class GatewayClient {
  GatewayClient({Dio? dio, TokenStore? tokenStore})
    : _dioOverride = dio,
      _tokens = tokenStore ?? MemoryTokenStore();

  /// The app-wide client. [useSecureStorage] is switched on in `main`.
  static final GatewayClient instance = GatewayClient();

  final Dio? _dioOverride;
  TokenStore _tokens;
  AuthTokens? _cached;
  bool _restored = false;

  /// Called after the gateway rejects the token (expired, revoked, forged).
  /// The token has already been discarded when this runs.
  Future<void> Function()? onSessionExpired;

  Dio get _dio => _dioOverride ?? ApisCaller.instance.dio;

  /// Switches token persistence (the app uses the secure keystore).
  void useTokenStore(TokenStore store) {
    _tokens = store;
    _cached = null;
    _restored = false;
  }

  /// Loads the saved token once. Safe to call repeatedly.
  Future<void> restore() async {
    if (_restored) return;
    _cached = await _tokens.read();
    _restored = true;
    final tokens = _cached;
    if (tokens != null && tokens.isExpired) {
      _cached = null;
      await _tokens.clear();
    }
  }

  /// True when a not-yet-expired token is held.
  Future<bool> hasSession() async {
    await restore();
    final tokens = _cached;
    return tokens != null && !tokens.isExpired;
  }

  Future<void> saveSession(String accessToken, int expiresInSeconds) async {
    final lifetime = expiresInSeconds > 0 ? expiresInSeconds : 3600;
    // Treat the token as expired a little early so a request is never sent
    // with a token that dies on the way.
    final expiresAt = DateTime.now().add(Duration(seconds: lifetime - 30));
    final tokens = AuthTokens(accessToken: accessToken, expiresAt: expiresAt);
    _cached = tokens;
    _restored = true;
    await _tokens.write(tokens);
  }

  Future<void> clearSession() async {
    _cached = null;
    _restored = true;
    await _tokens.clear();
  }

  // ---- Raw requests --------------------------------------------------------

  Future<GatewayResponse> get(
    String path, {
    Map<String, String>? query,
    bool auth = true,
  }) => send('GET', path, query: query, auth: auth);

  Future<GatewayResponse> post(
    String path, {
    Object? body,
    bool auth = true,
    String? idempotencyKey,
  }) => send('POST', path, body: body, auth: auth, idempotencyKey: idempotencyKey);

  Future<GatewayResponse> put(String path, {Object? body}) =>
      send('PUT', path, body: body);

  Future<GatewayResponse> patch(String path, {Object? body, String? ifMatch}) =>
      send('PATCH', path, body: body, ifMatch: ifMatch);

  Future<GatewayResponse> delete(String path) => send('DELETE', path);

  Future<GatewayResponse> send(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    bool auth = true,
    String? idempotencyKey,
    String? ifMatch,
  }) async {
    final headers = <String, dynamic>{'Accept': 'application/json'};
    if (auth) {
      await restore();
      final tokens = _cached;
      if (tokens == null || tokens.isExpired) {
        return GatewayResponse.failure(
          'Please sign in again.',
          status: 401,
          errorCode: 'unauthenticated',
        );
      }
      headers['Authorization'] = 'Bearer ${tokens.accessToken}';
    }
    if (idempotencyKey != null) headers['Idempotency-Key'] = idempotencyKey;
    if (ifMatch != null) headers['If-Match'] = ifMatch;

    final Response<dynamic> response;
    try {
      response = await _dio.request<dynamic>(
        '${ApiPaths.baseUrl}$path',
        data: body,
        queryParameters: query,
        options: Options(
          method: method,
          headers: headers,
          contentType: body == null ? null : Headers.jsonContentType,
          // Every gateway answer, including 4xx and 5xx, carries a JSON body
          // that this class turns into a GatewayResponse.
          validateStatus: (_) => true,
          responseType: ResponseType.json,
        ),
      );
    } on DioException catch (error) {
      AppLogger.instance.warning('gateway_unreachable', {
        'method': method,
        'error_type': error.type.name,
      });
      return GatewayResponse.failure(_networkMessage(error));
    } catch (error) {
      AppLogger.instance.error('gateway_call_failed', {
        'method': method,
        'error_type': error.runtimeType.toString(),
      });
      return GatewayResponse.failure('Something went wrong. Please try again.');
    }

    final parsed = parse(response);
    if (auth &&
        parsed.status == 401 &&
        (parsed.errorCode == 'invalid_token' ||
            parsed.errorCode == 'unauthenticated')) {
      await clearSession();
      final callback = onSessionExpired;
      if (callback != null) await callback();
    }
    if (!parsed.success && parsed.status >= 500) {
      AppLogger.instance.warning('gateway_error_response', {
        'method': method,
        'status': parsed.status,
        if (parsed.errorCode != null) 'error_code': parsed.errorCode,
        if (parsed.requestId != null) 'server_request_id': parsed.requestId,
      });
    }
    return parsed;
  }

  /// Turns a raw Dio response into a [GatewayResponse]. Public for tests.
  static GatewayResponse parse(Response<dynamic> response) {
    final status = response.statusCode ?? 0;
    final headers = <String, String>{};
    response.headers.forEach((name, values) {
      if (values.isNotEmpty) headers[name.toLowerCase()] = values.first;
    });
    final headerRequestId = headers['x-request-id'];

    dynamic data = response.data;
    if (data is String && data.isNotEmpty) {
      try {
        data = jsonDecode(data);
      } on FormatException {
        data = null;
      }
    }
    if (data is Map && data.containsKey('Success')) {
      final body = Map<String, dynamic>.from(data);
      return GatewayResponse(
        status: status,
        success: body['Success'] == true,
        message: (body['StatusMessage'] as String?) ?? '',
        result: body['Result'],
        errorCode: body['ErrorCode'] as String?,
        requestId: headerRequestId ?? body['RequestId'] as String?,
        nextCursor: body['NextCursor'] as String?,
        headers: headers,
      );
    }
    return GatewayResponse(
      status: status,
      success: false,
      message: 'The server sent an unexpected answer.',
      errorCode: 'bad_response',
      requestId: headerRequestId,
      headers: headers,
    );
  }

  static String _networkMessage(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return 'The server is taking too long to respond. Try again.';
      case DioExceptionType.connectionError:
        return 'Can\'t reach Ridlers. Check your connection.';
      default:
        return 'Something went wrong. Please try again.';
    }
  }
}
