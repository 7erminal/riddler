import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';

/// A bounded, in-memory copy of safe structured log records.
class LogRingBuffer {
  LogRingBuffer({this.capacity = 200}) : assert(capacity > 0);

  final int capacity;
  final List<String> _lines = [];

  List<String> get lines => List.unmodifiable(_lines);

  void _add(String line) {
    _lines.add(line);
    if (_lines.length > capacity) {
      _lines.removeRange(0, _lines.length - capacity);
    }
  }

  void clear() => _lines.clear();
}

/// App logger that emits structured records and never logs request payloads.
class AppLogger {
  AppLogger._()
    : _logger = Logger(
        filter: _AppLogFilter(),
        printer: _JsonLinePrinter(),
      );

  static final AppLogger instance = AppLogger._();

  final Logger _logger;
  final LogRingBuffer ringBuffer = LogRingBuffer();

  void debug(String event, [Map<String, Object?> fields = const {}]) =>
      _write(Level.debug, event, fields);

  void info(String event, [Map<String, Object?> fields = const {}]) =>
      _write(Level.info, event, fields);

  void warning(String event, [Map<String, Object?> fields = const {}]) =>
      _write(Level.warning, event, fields);

  void error(String event, [Map<String, Object?> fields = const {}]) =>
      _write(Level.error, event, fields);

  void _write(Level level, String event, Map<String, Object?> fields) {
    if (!_isEnabled(level)) return;

    final record = <String, Object?>{
      'timestamp': DateTime.now().toUtc().toIso8601String(),
      'level': level.name,
      'event': event,
      ..._sanitizeMap(fields),
    };
    final line = jsonEncode(record);
    ringBuffer._add(line);
    _logger.log(level, line);
  }

  static bool _isEnabled(Level level) =>
      kDebugMode || level == Level.warning || level == Level.error;

  static Map<String, Object?> _sanitizeMap(Map<String, Object?> values) {
    final safe = <String, Object?>{};
    for (final entry in values.entries) {
      safe[entry.key] = _sanitizeValue(entry.value, fieldName: entry.key);
    }
    return safe;
  }

  static Object? _sanitizeValue(Object? value, {required String fieldName}) {
    if (_isSensitiveField(fieldName)) return '[REDACTED]';

    if (value is Map) {
      final safe = <String, Object?>{};
      for (final entry in value.entries) {
        final rawKey = entry.key;
        final key = rawKey is String ? rawKey : rawKey.runtimeType.toString();
        safe[key] = _sanitizeValue(entry.value, fieldName: key);
      }
      return safe;
    }
    if (value is Iterable) {
      return value
          .map((item) => _sanitizeValue(item, fieldName: fieldName))
          .toList(growable: false);
    }
    if (value == null || value is num || value is bool || value is String) {
      return value;
    }

    // Avoid calling arbitrary toString implementations; they may contain PII.
    return value.runtimeType.toString();
  }

  static bool _isSensitiveField(String name) {
    final key = name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    return key.contains('authorization') ||
        key.contains('cookie') ||
        key.contains('token') ||
        key.contains('secret') ||
        key.contains('pin') ||
        key.contains('password') ||
        key.contains('query') ||
        key.contains('param') ||
        key.contains('body') ||
        key.contains('payload') ||
        key.contains('data');
  }
}

class _AppLogFilter extends LogFilter {
  @override
  bool shouldLog(LogEvent event) =>
      kDebugMode || event.level == Level.warning || event.level == Level.error;
}

class _JsonLinePrinter extends LogPrinter {
  @override
  List<String> log(LogEvent event) => [event.message.toString()];
}
