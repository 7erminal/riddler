import 'package:ridlers/index.dart';

/// Local phone number + PIN authentication.
///
/// The account lives only on the device: one phone number, a 4-digit PIN,
/// and an optional display name. Everything is persisted via [StorageService].
class AuthService {
  AuthService({SessionService? sessionService})
    : _sessionService = sessionService ?? SessionService.instance;

  final SessionService _sessionService;

  /// Creates the user's account (first time use).
  ///
  /// Returns a failure message when the phone is already registered,
  /// otherwise `null` on success.
  Future<String?> createAccount({
    required String phone,
    required String pin,
    String? name,
  }) async {
    // Ensure even a failed sign-up attempt starts/refreshes a log session.
    await _sessionService.recordActivity();
    final existing = await StorageService.getUser();
    if (existing != null && existing['phone'] == phone) {
      return 'That phone number already has an account.';
    }
    if (pin.length < 4) {
      return 'Pick a PIN of at least 4 digits.';
    }

    await StorageService.saveUser({
      'phone': phone,
      'pin': pin,
      'name': name?.trim().isEmpty == true ? null : name?.trim(),
      'createdAt': DateTime.now().toIso8601String(),
    });
    await StorageService.setLoggedIn(true);
    await _sessionService.rotateAfterSuccessfulLogin();
    systemBloc.updateUserPhone(phone, name?.trim().isEmpty == true ? null : name?.trim());
    return null;
  }

  /// Signs the user back in with phone + PIN.
  Future<String?> login({
    required String phone,
    required String pin,
  }) async {
    // Failed local auth attempts have a session label too, without logging the
    // phone number or PIN.
    await _sessionService.recordActivity();
    final user = await StorageService.getUser();
    if (user == null) return 'No account found for that number.';
    if (user['phone'] != phone) return 'No account found for that number.';
    if (user['pin'] != pin) return 'Wrong PIN. Try again.';

    await StorageService.setLoggedIn(true);
    await _sessionService.rotateAfterSuccessfulLogin();
    systemBloc.updateUserPhone(phone, user['name']?.toString());
    return null;
  }

  Future<bool> isLoggedIn() => StorageService.isLoggedIn();

  /// Checks a PIN against the stored one (used to authorise service actions).
  Future<bool> verifyPin(String pin) async {
    final user = await StorageService.getUser();
    return user != null && user['pin'] == pin;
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
      await _sessionService.endSession(logoutRequest: logoutRequest);
    } finally {
      await StorageService.clearUser();
      systemBloc.clearData();
    }
  }
}
