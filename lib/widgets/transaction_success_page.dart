import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

const _receiptInk = Color(0xFF252525);
const _receiptMuted = Color(0xFF686868);
const _receiptLine = Color(0xFFE2E2E2);

class TransactionStockChange {
  const TransactionStockChange({
    required this.productName,
    required this.before,
    required this.after,
    required this.unit,
  });

  final String productName;
  final double before;
  final double after;
  final String unit;
}

class TransactionSuccessPage extends StatefulWidget {
  const TransactionSuccessPage({
    super.key,
    required this.receipt,
    required this.stockChanges,
    required this.formatMoney,
  });

  final Map<String, dynamic> receipt;
  final List<TransactionStockChange> stockChanges;
  final String Function(num) formatMoney;

  @override
  State<TransactionSuccessPage> createState() => _TransactionSuccessPageState();
}

class _TransactionSuccessPageState extends State<TransactionSuccessPage> {
  bool _sharing = false;
  bool _printing = false;

  String get _transactionNumber =>
      widget.receipt['no_transaksi'] as String? ?? 'Transaksi';

  String _receiptText() {
    final receipt = widget.receipt;
    final store = receipt['toko'] as Map<String, dynamic>?;
    final customer = receipt['pelanggan'] as Map<String, dynamic>?;
    final items = receipt['items'] as List<dynamic>? ?? const [];
    final lines = <String>[
      store?['nama_toko'] as String? ?? 'Kulakan',
      if ((store?['alamat'] as String? ?? '').isNotEmpty)
        store!['alamat'] as String,
      'No. $_transactionNumber',
      'Waktu: ${_receiptDate(receipt['created_at'] as String?)}',
      'Pelanggan: ${customer?['nama'] as String? ?? 'Pelanggan umum'}',
      'Pembayaran: ${receipt['metode_bayar'] == 'utang' ? 'Utang' : 'Tunai'}',
      '',
    ];
    for (final item in items) {
      final quantity = item['jumlah'] as num? ?? 0;
      final unit = item['satuan'] as String? ?? '';
      final price = item['harga_satuan'] as num? ?? 0;
      final subtotal = item['subtotal'] as num? ?? 0;
      lines.add(
        '${item['nama_produk'] as String? ?? 'Produk'}'
        ' — ${_quantity(quantity)} $unit × ${widget.formatMoney(price)}'
        ' = ${widget.formatMoney(subtotal)}',
      );
    }
    lines
      ..add('')
      ..add('Total: ${widget.formatMoney(receipt['total'] as num? ?? 0)}')
      ..add(
        'Uang diterima: ${widget.formatMoney(receipt['uang_diterima'] as num? ?? 0)}',
      )
      ..add(
        'Kembalian: ${widget.formatMoney(receipt['kembalian'] as num? ?? 0)}',
      );
    final debt = receipt['utang_awal'] as num? ?? 0;
    if (debt > 0) lines.add('Utang: ${widget.formatMoney(debt)}');
    return lines.join('\n');
  }

  Future<void> _shareReceipt() async {
    setState(() => _sharing = true);
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: _receiptText(),
          subject: 'Struk transaksi $_transactionNumber',
        ),
      );
    } catch (error) {
      if (mounted) _showMessage('Gagal membagikan struk: $error');
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Future<void> _printReceipt() async {
    setState(() => _printing = true);
    try {
      final document = _createPdf();
      final printed = await Printing.layoutPdf(
        name: 'struk-${_safeFileName(_transactionNumber)}.pdf',
        format: PdfPageFormat(
          80 * PdfPageFormat.mm,
          297 * PdfPageFormat.mm,
          marginAll: 5 * PdfPageFormat.mm,
        ),
        onLayout: (_) => document.save(),
      );
      if (mounted && printed) _showMessage('Struk siap dicetak.');
    } catch (error) {
      if (mounted) _showMessage('Gagal mencetak struk: $error');
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  pw.Document _createPdf() {
    final receipt = widget.receipt;
    final store = receipt['toko'] as Map<String, dynamic>?;
    final customer = receipt['pelanggan'] as Map<String, dynamic>?;
    final items = receipt['items'] as List<dynamic>? ?? const [];
    final document = pw.Document();
    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat(
          80 * PdfPageFormat.mm,
          297 * PdfPageFormat.mm,
          marginAll: 5 * PdfPageFormat.mm,
        ),
        build: (_) => [
          pw.Center(
            child: pw.Text(
              store?['nama_toko'] as String? ?? 'Kulakan',
              style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
              textAlign: pw.TextAlign.center,
            ),
          ),
          if ((store?['alamat'] as String? ?? '').isNotEmpty)
            pw.Center(
              child: pw.Text(
                store!['alamat'] as String,
                textAlign: pw.TextAlign.center,
              ),
            ),
          pw.SizedBox(height: 8),
          pw.Text('No. $_transactionNumber'),
          pw.Text('Waktu: ${_receiptDate(receipt['created_at'] as String?)}'),
          pw.Text(
            'Pelanggan: ${customer?['nama'] as String? ?? 'Pelanggan umum'}',
          ),
          pw.Text(
            'Pembayaran: ${receipt['metode_bayar'] == 'utang' ? 'Utang' : 'Tunai'}',
          ),
          pw.Divider(),
          for (final item in items) ...[
            pw.Text(item['nama_produk'] as String? ?? 'Produk'),
            pw.Row(
              children: [
                pw.Expanded(
                  child: pw.Text(
                    '${_quantity(item['jumlah'] as num? ?? 0)} '
                    '${item['satuan'] as String? ?? ''} × '
                    '${widget.formatMoney(item['harga_satuan'] as num? ?? 0)}',
                    style: const pw.TextStyle(fontSize: 8),
                  ),
                ),
                pw.Text(
                  widget.formatMoney(item['subtotal'] as num? ?? 0),
                  style: const pw.TextStyle(fontSize: 8),
                ),
              ],
            ),
            pw.SizedBox(height: 5),
          ],
          pw.Divider(),
          _pdfRow(
            'Total',
            widget.formatMoney(receipt['total'] as num? ?? 0),
            bold: true,
          ),
          _pdfRow(
            'Uang diterima',
            widget.formatMoney(receipt['uang_diterima'] as num? ?? 0),
          ),
          _pdfRow(
            'Kembalian',
            widget.formatMoney(receipt['kembalian'] as num? ?? 0),
          ),
          if ((receipt['utang_awal'] as num? ?? 0) > 0)
            _pdfRow(
              'Utang',
              widget.formatMoney(receipt['utang_awal'] as num),
            ),
          pw.SizedBox(height: 12),
          pw.Center(child: pw.Text('Terima kasih sudah berbelanja')),
        ],
      ),
    );
    return document;
  }

  static pw.Widget _pdfRow(String label, String value, {bool bold = false}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              label,
              style: pw.TextStyle(
                fontSize: 9,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
              ),
            ),
            pw.Text(
              value,
              style: pw.TextStyle(
                fontSize: 9,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
              ),
            ),
          ],
        ),
      );

  static String _safeFileName(String value) =>
      value.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF8F8F6),
    appBar: AppBar(
      backgroundColor: const Color(0xFFF8F8F6),
      surfaceTintColor: Colors.transparent,
      leading: IconButton(
        tooltip: 'Kembali',
        onPressed: () => Navigator.pop(context),
        icon: const Icon(Icons.arrow_back),
      ),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Transaksi berhasil',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          Text(
            widget.receipt['metode_bayar'] == 'utang'
                ? 'Transaksi utang berhasil dicatat'
                : 'Pembayaran tunai telah disimpan',
            style: const TextStyle(fontSize: 12, color: _receiptMuted),
          ),
        ],
      ),
    ),
    body: SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            children: [
              _ReceiptCard(
                receipt: widget.receipt,
                formatMoney: widget.formatMoney,
              ),
              const SizedBox(height: 14),
              _StockUpdatedBanner(changes: widget.stockChanges),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _sharing ? null : _shareReceipt,
                      icon: _sharing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.share_outlined),
                      label: const Text('Bagikan struk'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        foregroundColor: _receiptInk,
                        side: const BorderSide(color: _receiptLine),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _printing ? null : _printReceipt,
                      icon: _printing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.print_outlined),
                      label: const Text('Cetak struk'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        foregroundColor: _receiptInk,
                        side: const BorderSide(color: _receiptLine),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => Navigator.pop(context, 'new'),
                icon: const Icon(Icons.add),
                label: const Text('Transaksi baru'),
                style: FilledButton.styleFrom(
                  backgroundColor: _receiptInk,
                  minimumSize: const Size.fromHeight(50),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => Navigator.pop(context, 'history'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  foregroundColor: _receiptInk,
                  side: const BorderSide(color: _receiptLine),
                ),
                child: const Text('Lihat riwayat transaksi'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ReceiptCard extends StatelessWidget {
  const _ReceiptCard({required this.receipt, required this.formatMoney});

  final Map<String, dynamic> receipt;
  final String Function(num) formatMoney;

  @override
  Widget build(BuildContext context) {
    final items = receipt['items'] as List<dynamic>? ?? const [];
    final store = receipt['toko'] as Map<String, dynamic>?;
    final customer = receipt['pelanggan'] as Map<String, dynamic>?;
    final isDebt = receipt['metode_bayar'] == 'utang';
    final storeDetails = [
      store?['alamat'] as String?,
      store?['no_hp'] as String?,
    ].where((value) => value != null && value.isNotEmpty).join(' · ');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _receiptLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            store?['nama_toko'] as String? ?? 'Kulakan',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _receiptInk,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (storeDetails.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              storeDetails,
              textAlign: TextAlign.center,
              style: const TextStyle(color: _receiptMuted, fontSize: 12),
            ),
          ],
          const SizedBox(height: 14),
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFF0F0F0),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                '${isDebt ? 'BELUM LUNAS' : 'LUNAS'} · '
                '${isDebt ? 'UTANG' : 'TUNAI'}',
                style: const TextStyle(
                  color: _receiptInk,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Divider(height: 1, color: _receiptLine),
          const SizedBox(height: 14),
          _ReceiptInfoRow(
            label: 'No. transaksi',
            value: '#${receipt['no_transaksi'] as String? ?? '-'}',
          ),
          const SizedBox(height: 7),
          _ReceiptInfoRow(
            label: 'Waktu',
            value: _receiptDate(receipt['created_at'] as String?),
          ),
          const SizedBox(height: 7),
          _ReceiptInfoRow(
            label: 'Pelanggan',
            value: customer?['nama'] as String? ?? 'Umum',
          ),
          const SizedBox(height: 14),
          const Divider(height: 1, color: _receiptLine),
          const SizedBox(height: 12),
          for (final item in items) ...[
            _ReceiptItem(item: item, formatMoney: formatMoney),
            const SizedBox(height: 12),
          ],
          const Divider(height: 1, color: _receiptLine),
          const SizedBox(height: 12),
          _ReceiptAmountRow(
            label: 'Total',
            value: formatMoney(receipt['total'] as num? ?? 0),
            bold: true,
          ),
          const SizedBox(height: 7),
          _ReceiptAmountRow(
            label: 'Uang diterima',
            value: formatMoney(receipt['uang_diterima'] as num? ?? 0),
          ),
          const SizedBox(height: 7),
          _ReceiptAmountRow(
            label: 'Kembalian',
            value: formatMoney(receipt['kembalian'] as num? ?? 0),
          ),
          if ((receipt['utang_awal'] as num? ?? 0) > 0) ...[
            const SizedBox(height: 7),
            _ReceiptAmountRow(
              label: 'Utang',
              value: formatMoney(receipt['utang_awal'] as num),
            ),
          ],
          const SizedBox(height: 16),
          const Divider(height: 1, color: _receiptLine),
          const SizedBox(height: 12),
          const Text(
            'Terima kasih sudah berbelanja!',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _receiptMuted,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _ReceiptInfoRow extends StatelessWidget {
  const _ReceiptInfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(label, style: const TextStyle(color: _receiptMuted, fontSize: 12)),
      const SizedBox(width: 12),
      Flexible(
        child: Text(
          value,
          textAlign: TextAlign.right,
          style: const TextStyle(
            color: _receiptInk,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  );
}

class _ReceiptItem extends StatelessWidget {
  const _ReceiptItem({required this.item, required this.formatMoney});

  final dynamic item;
  final String Function(num) formatMoney;

  @override
  Widget build(BuildContext context) {
    final quantity = item['jumlah'] as num? ?? 0;
    final unit = item['satuan'] as String? ?? '';
    final price = item['harga_satuan'] as num? ?? 0;
    final subtotal = item['subtotal'] as num? ?? 0;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item['nama_produk'] as String? ?? 'Produk',
                style: const TextStyle(
                  color: _receiptInk,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '${_quantity(quantity)} $unit × ${formatMoney(price)}',
                style: const TextStyle(color: _receiptMuted, fontSize: 11),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Text(
          formatMoney(subtotal),
          style: const TextStyle(
            color: _receiptInk,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _ReceiptAmountRow extends StatelessWidget {
  const _ReceiptAmountRow({
    required this.label,
    required this.value,
    this.bold = false,
  });

  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(
        label,
        style: TextStyle(
          color: bold ? _receiptInk : _receiptMuted,
          fontSize: bold ? 14 : 12,
          fontWeight: bold ? FontWeight.w700 : FontWeight.normal,
        ),
      ),
      Text(
        value,
        style: TextStyle(
          color: _receiptInk,
          fontSize: bold ? 15 : 12,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    ],
  );
}

class _StockUpdatedBanner extends StatelessWidget {
  const _StockUpdatedBanner({required this.changes});

  final List<TransactionStockChange> changes;

  @override
  Widget build(BuildContext context) {
    final details = changes.isEmpty
        ? 'Stok barang telah diperbarui otomatis.'
        : 'Stok otomatis diperbarui: ${changes.map((change) => '${change.productName} ${_quantity(change.before)} → ${_quantity(change.after)} ${change.unit}').join(', ')}. Tidak perlu mencatat stok keluar lagi.';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F1F1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.inventory_2_outlined,
            color: _receiptInk,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              details,
              style: const TextStyle(
                color: _receiptInk,
                fontSize: 12,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _quantity(num value) =>
    value % 1 == 0 ? value.toInt().toString() : value.toString();

String _receiptDate(String? value) {
  final date = DateTime.tryParse(value ?? '');
  if (date == null) return value ?? '-';
  final local = date.toLocal();
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];
  return '${local.day.toString().padLeft(2, '0')} '
      '${months[local.month - 1]} ${local.year} · '
      '${local.hour.toString().padLeft(2, '0')}.'
      '${local.minute.toString().padLeft(2, '0')}';
}
