import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'package:ridlers/core/utils/appLogger.dart';

/// Manages a non-secret session identifier used only to correlate logs.
///
/// The ID is stored in plain SharedPreferences because it is not an
/// authentication credential. It is created lazily, rotated after inactivity
/// and on successful sign-in, and removed from persistence on logout.
class SessionService {
  SessionService({
    Uuid? uuid,
    DateTime Function()? clock,
  }) : _uuid = uuid ?? Uuid(),
       _clock = clock ?? DateTime.now;

  static final SessionService instance = SessionService();

  static const Duration inactivityTimeout = Duration(minutes: 30);
  static const Object _logoutSessionIdZoneKey = #ridlersLogoutSessionId;
  static const String sessionIdPreferenceKey = 'ridlers_session_id';
  static const String lastActivePreferenceKey = 'ridlers_session_last_active';
  static const String backgroundedAtPreferenceKey =
      'ridlers_session_backgrounded_at';

  final Uuid _uuid;
  final DateTime Function() _clock;

  SharedPreferences? _preferences;
  String? _sessionId;
  DateTime? _lastActiveAt;
  DateTime? _backgroundedAt;
  Future<void>? _initialization;
  Future<void> _persistenceQueue = Future<void>.value();
  bool _initialized = false;

  String? get currentSessionId => _sessionId;
  DateTime? get lastActiveAt => _lastActiveAt;
  DateTime? get backgroundedAt => _backgroundedAt;

  /// Restores a still-valid session, but does not create one if none exists.
  Future<void> initialize() {
    if (_initialized) return Future<void>.value();
    final pending = _initialization;
    if (pending != null) return pending;

    final completer = Completer<void>();
    _initialization = completer.future;
    _restore().whenComplete(() {
      _initialized = true;
      completer.complete();
    });
    return completer.future;
  }

  /// Returns an ID without marking activity. Used at the start of an auth
  /// attempt and before a logout request so that request uses the old ID.
  Future<String> ensureSession() async {
    await initialize();
    final now = _clock();
    final oldId = _sessionId;
    final oldLastActiveAt = _lastActiveAt;
    final oldBackgroundedAt = _backgroundedAt;
    _expireIfNeeded(now);
    if (_sessionId == null) {
      _startSession(now);
    } else if (_lastActiveAt == null) {
      _lastActiveAt = now;
    }
    if (_sessionId != oldId ||
        _lastActiveAt != oldLastActiveAt ||
        _backgroundedAt != oldBackgroundedAt) {
      await _persist();
    }
    return _sessionId!;
  }

  /// Records a navigation event for an existing session. Navigation while
  /// signed out does not create/persist a new session ID after logout.
  Future<void> recordNavigationActivity() async {
    await initialize();
    if (_sessionId == null) return;
    await recordActivity();
  }

  /// Records an API/auth attempt, lazily creating/rotating the ID first.
  Future<String> recordActivity() async {
    await initialize();
    final logoutSessionId = Zone.current[_logoutSessionIdZoneKey];
    if (logoutSessionId is String && logoutSessionId.isNotEmpty) {
      // A logout callback may perform a Dio request while its session is
      // expired. It must still carry the pre-logout ID before it is cleared.
      return logoutSessionId;
    }

    final now = _clock();
    _expireIfNeeded(now);
    if (_sessionId == null) _startSession(now);
    _lastActiveAt = now;
    await _persist();
    return _sessionId!;
  }

  /// Rotates after a successful login/account creation. Failed auth attempts
  /// call [recordActivity] first, so they already have a session ID.
  Future<String> rotateAfterSuccessfulLogin() async {
    await ensureSession();
    final now = _clock();
    final oldId = _sessionId!;
    final newId = _uuid.v4();
    _sessionId = newId;
    _lastActiveAt = now;
    _backgroundedAt = null;
    _logRotation(oldId, newId, 'login');
    await _persist();
    return newId;
  }

  /// Persists a background timestamp. No timer is started while backgrounded.
  Future<void> onBackgrounded() async {
    await initialize();
    if (_sessionId == null || _backgroundedAt != null) return;
    _backgroundedAt = _clock();
    await _persist();
  }

  /// Handles app resume. A long background interval rotates immediately;
  /// shorter intervals defer any total idle check until the next API/navigation
  /// activity, which keeps foreground-idle detection lazy.
  Future<void> onForegrounded() async {
    await initialize();
    final backgroundAt = _backgroundedAt;
    if (backgroundAt == null) return;

    final now = _clock();
    final elapsed = now.difference(backgroundAt);
    if (elapsed >= inactivityTimeout) {
      _rotate(now, 'background_timeout');
    } else {
      _backgroundedAt = null;
    }
    await _persist();
  }

  /// Runs a backend logout request with the current (old) session ID, then
  /// rotates and clears persisted session metadata whether it succeeds or fails.
  Future<void> endSession({Future<void> Function()? logoutRequest}) async {
    await initialize();
    if (logoutRequest != null && _sessionId == null) {
      _startSession(_clock());
    }
    final oldId = _sessionId;

    try {
      if (logoutRequest != null) {
        await runZoned<Future<void>>(
          logoutRequest,
          zoneValues: {_logoutSessionIdZoneKey: oldId},
        );
      }
    } finally {
      if (oldId != null) {
        final newId = _uuid.v4();
        _sessionId = newId;
        _lastActiveAt = _clock();
        _backgroundedAt = null;
        _logRotation(oldId, newId, 'logout');
      }
      // End the old session; the next API/auth attempt lazily starts a fresh
      // anonymous or authenticated logging session.
      _sessionId = null;
      _lastActiveAt = null;
      _backgroundedAt = null;
      await _clearPersistedSession();
    }
  }

  Future<void> _restore() async {
    try {
      _preferences = await SharedPreferences.getInstance();
      _sessionId = _preferences!.getString(sessionIdPreferenceKey);
      _lastActiveAt = _dateFromMillis(
        _preferences!.getInt(lastActivePreferenceKey),
      );
      _backgroundedAt = _dateFromMillis(
        _preferences!.getInt(backgroundedAtPreferenceKey),
      );

      if (_sessionId == null) {
        _lastActiveAt = null;
        _backgroundedAt = null;
        return;
      }

      final now = _clock();
      final backgroundAt = _backgroundedAt;
      final exceededBackgroundTimeout = backgroundAt != null &&
          now.difference(backgroundAt) >= inactivityTimeout;
      if (exceededBackgroundTimeout) {
        _rotate(now, 'background_timeout');
      } else {
        _backgroundedAt = null;
        final lastActiveAt = _lastActiveAt;
        if (lastActiveAt == null ||
            now.difference(lastActiveAt) >= inactivityTimeout) {
          _rotate(now, 'startup_timeout');
        }
      }

      await _persist();
    } catch (_) {
      // Corrupt/unavailable local session metadata must not block app startup.
      _preferences = null;
      _sessionId = null;
      _lastActiveAt = null;
      _backgroundedAt = null;
    }
  }

  void _expireIfNeeded(DateTime now) {
    if (_sessionId == null) return;

    final backgroundAt = _backgroundedAt;
    if (backgroundAt != null) {
      final elapsed = now.difference(backgroundAt);
      if (elapsed >= inactivityTimeout) {
        _rotate(now, 'background_timeout');
        return;
      }
      _backgroundedAt = null;
    }

    final lastActive = _lastActiveAt;
    if (lastActive == null || now.difference(lastActive) >= inactivityTimeout) {
      _rotate(now, 'foreground_timeout');
    }
  }

  void _startSession(DateTime now) {
    _sessionId = _uuid.v4();
    _lastActiveAt = now;
    _backgroundedAt = null;
    AppLogger.instance.debug('session_started', {'session_id': _sessionId!});
  }

  void _rotate(DateTime now, String reason) {
    final oldId = _sessionId;
    final newId = _uuid.v4();
    _sessionId = newId;
    _lastActiveAt = now;
    _backgroundedAt = null;
    if (oldId != null) _logRotation(oldId, newId, reason);
  }

  void _logRotation(String oldId, String newId, String reason) {
    AppLogger.instance.warning('session_rotated', {
      'old_session_id': oldId,
      'new_session_id': newId,
      'reason': reason,
    });
  }

  Future<void> _persist() {
    final sessionId = _sessionId;
    final lastActiveAt = _lastActiveAt;
    final backgroundedAt = _backgroundedAt;
    _persistenceQueue = _persistenceQueue.catchError((_) {}).then((_) async {
      final preferences = await _getPreferences();
      if (preferences == null) return;
      try {
        if (sessionId == null) {
          await preferences.remove(sessionIdPreferenceKey);
        } else {
          await preferences.setString(sessionIdPreferenceKey, sessionId);
        }
        if (lastActiveAt == null) {
          await preferences.remove(lastActivePreferenceKey);
        } else {
          await preferences.setInt(
            lastActivePreferenceKey,
            lastActiveAt.millisecondsSinceEpoch,
          );
        }
        if (backgroundedAt == null) {
          await preferences.remove(backgroundedAtPreferenceKey);
        } else {
          await preferences.setInt(
            backgroundedAtPreferenceKey,
            backgroundedAt.millisecondsSinceEpoch,
          );
        }
      } catch (_) {
        // Tracing metadata is best-effort and must not fail app requests.
      }
    });
    return _persistenceQueue;
  }

  Future<void> _clearPersistedSession() {
    _persistenceQueue = _persistenceQueue.catchError((_) {}).then((_) async {
      final preferences = await _getPreferences();
      if (preferences == null) return;
      try {
        await preferences.remove(sessionIdPreferenceKey);
        await preferences.remove(lastActivePreferenceKey);
        await preferences.remove(backgroundedAtPreferenceKey);
      } catch (_) {
        // Keep logout successful even if local tracing metadata cannot clear.
      }
    });
    return _persistenceQueue;
  }

  Future<SharedPreferences?> _getPreferences() async {
    if (_preferences != null) return _preferences;
    try {
      _preferences = await SharedPreferences.getInstance();
      return _preferences;
    } catch (_) {
      return null;
    }
  }

  static DateTime? _dateFromMillis(int? value) =>
      value == null ? null : DateTime.fromMillisecondsSinceEpoch(value);
}
