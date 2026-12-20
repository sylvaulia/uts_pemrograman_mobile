import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../config.dart';
import 'models.dart';
import 'token_store.dart';

const double defaultLowStockThreshold = 5;

class ApiClient {
  ApiClient({
    required this.tokenStore,
    http.Client? client,
    String? baseUrl,
    String? businessBaseUrl,
  }) : _http = client ?? http.Client(),
       _baseUrl = baseUrl ?? authApiBaseUrl,
       _businessBaseUrl = businessBaseUrl ?? businessApiBaseUrl;

  final TokenStore tokenStore;
  final http.Client _http;
  final String _baseUrl;
  final String _businessBaseUrl;
  static const _timeout = Duration(seconds: 20);
  Future<void>? _refreshing;
  static final Random _random = Random.secure();

  static String _newIdempotencyKey() => List<int>.generate(
    16,
    (_) => _random.nextInt(256),
  ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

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

  Future<BusinessProfile> businessMe() async {
    final data = await authed(
      (token) =>
          _send('GET', '/me', baseUrl: _businessBaseUrl, accessToken: token),
    );
    return BusinessProfile.fromJson(data!);
  }

  Future<StoreProfile> saveStoreProfile({
    required String ownerName,
    required String phone,
    required String storeName,
    required String address,
    int? version,
  }) async {
    final data = await authed(
      (token) => _send(
        'PUT',
        '/stores/me',
        baseUrl: _businessBaseUrl,
        accessToken: token,
        body: {
          'nama_pemilik': ownerName,
          'no_hp': phone,
          'nama_toko': storeName,
          'alamat': address,
          if (version != null) 'version': version,
        },
        idempotencyKey: _newIdempotencyKey(),
      ),
    );
    return StoreProfile.fromJson(data!);
  }

  Future<void> logout(String refreshToken) async {
    await _send('POST', '/auth/logout', body: {'refresh_token': refreshToken});
  }

  Future<Map<String, dynamic>> getDashboard() async => (await authed(
    (token) => _send(
      'GET',
      '/dashboard',
      baseUrl: _businessBaseUrl,
      accessToken: token,
    ),
  ))!;

  Future<List<Map<String, dynamic>>> getProducts() async {
    final data = await authed(
      (token) => _send(
        'GET',
        '/products?limit=100&page=1',
        baseUrl: _businessBaseUrl,
        accessToken: token,
        allowList: true,
      ),
    );
    return (data!['_items'] as List<dynamic>).cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> getStockMovements({
    String? productId,
    String? type,
    String? from,
    String? to,
    int page = 1,
    int limit = 100,
  }) async {
    final query = <String, String>{
      'page': '$page',
      'limit': '$limit',
      if (productId != null) 'product_id': productId,
      if (type != null) 'tipe': type,
      if (from != null) 'from': from,
      if (to != null) 'to': to,
    };
    final path = Uri(path: '/stock-movements', queryParameters: query);
    final data = await authed(
      (token) => _send(
        'GET',
        path.toString(),
        baseUrl: _businessBaseUrl,
        accessToken: token,
        allowList: true,
      ),
    );
    return (data!['_items'] as List<dynamic>).cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> getProductByBarcode(String code) async =>
      (await authed(
        (token) => _send(
          'GET',
          '/products/barcode/${Uri.encodeComponent(code)}',
          baseUrl: _businessBaseUrl,
          accessToken: token,
        ),
      ))!;

  Future<Map<String, dynamic>> getProduct(String id) async => (await authed(
    (token) => _send(
      'GET',
      '/products/${Uri.encodeComponent(id)}',
      baseUrl: _businessBaseUrl,
      accessToken: token,
    ),
  ))!;

  Future<Map<String, dynamic>> setProductActive({
    required String id,
    required int version,
    required bool active,
  }) async => (await authed(
    (token) => _send(
      'PATCH',
      '/products/${Uri.encodeComponent(id)}/status',
      baseUrl: _businessBaseUrl,
      accessToken: token,
      body: {'is_aktif': active, 'version': version},
    ),
  ))!;

  Future<Map<String, dynamic>> updateProduct({
    required String id,
    required int version,
    required String name,
    required int salePrice,
    required int costPrice,
    required String unit,
    required String kind,
    required double lowStockLimit,
    required String? barcode,
    required bool favorite,
  }) async => (await authed(
    (token) => _send(
      'PUT',
      '/products/${Uri.encodeComponent(id)}',
      baseUrl: _businessBaseUrl,
      accessToken: token,
      body: {
        'nama_produk': name,
        'jenis_barang': kind,
        'harga_jual': salePrice,
        'harga_modal': costPrice,
        'satuan': unit,
        'barcode': barcode,
        'batas_stok_menipis': lowStockLimit,
        'is_favorit': favorite,
        'version': version,
      },
    ),
  ))!;

  Future<Map<String, dynamic>> createProduct({
    required String name,
    required int salePrice,
    required int costPrice,
    required String unit,
    required String kind,
    required double initialStock,
    String? barcode,
    double lowStockLimit = defaultLowStockThreshold,
    bool favorite = false,
  }) async => (await authed(
    (token) => _send(
      'POST',
      '/products',
      baseUrl: _businessBaseUrl,
      accessToken: token,
      body: {
        'nama_produk': name,
        'jenis_barang': kind,
        'harga_jual': salePrice,
        'harga_modal': costPrice,
        'satuan': unit,
        'barcode': barcode,
        'batas_stok_menipis': lowStockLimit,
        'is_favorit': favorite,
        'stok_awal': initialStock,
      },
      idempotencyKey: _newIdempotencyKey(),
    ),
  ))!;

  Future<List<Map<String, dynamic>>> getDebts() async {
    final data = await authed(
      (token) => _send(
        'GET',
        '/debts?status=semua&limit=100&page=1',
        baseUrl: _businessBaseUrl,
        accessToken: token,
        allowList: true,
      ),
    );
    return (data!['_items'] as List<dynamic>).cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> getDebt(String id) async => (await authed(
    (token) => _send(
      'GET',
      '/debts/${Uri.encodeComponent(id)}',
      baseUrl: _businessBaseUrl,
      accessToken: token,
    ),
  ))!;

  Future<List<Map<String, dynamic>>> getDebtPayments({
    String? debtId,
    String? customerId,
    int page = 1,
    int limit = 100,
  }) async {
    final query = <String, String>{
      'page': '$page',
      'limit': '$limit',
      if (debtId != null) 'debt_id': debtId,
      if (customerId != null) 'customer_id': customerId,
    };
    final path = Uri(path: '/debt-payments', queryParameters: query);
    final data = await authed(
      (token) => _send(
        'GET',
        path.toString(),
        baseUrl: _businessBaseUrl,
        accessToken: token,
        allowList: true,
      ),
    );
    return (data!['_items'] as List<dynamic>).cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> getCustomers() async {
    final data = await authed(
      (token) => _send(
        'GET',
        '/customers?limit=100&page=1',
        baseUrl: _businessBaseUrl,
        accessToken: token,
        allowList: true,
      ),
    );
    return (data!['_items'] as List<dynamic>).cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> getCustomer(String id) async => (await authed(
    (token) => _send(
      'GET',
      '/customers/${Uri.encodeComponent(id)}',
      baseUrl: _businessBaseUrl,
      accessToken: token,
    ),
  ))!;

  Future<Map<String, dynamic>> updateCustomer({
    required String id,
    required int version,
    required String name,
    String? phone,
  }) async => (await authed(
    (token) => _send(
      'PUT',
      '/customers/${Uri.encodeComponent(id)}',
      baseUrl: _businessBaseUrl,
      accessToken: token,
      body: {'nama': name, 'no_hp': phone, 'version': version},
    ),
  ))!;

  Future<Map<String, dynamic>> createManualDebt({
    required String customerId,
    required int amount,
    required String dueDate,
  }) async => (await authed(
    (token) => _send(
      'POST',
      '/debts',
      baseUrl: _businessBaseUrl,
      accessToken: token,
      body: {
        'customer_id': customerId,
        'nominal': amount,
        'jatuh_tempo': dueDate,
      },
      idempotencyKey: _newIdempotencyKey(),
    ),
  ))!;

  Future<Map<String, dynamic>> recordDebtPayment({
    required String debtId,
    required int amount,
  }) async => (await authed(
    (token) => _send(
      'POST',
      '/debts/${Uri.encodeComponent(debtId)}/payments',
      baseUrl: _businessBaseUrl,
      accessToken: token,
      body: {'nominal': amount},
      idempotencyKey: _newIdempotencyKey(),
    ),
  ))!;

  Future<Map<String, dynamic>> getDailyReport({String? date}) async =>
      (await authed(
        (token) => _send(
          'GET',
          '/reports/daily${date == null ? '' : '?date=$date'}',
          baseUrl: _businessBaseUrl,
          accessToken: token,
        ),
      ))!;

  Future<Map<String, dynamic>> getMonthlyReport({String? month}) async =>
      (await authed(
        (token) => _send(
          'GET',
          '/reports/monthly${month == null ? '' : '?month=$month'}',
          baseUrl: _businessBaseUrl,
          accessToken: token,
        ),
      ))!;

  Future<Map<String, dynamic>> getSalesTrend({int days = 6}) async =>
      (await authed(
        (token) => _send(
          'GET',
          '/reports/sales-trend?days=$days',
          baseUrl: _businessBaseUrl,
          accessToken: token,
        ),
      ))!;

  Future<List<Map<String, dynamic>>> getNotifications({
    String status = 'semua',
    String? type,
    int page = 1,
    int limit = 100,
  }) async {
    final query = Uri(
      queryParameters: {
        'status': status,
        if (type != null) 'tipe': type,
        'page': '$page',
        'limit': '$limit',
      },
    ).query;
    final data = await authed(
      (token) => _send(
        'GET',
        '/notifications?$query',
        baseUrl: _businessBaseUrl,
        accessToken: token,
        allowList: true,
      ),
    );
    return (data!['_items'] as List<dynamic>).cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> getNotificationSettings() async =>
      (await authed(
        (token) => _send(
          'GET',
          '/notifications/settings',
          baseUrl: _businessBaseUrl,
          accessToken: token,
        ),
      ))!;

  Future<Map<String, dynamic>> updateNotificationSettings({
    required bool debtRemindersEnabled,
    required int daysBeforeDue,
  }) async => (await authed(
    (token) => _send(
      'PUT',
      '/notifications/settings',
      baseUrl: _businessBaseUrl,
      accessToken: token,
      body: {
        'hutang_aktif': debtRemindersEnabled,
        'hutang_hari_sebelum': daysBeforeDue,
      },
    ),
  ))!;

  Future<int> getUnreadNotificationCount() async {
    final data = await authed(
      (token) => _send(
        'GET',
        '/notifications/unread-count',
        baseUrl: _businessBaseUrl,
        accessToken: token,
      ),
    );
    return (data!['belum_dibaca'] as num).toInt();
  }

  Future<Map<String, dynamic>> getNotification(String id) async =>
      (await authed(
        (token) => _send(
          'GET',
          '/notifications/${Uri.encodeComponent(id)}',
          baseUrl: _businessBaseUrl,
          accessToken: token,
        ),
      ))!;

  Future<void> markNotificationRead(String id) async {
    await authed(
      (token) => _send(
        'POST',
        '/notifications/${Uri.encodeComponent(id)}/read',
        baseUrl: _businessBaseUrl,
        accessToken: token,
      ),
    );
  }

  Future<void> markAllNotificationsRead() async {
    await authed(
      (token) => _send(
        'POST',
        '/notifications/read-all',
        baseUrl: _businessBaseUrl,
        accessToken: token,
      ),
    );
  }

  Future<Map<String, dynamic>> createCustomer({
    required String name,
    String? phone,
  }) async => (await authed(
    (token) => _send(
      'POST',
      '/customers',
      baseUrl: _businessBaseUrl,
      accessToken: token,
      body: {'nama': name, 'no_hp': phone},
      idempotencyKey: _newIdempotencyKey(),
    ),
  ))!;

  Future<Map<String, dynamic>> createTransaction({
    required List<Map<String, dynamic>> items,
    required int amountReceived,
    required int expectedTotal,
    String method = 'tunai',
    String? customerId,
    String? dueDate,
  }) async => (await authed(
    (token) => _send(
      'POST',
      '/transactions',
      baseUrl: _businessBaseUrl,
      accessToken: token,
      body: {
        'metode_bayar': method,
        'uang_diterima': amountReceived,
        'expected_total': expectedTotal,
        if (customerId != null) 'customer_id': customerId,
        if (dueDate != null) 'jatuh_tempo': dueDate,
        'items': items,
      },
      idempotencyKey: _newIdempotencyKey(),
    ),
  ))!;

  Future<List<Map<String, dynamic>>> getTransactions({
    String? query,
    String? from,
    String? to,
    String method = 'semua',
    int page = 1,
    int limit = 100,
  }) async {
    final params = <String, String>{
      'metode': method,
      'page': '$page',
      'limit': '$limit',
      if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
      if (from != null) 'from': from,
      if (to != null) 'to': to,
    };
    final path = Uri(path: '/transactions', queryParameters: params);
    final data = await authed(
      (token) => _send(
        'GET',
        path.toString(),
        baseUrl: _businessBaseUrl,
        accessToken: token,
        allowList: true,
      ),
    );
    return (data!['_items'] as List<dynamic>).cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> getTransaction(String id) async => (await authed(
    (token) => _send(
      'GET',
      '/transactions/${Uri.encodeComponent(id)}',
      baseUrl: _businessBaseUrl,
      accessToken: token,
    ),
  ))!;

  Future<Map<String, dynamic>> getBackups({
    int page = 1,
    int limit = 20,
  }) async {
    final data = await authed(
      (token) => _send(
        'GET',
        '/backup?page=$page&limit=$limit',
        baseUrl: _businessBaseUrl,
        accessToken: token,
      ),
    );
    return data!;
  }

  Future<Uint8List> downloadBackup(String id) => _authedBytes(
    (token) => _sendBytes(
      'GET',
      '/backup/${Uri.encodeComponent(id)}/download',
      baseUrl: _businessBaseUrl,
      accessToken: token,
    ),
  );

  Future<Map<String, dynamic>> createBackup() async => (await authed(
    (token) => _send(
      'POST',
      '/backup',
      baseUrl: _businessBaseUrl,
      accessToken: token,
      idempotencyKey: _newIdempotencyKey(),
    ),
  ))!;

  Future<Map<String, dynamic>> previewRestore(String backupId) async =>
      (await authed(
        (token) => _send(
          'POST',
          '/restore',
          baseUrl: _businessBaseUrl,
          accessToken: token,
          body: {'backup_id': backupId, 'dry_run': true},
        ),
      ))!;

  Future<Map<String, dynamic>> commitRestore({
    required String backupId,
    required String restoreRequestId,
    required String confirmationToken,
    required int expectedRevision,
  }) async => (await authed(
    (token) => _send(
      'POST',
      '/restore',
      baseUrl: _businessBaseUrl,
      accessToken: token,
      body: {
        'backup_id': backupId,
        'dry_run': false,
        'restore_request_id': restoreRequestId,
        'confirmation_token': confirmationToken,
        'expected_revision': expectedRevision,
        'confirm': true,
      },
      idempotencyKey: _newIdempotencyKey(),
    ),
  ))!;

  Future<Map<String, dynamic>> createStockMovement({
    required String productId,
    required String type,
    required double quantity,
    required String reason,
  }) async => (await authed(
    (token) => _send(
      'POST',
      '/stock-movements',
      baseUrl: _businessBaseUrl,
      accessToken: token,
      body: {
        'product_id': productId,
        'tipe': type,
        'jumlah': quantity,
        'alasan_sumber': reason,
      },
      idempotencyKey: _newIdempotencyKey(),
    ),
  ))!;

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

  Future<Uint8List> _authedBytes(
    Future<Uint8List> Function(String? token) send,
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
    String? baseUrl,
    bool allowList = false,
    String? idempotencyKey,
  }) async {
    final response = await _sendRequest(
      method,
      path,
      body: body,
      accessToken: accessToken,
      baseUrl: baseUrl,
      idempotencyKey: idempotencyKey,
    );
    if (response.statusCode == 204) return null;

    final json = _decodeJson(response);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = json?['data'];
      if (data is Map<String, dynamic>) return data;
      if (allowList && data is List<dynamic>) return {'_items': data};
      throw ApiException(
        code: 'BAD_RESPONSE',
        message: 'Respons server tidak dikenali.',
        status: response.statusCode,
      );
    }
    throw _responseException(response, json);
  }

  Future<Uint8List> _sendBytes(
    String method,
    String path, {
    String? accessToken,
    String? baseUrl,
  }) async {
    final response = await _sendRequest(
      method,
      path,
      accessToken: accessToken,
      baseUrl: baseUrl,
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response.bodyBytes;
    }
    throw _responseException(response, _decodeJson(response));
  }

  Future<http.Response> _sendRequest(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? accessToken,
    String? baseUrl,
    String? idempotencyKey,
  }) async {
    final request = http.Request(
      method,
      Uri.parse('${baseUrl ?? _baseUrl}$path'),
    )..headers['Accept'] = 'application/json';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    if (idempotencyKey != null) {
      request.headers['Idempotency-Key'] = idempotencyKey;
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
    return response;
  }

  Map<String, dynamic>? _decodeJson(http.Response response) {
    try {
      return jsonDecode(utf8.decode(response.bodyBytes))
          as Map<String, dynamic>;
    } on Object {
      return null;
    }
  }

  ApiException _responseException(
    http.Response response,
    Map<String, dynamic>? json,
  ) {
    final error = json?['error'];
    return ApiException(
      code: error is Map ? (error['code'] as String? ?? 'UNKNOWN') : 'UNKNOWN',
      message: error is Map
          ? (error['message'] as String? ?? 'Terjadi kesalahan.')
          : 'Terjadi kesalahan.',
      status: response.statusCode,
      requestId: json?['request_id'] as String?,
    );
  }
}
