import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pemrograman_web/auth/api_client.dart';
import 'package:pemrograman_web/auth/token_store.dart';
import 'package:pemrograman_web/main.dart' as app;

class _TokenStore extends TokenStore {
  @override
  String? get accessToken => 'test-access-token';
}

void main() {
  test(
    'live alerts only fill low-stock notifications missing from the API',
    () {
      final alerts = app.buildLiveAlerts(
        products: [
          {
            'id': 'product-low',
            'nama_produk': 'Minyak',
            'stok': 1,
            'batas_stok_menipis': 0,
            'satuan': 'botol',
            'is_aktif': true,
          },
          {
            'id': 'product-covered',
            'nama_produk': 'Beras',
            'stok': 2,
            'batas_stok_menipis': 5,
            'satuan': 'kg',
            'is_aktif': true,
          },
        ],
        serverNotifications: [
          {'product_id': 'product-covered', 'sudah_teratasi': false},
        ],
      );

      expect(alerts, hasLength(1));
      expect(alerts.single['id'], 'live-stock-product-low');
    },
  );

  test('new products receive a server-side low-stock threshold', () async {
    http.Request? sentRequest;
    final client = ApiClient(
      tokenStore: _TokenStore(),
      businessBaseUrl: 'https://kulakan.example/api/v1',
      client: MockClient((request) async {
        sentRequest = request;
        return http.Response(
          jsonEncode({
            'data': {'id': 'product-1'},
          }),
          201,
        );
      }),
    );

    await client.createProduct(
      name: 'Minyak',
      salePrice: 10000,
      costPrice: 8000,
      unit: 'botol',
      kind: 'kemasan',
      initialStock: 1,
    );

    expect(
      jsonDecode(sentRequest!.body)['batas_stok_menipis'],
      defaultLowStockThreshold,
    );
  });

  test('product creation sends the chosen threshold and favorite setting', () async {
    http.Request? sentRequest;
    final client = ApiClient(
      tokenStore: _TokenStore(),
      businessBaseUrl: 'https://kulakan.example/api/v1',
      client: MockClient((request) async {
        sentRequest = request;
        return http.Response(
          jsonEncode({
            'data': {'id': 'product-1'},
          }),
          201,
        );
      }),
    );

    await client.createProduct(
      name: 'Beras',
      salePrice: 15000,
      costPrice: 12000,
      unit: 'kg',
      kind: 'curah',
      initialStock: 2.5,
      lowStockLimit: 1.5,
      favorite: true,
    );

    final body = jsonDecode(sentRequest!.body) as Map<String, dynamic>;
    expect(body['batas_stok_menipis'], 1.5);
    expect(body['is_favorit'], isTrue);
  });

  test('notification API requests use auth and the business service', () async {
    final requests = <http.BaseRequest>[];
    final client = ApiClient(
      tokenStore: _TokenStore(),
      businessBaseUrl: 'https://kulakan.example/api/v1',
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/api/v1/notifications') {
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 'notification-1', 'is_read': false},
              ],
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/notifications/unread-count') {
          return http.Response(
            jsonEncode({
              'data': {'belum_dibaca': 1},
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'data': {}}), 200);
      }),
    );

    final items = await client.getNotifications();
    final unreadCount = await client.getUnreadNotificationCount();
    await client.markNotificationRead('notification-1');
    await client.markAllNotificationsRead();

    expect(items.single['id'], 'notification-1');
    expect(unreadCount, 1);
    expect(requests.map((request) => request.url.path), [
      '/api/v1/notifications',
      '/api/v1/notifications/unread-count',
      '/api/v1/notifications/notification-1/read',
      '/api/v1/notifications/read-all',
    ]);
    expect(
      requests.every(
        (request) =>
            request.url.host == 'kulakan.example' &&
            request.headers['Authorization'] == 'Bearer test-access-token',
      ),
      isTrue,
    );
  });

  test(
    'due-debt notifications and settings use documented API routes',
    () async {
      final requests = <http.Request>[];
      final client = ApiClient(
        tokenStore: _TokenStore(),
        businessBaseUrl: 'https://kulakan.example/api/v1',
        client: MockClient((request) async {
          requests.add(request);
          if (request.url.path == '/api/v1/notifications') {
            return http.Response(
              jsonEncode({
                'data': [
                  {
                    'id': 'debt-notification-1',
                    'tipe': 'hutang_jatuh_tempo',
                    'level': 'akan_jatuh_tempo',
                  },
                ],
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'data': {
                'hutang_aktif': request.method == 'PUT' ? false : true,
                'hutang_hari_sebelum': request.method == 'PUT' ? 7 : 3,
              },
            }),
            200,
          );
        }),
      );

      final notifications = await client.getNotifications(
        type: 'hutang_jatuh_tempo',
      );
      final settings = await client.getNotificationSettings();
      final updatedSettings = await client.updateNotificationSettings(
        debtRemindersEnabled: false,
        daysBeforeDue: 7,
      );

      expect(notifications.single['tipe'], 'hutang_jatuh_tempo');
      expect(settings, {'hutang_aktif': true, 'hutang_hari_sebelum': 3});
      expect(updatedSettings, {
        'hutang_aktif': false,
        'hutang_hari_sebelum': 7,
      });
      expect(requests[0].url.queryParameters, {
        'status': 'semua',
        'tipe': 'hutang_jatuh_tempo',
        'page': '1',
        'limit': '100',
      });
      expect(
        requests.map((request) => '${request.method} ${request.url.path}'),
        [
          'GET /api/v1/notifications',
          'GET /api/v1/notifications/settings',
          'PUT /api/v1/notifications/settings',
        ],
      );
      expect(jsonDecode(requests.last.body), {
        'hutang_aktif': false,
        'hutang_hari_sebelum': 7,
      });
      expect(
        requests.every(
          (request) =>
              request.url.host == 'kulakan.example' &&
              request.headers['Authorization'] == 'Bearer test-access-token',
        ),
        isTrue,
      );
    },
  );

  test('transaction history and remote backup use documented routes', () async {
    final requests = <http.BaseRequest>[];
    final requestBodies = <Map<String, dynamic>>[];
    final backupFile = jsonEncode({
      'manifest': {'signature': 'signed-backup'},
    });
    final client = ApiClient(
      tokenStore: _TokenStore(),
      businessBaseUrl: 'https://kulakan.example/api/v1',
      client: MockClient((request) async {
        requests.add(request);
        if (request.body.isNotEmpty) {
          requestBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        }
        if (request.url.path == '/api/v1/backup/backup-1/download') {
          return http.Response.bytes(
            utf8.encode(backupFile),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path == '/api/v1/transactions') {
          return http.Response(jsonEncode({'data': []}), 200);
        }
        if (request.url.path == '/api/v1/backup' && request.method == 'GET') {
          return http.Response(
            jsonEncode({
              'data': {'latest': null, 'backups': []},
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/backup') {
          return http.Response(
            jsonEncode({
              'data': {'id': 'backup-1'},
            }),
            201,
          );
        }
        return http.Response(
          jsonEncode({
            'data': {
              'restore_request_id': 'restore-request-1',
              'confirmation_token': 'confirm-token',
              'expected_revision': 4,
            },
          }),
          200,
        );
      }),
    );

    await client.getTransactions(
      query: 'Bu Siti',
      method: 'utang',
      page: 2,
      limit: 10,
    );
    final downloadedBackup = await client.downloadBackup('backup-1');
    await client.getBackups();
    await client.createBackup();
    final preview = await client.previewRestore('backup-1');
    await client.commitRestore(
      backupId: 'backup-1',
      restoreRequestId: preview['restore_request_id'] as String,
      confirmationToken: preview['confirmation_token'] as String,
      expectedRevision: preview['expected_revision'] as int,
    );

    expect(requests[0].url.queryParameters, {
      'metode': 'utang',
      'page': '2',
      'limit': '10',
      'q': 'Bu Siti',
    });
    expect(requests.map((request) => '${request.method} ${request.url.path}'), [
      'GET /api/v1/transactions',
      'GET /api/v1/backup/backup-1/download',
      'GET /api/v1/backup',
      'POST /api/v1/backup',
      'POST /api/v1/restore',
      'POST /api/v1/restore',
    ]);
    expect(utf8.decode(downloadedBackup), backupFile);
    expect(
      requests
          .where((request) => request.url.path.endsWith('/download'))
          .single
          .headers['Authorization'],
      'Bearer test-access-token',
    );
    expect(requestBodies[0], {'backup_id': 'backup-1', 'dry_run': true});
    expect(requestBodies[1], {
      'backup_id': 'backup-1',
      'dry_run': false,
      'restore_request_id': 'restore-request-1',
      'confirmation_token': 'confirm-token',
      'expected_revision': 4,
      'confirm': true,
    });
  });

  test(
    'stock, debt, and customer detail requests use documented routes',
    () async {
      final requests = <http.Request>[];
      final client = ApiClient(
        tokenStore: _TokenStore(),
        businessBaseUrl: 'https://kulakan.example/api/v1',
        client: MockClient((request) async {
          requests.add(request);
          if (request.url.path == '/api/v1/debts/debt-1' ||
              request.url.path == '/api/v1/customers/customer-1') {
            return http.Response(
              jsonEncode({
                'data': {'id': request.url.path.split('/').last},
              }),
              200,
            );
          }
          if (request.method == 'PUT') {
            return http.Response(
              jsonEncode({
                'data': {'id': 'customer-1'},
              }),
              200,
            );
          }
          return http.Response(jsonEncode({'data': []}), 200);
        }),
      );

      await client.getStockMovements(productId: 'product-1', limit: 10);
      await client.getDebt('debt-1');
      await client.getDebtPayments(customerId: 'customer-1', limit: 10);
      await client.getCustomer('customer-1');
      await client.updateCustomer(
        id: 'customer-1',
        version: 3,
        name: 'Bu Siti',
        phone: '08123456789',
      );

      expect(
        requests.map((request) => '${request.method} ${request.url.path}'),
        [
          'GET /api/v1/stock-movements',
          'GET /api/v1/debts/debt-1',
          'GET /api/v1/debt-payments',
          'GET /api/v1/customers/customer-1',
          'PUT /api/v1/customers/customer-1',
        ],
      );
      expect(requests[0].url.queryParameters, {
        'product_id': 'product-1',
        'page': '1',
        'limit': '10',
      });
      expect(requests[2].url.queryParameters, {
        'customer_id': 'customer-1',
        'page': '1',
        'limit': '10',
      });
      expect(jsonDecode(requests[4].body), {
        'nama': 'Bu Siti',
        'no_hp': '08123456789',
        'version': 3,
      });
    },
  );
}
