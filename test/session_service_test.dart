import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ridlers/core/services/sessionService.dart';

void main() {
  late DateTime now;
  late SessionService sessions;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    now = DateTime.utc(2026, 11, 12, 12);
    sessions = SessionService(clock: () => now);
    await sessions.initialize();
  });

  test('creates an ID lazily and rotates after foreground inactivity', () async {
    expect(sessions.currentSessionId, isNull);
    final first = await sessions.recordActivity();
    expect(first, isNotEmpty);

    now = now.add(const Duration(minutes: 29));
    expect(await sessions.recordActivity(), first);

    now = now.add(SessionService.inactivityTimeout);
    final rotated = await sessions.recordActivity();
    expect(rotated, isNot(first));
  });

  test('rotates on resume after 30 minutes in the background', () async {
    final first = await sessions.recordActivity();
    now = now.add(const Duration(minutes: 3));
    await sessions.onBackgrounded();

    now = now.add(SessionService.inactivityTimeout);
    await sessions.onForegrounded();

    expect(sessions.currentSessionId, isNot(first));
  });

  test('short background intervals defer total idle checks until next activity', () async {
    final first = await sessions.recordActivity();
    now = now.add(const Duration(minutes: 25));
    await sessions.onBackgrounded();
    now = now.add(const Duration(minutes: 10));
    await sessions.onForegrounded();

    // Resume alone is not an idle timer; the next API/navigation event checks
    // the full interval since foreground activity, including this background.
    expect(sessions.currentSessionId, first);
    expect(await sessions.recordActivity(), isNot(first));
  });

  test('foreground timeout is checked lazily on the next activity', () async {
    final first = await sessions.recordActivity();
    now = now.add(SessionService.inactivityTimeout);

    // No timer is running; the next API/navigation activity performs the check.
    expect(await sessions.recordActivity(), isNot(first));
  });

  test('successful login rotates the ID', () async {
    final first = await sessions.recordActivity();
    final next = await sessions.rotateAfterSuccessfulLogin();
    expect(next, isNot(first));
  });

  test('navigation while logged out does not create a session', () async {
    await sessions.recordNavigationActivity();
    expect(sessions.currentSessionId, isNull);
  });

  test('logout callback sees the old ID even after it has expired', () async {
    final oldId = await sessions.recordActivity();
    now = now.add(const Duration(minutes: 31));
    String? requestSessionId;

    await sessions.endSession(
      logoutRequest: () async {
        requestSessionId = await sessions.recordActivity();
      },
    );

    expect(requestSessionId, oldId);
    expect(sessions.currentSessionId, isNull);
  });

  test('logout callback sees the old ID and ID rotates even if it fails', () async {
    final oldId = await sessions.recordActivity();
    String? requestSessionId;

    await expectLater(
      sessions.endSession(
        logoutRequest: () async {
          requestSessionId = await sessions.recordActivity();
          throw StateError('simulated logout failure');
        },
      ),
      throwsA(isA<StateError>()),
    );

    expect(requestSessionId, oldId);
    expect(sessions.currentSessionId, isNull);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString(SessionService.sessionIdPreferenceKey), isNull);
    expect(preferences.getInt(SessionService.lastActivePreferenceKey), isNull);
  });

  test('restart reuses only a session with activity less than 30 minutes ago', () async {
    final first = await sessions.recordActivity();

    now = now.add(const Duration(minutes: 29));
    final freshProcess = SessionService(clock: () => now);
    await freshProcess.initialize();
    expect(freshProcess.currentSessionId, first);

    now = now.add(const Duration(minutes: 30));
    final expiredProcess = SessionService(clock: () => now);
    await expiredProcess.initialize();
    expect(expiredProcess.currentSessionId, isNot(first));
  });
}
