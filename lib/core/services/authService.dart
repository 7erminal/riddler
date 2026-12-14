import 'package:ridlers/core/api_services/gatewayClient.dart';
import 'package:ridlers/core/errors/failures.dart';
import 'package:ridlers/core/utils/appLogger.dart';
import 'package:ridlers/core/utils/trace.dart';
import 'package:ridlers/index.dart';

/// Phone number + PIN sign-in against the Ridlers gateway.
///
/// The gateway checks the PIN with the authentication service and returns an
/// access token. The token is kept in the device keystore (see
/// [TokenStore]); the PIN is never stored on the phone.
class AuthService {
  AuthService({
    SessionService? sessionService,
    GatewayClient? client,
    Future<void> Function()? onSignedIn,
  }) : _sessionService = sessionService ?? SessionService.instance,
       _client = client ?? GatewayClient.instance,
       _onSignedIn = onSignedIn;

  final SessionService _sessionService;
  final GatewayClient _client;
  final Future<void> Function()? _onSignedIn;

  /// Creates the user's account (first time use) and signs them in.
  ///
  /// Returns a message for problems found on the phone (null on success).
  /// Problems reported by the server throw a [ServerFailure] whose
  /// `requestId` the screen shows so support can find the request.
  Future<String?> createAccount({
    required String phone,
    required String pin,
    String? name,
  }) {
    return Trace.run('auth.register', () async {
      // Ensure even a failed sign-up attempt starts/refreshes a log session.
      await _sessionService.recordActivity();
      final cleanName = name?.trim() ?? '';
      if (cleanName.isEmpty) return 'Enter your name.';
      if (pin.length < 4) return 'Pick a PIN of at least 4 digits.';

      final response = await _client.post(
        '/v1/auth/register',
        auth: false,
        body: {'Name': cleanName, 'Phone': phone, 'Pin': pin},
      );
      if (!response.success) _throwFailure(response);
      await _startSession(phone, response);
      return null;
    });
  }

  /// Signs the user back in with phone + PIN.
  Future<String?> login({required String phone, required String pin}) {
    return Trace.run('auth.login', () async {
      // Failed attempts have a session label too, without logging the phone
      // number or PIN.
      await _sessionService.recordActivity();
      final response = await _client.post(
        '/v1/auth/login',
        auth: false,
        body: {'Phone': phone, 'Pin': pin},
      );
      if (!response.success) _throwFailure(response);
      await _startSession(phone, response);
      return null;
    });
  }

  /// True when a saved, unexpired token exists and the user signed in on this
  /// device. Expired tokens count as signed out: the user enters their PIN.
  Future<bool> isLoggedIn() async {
    if (!await StorageService.isLoggedIn()) return false;
    if (await _client.hasSession()) return true;
    // Token gone or expired: show the sign-in screen next time.
    await StorageService.setLoggedIn(false);
    return false;
  }

  /// Restores the display name and phone after an app restart.
  Future<void> restoreUser() async {
    final user = await StorageService.getUser();
    if (user == null) return;
    systemBloc.updateUserPhone(
      user['phone']?.toString() ?? '',
      user['name']?.toString(),
    );
  }

  /// Checks a PIN (used to authorise payments). The PIN is verified by the
  /// server, never against anything on the phone. A wrong PIN counts toward
  /// the same lockout as a failed sign-in.
  Future<bool> verifyPin(String pin) async {
    final user = await StorageService.getUser();
    final phone = user?['phone']?.toString();
    if (phone == null || phone.isEmpty) return false;
    return Trace.run('auth.verify_pin', () async {
      final response = await _client.post(
        '/v1/auth/login',
        auth: false,
        body: {'Phone': phone, 'Pin': pin},
      );
      if (!response.success) return false;
      // The check issued a fresh token; keep using it.
      await _saveToken(response);
      return true;
    });
  }

  Future<String?> currentPhone() async {
    final user = await StorageService.getUser();
    return user?['phone']?.toString();
  }

  /// If [logoutRequest] is supplied, it runs before rotation so the request
  /// carries the old session ID. Session rotation and local clearing still
  /// happen if that request fails.
  Future<void> logout({Future<void> Function()? logoutRequest}) async {
    try {
      await _sessionService.endSession(
        logoutRequest: logoutRequest ?? _signOutOnServer,
      );
    } finally {
      await _client.clearSession();
      await StorageService.clearUser();
      await StorageService.clearServerBackedCache();
      walletBloc.setWallets(const []);
      walletBloc.setTransactions(const []);
      systemBloc.clearData();
    }
  }

  /// Called when the gateway says the token is no longer valid.
  Future<void> handleExpiredSession() async {
    await StorageService.setLoggedIn(false);
    systemBloc.clearData();
  }

  Future<void> _signOutOnServer() async {
    if (!await _client.hasSession()) return;
    await _client.post('/v1/auth/logout');
  }

  Future<void> _startSession(String phone, GatewayResponse response) async {
    final result = response.resultMap ?? const <String, dynamic>{};
    final customer = result['Customer'] is Map
        ? Map<String, dynamic>.from(result['Customer'] as Map)
        : const <String, dynamic>{};
    final name = (customer['Name'] as String?)?.trim();
    final previous = await StorageService.getUser();
    final sameCustomer =
        previous != null &&
        previous['customerId'] != null &&
        previous['customerId'] == customer['CustomerId'];
    if (!sameCustomer) {
      // Another customer on this device: never show the previous one's cache.
      await StorageService.clearServerBackedCache();
    }

    await _saveToken(response);
    await StorageService.saveUser({
      'phone': phone,
      'name': (name == null || name.isEmpty) ? null : name,
      'customerId': customer['CustomerId'],
      'signedInAt': DateTime.now().toIso8601String(),
    });
    await StorageService.setLoggedIn(true);
    await _sessionService.rotateAfterSuccessfulLogin();
    systemBloc.updateUserPhone(phone, name);
    AppLogger.instance.info('auth_signed_in');
    try {
      await _onSignedIn?.call();
    } catch (error) {
      // The user is signed in either way; the wallet screen can retry.
      AppLogger.instance.warning('auth_post_sign_in_failed', {
        'error_type': error.runtimeType.toString(),
      });
    }
  }

  Future<void> _saveToken(GatewayResponse response) async {
    final result = response.resultMap ?? const <String, dynamic>{};
    final token = result['AccessToken'] as String?;
    if (token == null || token.isEmpty) {
      throw const ServerFailure(
        message: 'The server sent an unexpected answer.',
      );
    }
    final seconds = (result['ExpiresIn'] as num?)?.toInt() ?? 3600;
    await _client.saveSession(token, seconds);
  }

  Never _throwFailure(GatewayResponse response) {
    throw ServerFailure(
      message: response.message.isEmpty
          ? 'Something went wrong. Please try again.'
          : response.message,
      requestId: response.requestId,
    );
  }
}
