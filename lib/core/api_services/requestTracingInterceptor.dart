import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import 'package:ridlers/core/errors/exceptions.dart';
import 'package:ridlers/core/services/sessionService.dart';
import 'package:ridlers/core/utils/appLogger.dart';
import 'package:ridlers/core/utils/trace.dart';
import 'requestTracingConfig.dart';

class RequestTraceKeys {
  RequestTraceKeys._();

  static const String sessionHeader = 'X-Session-Id';
  static const String traceHeader = 'X-Trace-Id';
  static const String requestHeader = 'X-Request-Id';

  static const String traceIdExtra = 'ridlers.traceId';
  static const String requestIdExtra = 'ridlers.requestId';
  static const String sessionIdExtra = 'ridlers.sessionId';
  static const String startedAtExtra = 'ridlers.requestStartedAt';
  static const String trackedExtra = 'ridlers.requestTraced';
}

/// Adds tracing metadata only to allowlisted backend requests and logs safe
/// request/response metadata. A fresh request ID is generated on each onRequest
/// pass, including when a Dio retry replays the request through the chain.
class RequestTracingInterceptor extends Interceptor {
  RequestTracingInterceptor({
    required SessionService sessionService,
    required RequestTracingConfig config,
    AppLogger? logger,
    Uuid? uuid,
    DateTime Function()? clock,
  }) : _sessionService = sessionService,
       _config = config,
       _logger = logger ?? AppLogger.instance,
       _uuid = uuid ?? Uuid(),
       _clock = clock ?? DateTime.now;

  final SessionService _sessionService;
  final RequestTracingConfig _config;
  final AppLogger _logger;
  final Uuid _uuid;
  final DateTime Function() _clock;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final uri = options.uri;
    if (!_config.allows(uri)) {
      _removeTracingHeaders(options.headers);
      try {
        // API activity counts toward the session timeout, even when a future
        // API client is used for a non-backend request. No IDs are sent/logged.
        await _sessionService.recordActivity();
      } catch (_) {
        // Session bookkeeping must never prevent a third-party request.
      }
      handler.next(options);
      return;
    }

    try {
      final now = _clock();
      final sessionId = await _sessionService.recordActivity();
      final explicitTraceId =
          _nonEmpty(options.extra[RequestTraceKeys.traceIdExtra]);
      final zoneTraceId = Trace.currentTraceId;
      final String traceId;
      if (explicitTraceId != null &&
          Trace.isValidTraceId(explicitTraceId)) {
        traceId = explicitTraceId;
      } else if (zoneTraceId != null && Trace.isValidTraceId(zoneTraceId)) {
        traceId = zoneTraceId;
      } else {
        traceId = _uuid.v4();
      }
      final requestId = _uuid.v4();
      final path = _safePath(uri);

      options.extra[RequestTraceKeys.sessionIdExtra] = sessionId;
      options.extra[RequestTraceKeys.traceIdExtra] = traceId;
      options.extra[RequestTraceKeys.requestIdExtra] = requestId;
      options.extra[RequestTraceKeys.startedAtExtra] = now;
      options.extra[RequestTraceKeys.trackedExtra] = true;

      _removeTracingHeaders(options.headers);
      if (_config.enabled) {
        options.headers[RequestTraceKeys.sessionHeader] = sessionId;
        options.headers[RequestTraceKeys.traceHeader] = traceId;
        options.headers[RequestTraceKeys.requestHeader] = requestId;
      }

      _logger.debug('http_request_start', {
        'method': options.method,
        'path': path,
        'session_id': sessionId,
        'trace_id': traceId,
        'request_id': requestId,
      });
      handler.next(options);
    } catch (error) {
      // Tracing is best-effort: an initialization/logging issue must not block
      // an otherwise valid request to our backend.
      _logger.error('http_tracing_setup_failed', {
        'method': options.method,
        'path': _safePath(uri),
        'error_type': error.runtimeType.toString(),
      });
      handler.next(options);
    }
  }

  @override
  void onResponse(Response<dynamic> response, ResponseInterceptorHandler handler) {
    final options = response.requestOptions;
    if (options.extra[RequestTraceKeys.trackedExtra] == true) {
      final startedAt = options.extra[RequestTraceKeys.startedAtExtra];
      _logger.debug('http_request_end', {
        'method': options.method,
        'path': _safePath(options.uri),
        'duration_ms': _durationMs(startedAt),
        'status': response.statusCode,
        'session_id': options.extra[RequestTraceKeys.sessionIdExtra],
        'trace_id': options.extra[RequestTraceKeys.traceIdExtra],
        'request_id': options.extra[RequestTraceKeys.requestIdExtra],
      });
    }
    handler.next(response);
  }

  @override
  void onError(DioException error, ErrorInterceptorHandler handler) {
    final options = error.requestOptions;
    if (options.extra[RequestTraceKeys.trackedExtra] == true) {
      final serverRequestId = Exceptions.responseRequestId(error);
      final status = error.response?.statusCode;
      final fields = <String, Object?>{
        'method': options.method,
        'path': _safePath(options.uri),
        'duration_ms': _durationMs(
          options.extra[RequestTraceKeys.startedAtExtra],
        ),
        'status': status,
        'session_id': options.extra[RequestTraceKeys.sessionIdExtra],
        'trace_id': options.extra[RequestTraceKeys.traceIdExtra],
        'request_id': options.extra[RequestTraceKeys.requestIdExtra],
        'error_type': error.type.name,
      };
      if (serverRequestId != null && Trace.isValidTraceId(serverRequestId)) {
        fields['server_request_id'] = serverRequestId;
      }

      if (status != null && status < 500) {
        _logger.warning('http_request_failed', fields);
      } else {
        _logger.error('http_request_failed', fields);
      }
    }
    handler.next(error);
  }

  static String? _nonEmpty(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static void _removeTracingHeaders(Map<String, dynamic> headers) {
    const names = {
      'x-session-id',
      'x-trace-id',
      'x-request-id',
    };
    final keysToRemove = headers.keys
        .where((key) => names.contains(key.toLowerCase()))
        .toList(growable: false);
    for (final key in keysToRemove) {
      headers.remove(key);
    }
  }

  static final RegExp _numericSegment = RegExp(r'^\d+$');
  static final RegExp _uuidSegment = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
  );
  static final RegExp _longTokenSegment = RegExp(r'^[A-Za-z0-9._~-]{16,}$');
  static const Set<String> _knownRouteSegments = {
    'allocation-rule',
    'api',
    'archive',
    'auth',
    'cards',
    'config',
    'configs',
    'core',
    'currencies',
    'deposits',
    'funding-sources',
    'fx',
    'group-wallets',
    'login',
    'logout',
    'me',
    'payments',
    'pockets',
    'receipts',
    'records',
    'register',
    'transactions',
    'units',
    'v1',
    'wallets',
    'withdrawals',
  };

  static String _safePath(Uri uri) {
    final segments = uri.pathSegments.map((segment) {
      final lower = segment.toLowerCase();
      final looksLikeId = _numericSegment.hasMatch(segment) ||
          _uuidSegment.hasMatch(segment) ||
          _longTokenSegment.hasMatch(segment) ||
          segment.contains('@');
      if (looksLikeId || !_knownRouteSegments.contains(lower)) return ':param';
      return segment;
    });
    final path = '/${segments.join('/')}';
    return path == '/' ? path : path.replaceAll(RegExp(r'/+'), '/');
  }

  int? _durationMs(Object? value) {
    if (value is! DateTime) return null;
    return _clock().difference(value).inMilliseconds;
  }
}
