import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The signed-in customer's access token and when it stops working.
///
/// Only the access token is kept. The gateway has no refresh route (the auth
/// service's refresh endpoint issues tokens the gateway refuses), so when the
/// token expires the user signs in again with their PIN.
class AuthTokens {
  const AuthTokens({required this.accessToken, required this.expiresAt});

  final String accessToken;
  final DateTime expiresAt;

  bool get isExpired => !DateTime.now().isBefore(expiresAt);
}

/// Where the access token lives between app launches.
abstract class TokenStore {
  Future<AuthTokens?> read();
  Future<void> write(AuthTokens tokens);
  Future<void> clear();
}

/// Keychain (iOS) / Keystore-backed storage (Android). Used by the real app.
class SecureTokenStore implements TokenStore {
  SecureTokenStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _tokenKey = 'ridlers_access_token';
  static const _expiryKey = 'ridlers_access_token_expiry';

  final FlutterSecureStorage _storage;

  @override
  Future<AuthTokens?> read() async {
    try {
      final token = await _storage.read(key: _tokenKey);
      final expiry = await _storage.read(key: _expiryKey);
      if (token == null || token.isEmpty || expiry == null) return null;
      final millis = int.tryParse(expiry);
      if (millis == null) return null;
      return AuthTokens(
        accessToken: token,
        expiresAt: DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true),
      );
    } catch (_) {
      // A broken keystore means "not signed in", never a crash.
      return null;
    }
  }

  @override
  Future<void> write(AuthTokens tokens) async {
    await _storage.write(key: _tokenKey, value: tokens.accessToken);
    await _storage.write(
      key: _expiryKey,
      value: tokens.expiresAt.toUtc().millisecondsSinceEpoch.toString(),
    );
  }

  @override
  Future<void> clear() async {
    try {
      await _storage.delete(key: _tokenKey);
      await _storage.delete(key: _expiryKey);
    } catch (_) {
      // Nothing more can be done; the in-memory copy is cleared by the caller.
    }
  }
}

/// Keeps the token in memory only. Used by tests and as a safe fallback.
class MemoryTokenStore implements TokenStore {
  AuthTokens? _tokens;

  @override
  Future<AuthTokens?> read() async => _tokens;

  @override
  Future<void> write(AuthTokens tokens) async => _tokens = tokens;

  @override
  Future<void> clear() async => _tokens = null;
}
