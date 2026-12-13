import 'dart:async';

import 'package:uuid/uuid.dart';

/// Propagates one trace ID through all async work started for a user action.
///
/// The action label is kept in the Zone for application code only and is never
/// written to logs. Pass [traceId] explicitly when work crosses an isolate.
class Trace {
  Trace._();

  static const Object _traceIdZoneKey = #ridlersTraceId;
  static const Object _actionZoneKey = #ridlersTraceAction;
  static final Uuid _uuid = Uuid();

  static String? get currentTraceId =>
      Zone.current[_traceIdZoneKey] as String?;

  static String? get currentAction => Zone.current[_actionZoneKey] as String?;

  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[47][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
  );

  static bool isValidTraceId(String value) => _uuidPattern.hasMatch(value);

  static Future<T> run<T>(
    String action,
    FutureOr<T> Function() callback, {
    String? traceId,
  }) async {
    final explicitId = _nonEmpty(traceId);
    final inheritedId = currentTraceId;
    final String chosenId;
    if (explicitId != null && isValidTraceId(explicitId)) {
      chosenId = explicitId;
    } else if (inheritedId != null && isValidTraceId(inheritedId)) {
      chosenId = inheritedId;
    } else {
      chosenId = _uuid.v4();
    }
    return await runZoned<FutureOr<T>>(
      callback,
      zoneValues: {
        _traceIdZoneKey: chosenId,
        _actionZoneKey: action,
      },
    );
  }

  static String? _nonEmpty(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}
