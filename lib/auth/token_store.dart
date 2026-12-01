import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'models.dart';

/// Access token hanya disimpan di memori; refresh token disimpan aman di perangkat.
class TokenStore {
  TokenStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  static const _refreshKey = 'refresh_token';
  static const _expiresKey = 'refresh_expires_at';

  final FlutterSecureStorage _storage;
  String? _accessToken;

  String? get accessToken => _accessToken;

  Future<void> save(Tokens tokens) async {
    _accessToken = tokens.accessToken;
    await Future.wait([
      _storage.write(key: _refreshKey, value: tokens.refreshToken),
      _storage.write(
        key: _expiresKey,
        value: tokens.refreshExpiresAt.toUtc().toIso8601String(),
      ),
    ]);
  }

  Future<String?> refreshToken() async {
    final token = await _storage.read(key: _refreshKey);
    if (token == null) return null;
    final expiry = DateTime.tryParse(
      await _storage.read(key: _expiresKey) ?? '',
    );
    if (expiry != null && expiry.isBefore(DateTime.now().toUtc())) {
      await clear();
      return null;
    }
    return token;
  }

  Future<void> clear() async {
    _accessToken = null;
    await Future.wait([
      _storage.delete(key: _refreshKey),
      _storage.delete(key: _expiresKey),
    ]);
  }
}
