import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import 'models.dart';
import 'token_store.dart';

class ApiClient {
  ApiClient({required this.tokenStore, http.Client? client, String? baseUrl})
    : _http = client ?? http.Client(),
      _baseUrl = baseUrl ?? authApiBaseUrl;

  final TokenStore tokenStore;
  final http.Client _http;
  final String _baseUrl;
  static const _timeout = Duration(seconds: 20);
  Future<void>? _refreshing;

  Future<({AppUser user, Tokens tokens})> loginWithGoogle({
    required String idToken,
    String? deviceName,
  }) async {
    final data = await _send(
      'POST',
      '/auth/google',
      body: {
        'id_token': idToken,
        if (deviceName != null && deviceName.isNotEmpty)
          'device_name': deviceName,
      },
    );
    return (
      user: AppUser.fromJson(data!['user'] as Map<String, dynamic>),
      tokens: Tokens.fromJson(data['tokens'] as Map<String, dynamic>),
    );
  }

  Future<AppUser> me() async {
    final data = await authed(
      (token) => _send('GET', '/auth/me', accessToken: token),
    );
    return AppUser.fromJson(data!['user'] as Map<String, dynamic>);
  }

  Future<void> logout(String refreshToken) async {
    await _send('POST', '/auth/logout', body: {'refresh_token': refreshToken});
  }

  Future<Map<String, dynamic>?> authed(
    Future<Map<String, dynamic>?> Function(String? token) send,
  ) async {
    if (tokenStore.accessToken == null) await refreshOnce();
    try {
      return await send(tokenStore.accessToken);
    } on ApiException catch (error) {
      if (error.status == 401 && error.code == 'ACCESS_TOKEN_EXPIRED') {
        await refreshOnce();
        return send(tokenStore.accessToken);
      }
      rethrow;
    }
  }

  Future<void> refreshOnce() =>
      _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);

  Future<void> _doRefresh() async {
    final refresh = await tokenStore.refreshToken();
    if (refresh == null) {
      throw const ApiException(
        code: 'REFRESH_TOKEN_INVALID',
        message: 'Sesi tidak ditemukan.',
      );
    }
    try {
      final data = await _send(
        'POST',
        '/auth/refresh',
        body: {'refresh_token': refresh},
      );
      await tokenStore.save(
        Tokens.fromJson(data!['tokens'] as Map<String, dynamic>),
      );
    } on ApiException catch (error) {
      if (error.code == 'REFRESH_TOKEN_INVALID' ||
          error.code == 'ACCOUNT_DISABLED') {
        await tokenStore.clear();
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>?> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? accessToken,
  }) async {
    final request = http.Request(method, Uri.parse('$_baseUrl$path'))
      ..headers['Accept'] = 'application/json';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    if (accessToken != null) {
      request.headers['Authorization'] = 'Bearer $accessToken';
    }

    late final http.Response response;
    try {
      response = await http.Response.fromStream(
        await _http.send(request).timeout(_timeout),
      ).timeout(_timeout);
    } on Object {
      throw const ApiException(
        code: ApiException.network,
        message: 'Tidak dapat terhubung ke server.',
      );
    }
    if (response.statusCode == 204) return null;

    Map<String, dynamic>? json;
    try {
      json =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    } on Object {
      json = null;
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = json?['data'];
      if (data is Map<String, dynamic>) return data;
      throw ApiException(
        code: 'BAD_RESPONSE',
        message: 'Respons server tidak dikenali.',
        status: response.statusCode,
      );
    }
    final error = json?['error'];
    throw ApiException(
      code: error is Map ? (error['code'] as String? ?? 'UNKNOWN') : 'UNKNOWN',
      message: error is Map
          ? (error['message'] as String? ?? 'Terjadi kesalahan.')
          : 'Terjadi kesalahan.',
      status: response.statusCode,
      requestId: json?['request_id'] as String?,
    );
  }
}
