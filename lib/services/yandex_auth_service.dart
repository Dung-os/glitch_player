import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Persists the Yandex OAuth access token in the platform secure storage.
class YandexAuthService {
  YandexAuthService._();

  static final YandexAuthService instance = YandexAuthService._();

  static const String _tokenKey = 'yandex_access_token';

  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  Future<String?> getToken() async {
    final String? token = await _storage.read(key: _tokenKey);
    final String? trimmed = token?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  Future<void> saveToken(String token) async {
    final String trimmed = token.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(token, 'token', 'Token is empty');
    }
    await _storage.write(key: _tokenKey, value: trimmed);
  }

  Future<void> logout() async {
    await _storage.delete(key: _tokenKey);
  }
}
