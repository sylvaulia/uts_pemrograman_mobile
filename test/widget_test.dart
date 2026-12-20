import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:pemrograman_web/auth/api_client.dart';
import 'package:pemrograman_web/auth/token_store.dart';
import 'package:pemrograman_web/main.dart';
import 'package:pemrograman_web/widgets/transaction_success_page.dart';

void main() {
  testWidgets('Kulakan app builds', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(MaterialApp), findsOneWidget);
  });

  testWidgets('product creation opens a full form instead of a dialog', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(420, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: ProductCreatePage(
          api: ApiClient(tokenStore: TokenStore()),
          formatMoney: (value) => 'Rp${value.toInt()}',
          scanBarcode: () async => null,
        ),
      ),
    );

    expect(find.text('Tambah produk'), findsOneWidget);
    expect(find.text('Harga jual / pcs'), findsOneWidget);
    expect(find.text('Harga modal / pcs'), findsOneWidget);
    expect(find.text('Batas stok menipis'), findsOneWidget);
    expect(find.text('Barcode (opsional)'), findsOneWidget);
    expect(find.text('Jadikan favorit kasir'), findsOneWidget);
    expect(find.text('Simpan produk'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('transaction success page shows the API receipt and actions', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: TransactionSuccessPage(
          receipt: {
            'no_transaksi': 'TRX-2026-001',
            'created_at': '2026-12-20T09:00:00Z',
            'metode_bayar': 'tunai',
            'total': 12000,
            'uang_diterima': 15000,
            'kembalian': 3000,
            'toko': {'nama_toko': 'Toko Berkah', 'alamat': 'Jalan Merdeka'},
            'pelanggan': {'nama': 'Pelanggan umum'},
            'items': [
              {
                'nama_produk': 'Beras',
                'jumlah': 2,
                'satuan': 'kg',
                'harga_satuan': 6000,
                'subtotal': 12000,
              },
            ],
          },
          stockChanges: const [
            TransactionStockChange(
              productName: 'Beras',
              before: 20,
              after: 18,
              unit: 'kg',
            ),
          ],
          formatMoney: (value) => 'Rp${value.toInt()}',
        ),
      ),
    );

    expect(find.text('Transaksi berhasil'), findsOneWidget);
    expect(find.text('#TRX-2026-001'), findsOneWidget);
    expect(find.text('Toko Berkah'), findsOneWidget);
    expect(find.text('Beras'), findsOneWidget);
    expect(find.text('Bagikan struk'), findsOneWidget);
    expect(find.text('Cetak struk'), findsOneWidget);
    expect(find.text('Transaksi baru'), findsOneWidget);
    expect(find.text('Lihat riwayat transaksi'), findsOneWidget);
    expect(find.textContaining('Beras 20 → 18 kg'), findsOneWidget);
  });
}
