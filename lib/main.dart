import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show FilteringTextInputFormatter, TextInputFormatter;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:file_saver/file_saver.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'auth/api_client.dart';
import 'auth/auth_controller.dart';
import 'auth/models.dart';
import 'widgets/google_button.dart';
import 'widgets/transaction_success_page.dart';

void main() => runApp(const KulakanApp());

const ink = Color(0xFF252525);
const muted = Color(0xFF686868);
const line = Color(0xFFD8D8D8);
const soft = Color(0xFFF2F2F2);

String _groupDigits(String value) {
  final digits = value.replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return '';
  final output = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    output.write(digits[i]);
    final remaining = digits.length - i - 1;
    if (remaining > 0 && remaining % 3 == 0) output.write('.');
  }
  return output.toString();
}

class _RupiahInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final cursor = newValue.selection.baseOffset
        .clamp(0, newValue.text.length)
        .toInt();
    final digitsBeforeCursor = newValue.text
        .substring(0, cursor)
        .replaceAll(RegExp(r'\D'), '')
        .length;
    final formatted = _groupDigits(newValue.text);
    if (digitsBeforeCursor == 0) {
      return newValue.copyWith(
        text: formatted,
        selection: const TextSelection.collapsed(offset: 0),
        composing: TextRange.empty,
      );
    }
    var digitCount = 0;
    var caret = formatted.length;
    for (var i = 0; i < formatted.length; i++) {
      if (RegExp(r'\d').hasMatch(formatted[i])) digitCount++;
      if (digitCount == digitsBeforeCursor) {
        caret = i + 1;
        break;
      }
    }
    return newValue.copyWith(
      text: formatted,
      selection: TextSelection.collapsed(offset: caret),
      composing: TextRange.empty,
    );
  }
}

class KulakanApp extends StatefulWidget {
  const KulakanApp({super.key});

  @override
  State<KulakanApp> createState() => _KulakanAppState();
}

class _KulakanAppState extends State<KulakanApp> {
  late final AuthController auth;

  @override
  void initState() {
    super.initState();
    auth = AuthController();
  }

  @override
  void dispose() {
    auth.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'KULAKAN',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: Colors.white,
      colorScheme: ColorScheme.fromSeed(
        seedColor: ink,
        brightness: Brightness.light,
      ),
      fontFamily: 'Roboto',
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: ink,
        elevation: 0,
      ),
    ),
    home: KulakanShell(auth: auth),
  );
}

typedef MyApp = KulakanApp;

class Product {
  Product(
    this.name,
    this.price,
    this.unit,
    this.stock, {
    this.id,
    this.barcode,
    this.costPrice = 0,
    this.favorite = false,
    this.bulk = false,
    this.min = defaultLowStockThreshold,
  });
  final String? id;
  String? barcode;
  final String name;
  final int price;
  final int costPrice;
  final String unit;
  double stock;
  bool favorite;
  final bool bulk;
  final double min;
}

class Debt {
  Debt(
    this.name,
    this.phone,
    this.balance,
    this.due, {
    this.id,
    this.customerId,
  });
  final String? id;
  final String? customerId;
  final String name;
  final String phone;
  int balance;
  final String due;
}

class Customer {
  const Customer(this.id, this.name, this.phone);
  final String id;
  final String name;
  final String phone;
}

List<Map<String, dynamic>> buildLiveAlerts({
  required List<Map<String, dynamic>> products,
  required List<Map<String, dynamic>> serverNotifications,
}) {
  final alerts = <Map<String, dynamic>>[];
  final activeServerProductIds = serverNotifications
      .where((item) => item['sudah_teratasi'] != true)
      .map((item) => item['product_id'])
      .whereType<String>()
      .toSet();

  for (final product in products) {
    final id = product['id'] as String?;
    final stock = product['stok'] as num?;
    if (id == null || stock == null || product['is_aktif'] == false) continue;
    final configuredLimit =
        (product['batas_stok_menipis'] as num?)?.toDouble() ?? 0;
    final limit = configuredLimit > 0
        ? configuredLimit
        : defaultLowStockThreshold;
    if (stock > limit || activeServerProductIds.contains(id)) continue;
    final name = product['nama_produk'] as String? ?? 'Produk';
    final unit = product['satuan'] as String? ?? '';
    alerts.add({
      'id': 'live-stock-$id',
      '_live_alert': true,
      'alert_type': 'stock',
      'level': stock <= 0 ? 'habis' : 'menipis',
      'judul': stock <= 0 ? 'Stok habis' : 'Stok menipis',
      'pesan': '$name tersisa $stock $unit (batas minimum $limit $unit).',
      'product_id': id,
      'nama_produk': name,
      'stok': stock,
      'satuan': unit,
      'batas_stok_menipis': limit,
      'is_read': true,
      'sudah_teratasi': false,
    });
  }
  return alerts;
}

class KulakanShell extends StatefulWidget {
  const KulakanShell({super.key, required this.auth});
  final AuthController auth;
  @override
  State<KulakanShell> createState() => _KulakanShellState();
}

class _KulakanShellState extends State<KulakanShell> {
  int tab = 0;

  @override
  void initState() {
    super.initState();
    widget.auth.addListener(_authChanged);
    widget.auth.restore();
  }

  void _authChanged() {
    if (!mounted) return;
    final shouldLoadData =
        widget.auth.status == AuthStatus.signedIn &&
        !widget.auth.needsOnboarding &&
        !_operationalDataLoaded &&
        !_operationalDataLoading;
    if (widget.auth.status != AuthStatus.signedIn) {
      _operationalDataLoaded = false;
      _unreadNotificationCount = 0;
    }
    setState(() {
      if (widget.auth.status == AuthStatus.signedIn) {
        if (widget.auth.needsOnboarding) {
          splashPassed = true;
          registering = true;
        } else {
          registering = false;
        }
      }
    });
    if (shouldLoadData) {
      _loadOperationalData();
    }
  }

  bool _operationalDataLoaded = false;
  bool _operationalDataLoading = false;
  bool _notificationCountLoading = false;
  Map<String, dynamic> _dashboardData = {};
  Map<String, dynamic> _dailyReport = {};
  Map<String, dynamic> _monthlyReport = {};
  Map<String, dynamic> _salesTrend = {};
  int _unreadNotificationCount = 0;
  bool splashPassed = false;
  bool registering = false;
  bool monthly = false;
  String paymentMethod = 'Tunai';
  String productFilter = 'Semua';
  String stockFilter = 'Semua';
  String debtFilter = 'Belum lunas';
  final search = TextEditingController();
  final cash = TextEditingController();
  final ownerName = TextEditingController();
  final ownerPhone = TextEditingController();
  final shopName = TextEditingController();
  final shopAddress = TextEditingController();
  final products = <Product>[];
  final cart = <Product, double>{};
  final debts = <Debt>[];
  final customers = <Customer>[];
  String? checkoutCustomerId;
  DateTime checkoutDueDate = DateTime.now();
  int transactions = 0;
  int todaySales = 0;
  Map<String, dynamic>? _latestTransaction;

  Future<void> _loadOperationalData() async {
    if (_operationalDataLoading || widget.auth.status != AuthStatus.signedIn) {
      return;
    }
    _operationalDataLoading = true;
    try {
      final results = await Future.wait([
        widget.auth.api.getDashboard(),
        widget.auth.api.getProducts(),
        widget.auth.api.getDebts(),
        widget.auth.api.getCustomers(),
        widget.auth.api.getTransactions(limit: 1),
      ]);
      final dashboard = results[0] as Map<String, dynamic>;
      final productRows = results[1] as List<Map<String, dynamic>>;
      final debtRows = results[2] as List<Map<String, dynamic>>;
      final customerRows = results[3] as List<Map<String, dynamic>>;
      final recentTransactions = results[4] as List<Map<String, dynamic>>;
      if (!mounted) return;
      setState(() {
        _dashboardData = dashboard;
        _latestTransaction = recentTransactions.isEmpty
            ? null
            : recentTransactions.first;
        products
          ..clear()
          ..addAll(
            productRows.map(
              (row) => Product(
                row['nama_produk'] as String,
                (row['harga_jual'] as num).round(),
                row['satuan'] as String,
                (row['stok'] as num).toDouble(),
                id: row['id'] as String,
                barcode: row['barcode'] as String?,
                costPrice: (row['harga_modal'] as num).round(),
                favorite: row['is_favorit'] as bool? ?? false,
                bulk: row['jenis_barang'] == 'curah',
                min: (row['batas_stok_menipis'] as num).toDouble(),
              ),
            ),
          );
        debts
          ..clear()
          ..addAll(
            debtRows.map((row) {
              final customer = row['customer'] as Map<String, dynamic>;
              return Debt(
                customer['nama'] as String? ?? 'Pelanggan',
                customer['no_hp'] as String? ?? '-',
                (row['sisa'] as num).round(),
                row['due_today'] == true
                    ? 'Hari ini'
                    : row['jatuh_tempo'] as String,
                id: row['id'] as String,
                customerId: customer['id'] as String?,
              );
            }),
          );
        customers
          ..clear()
          ..addAll(
            customerRows.map(
              (row) => Customer(
                row['id'] as String,
                row['nama'] as String,
                row['no_hp'] as String? ?? '-',
              ),
            ),
          );
        if (checkoutCustomerId == null && customers.isNotEmpty) {
          checkoutCustomerId = customers.first.id;
        }
        final summary = dashboard['ringkasan'] as Map<String, dynamic>;
        todaySales = (summary['penjualan'] as num).round();
        transactions = (summary['jumlah_transaksi'] as num).round();
        _operationalDataLoaded = true;
      });
      await _loadReportData();
      await _loadUnreadNotificationCount();
    } catch (error) {
      _operationalDataLoaded = true;
      if (mounted) _message('Gagal memuat data toko dari API: $error');
    } finally {
      _operationalDataLoading = false;
    }
  }

  Future<void> _loadReportData() async {
    try {
      final results = await Future.wait([
        widget.auth.api.getDailyReport(),
        widget.auth.api.getMonthlyReport(),
        widget.auth.api.getSalesTrend(),
      ]);
      if (!mounted) return;
      setState(() {
        _dailyReport = results[0];
        _monthlyReport = results[1];
        _salesTrend = results[2];
      });
    } catch (error) {
      if (mounted) _message('Gagal memuat laporan dari API: $error');
    }
  }

  int get total => cart.entries.fold(
    0,
    (sum, entry) => sum + (entry.key.price * entry.value).round(),
  );
  Map<String, dynamic> get _dashboardSummary =>
      (_dashboardData['ringkasan'] as Map<String, dynamic>?) ?? {};
  List<Product> get lowStockProducts =>
      products.where((product) => product.stock <= product.min).toList();
  int get itemCount => cart.length;
  int get received =>
      int.tryParse(cash.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
  String money(num value) {
    final s = value.round().toString();
    final out = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      out.write(s[i]);
      final left = s.length - i - 1;
      if (left > 0 && left % 3 == 0) out.write('.');
    }
    return 'Rp${out.toString()}';
  }

  String _transactionTime(String? value) {
    final date = DateTime.tryParse(value ?? '');
    if (date == null) return '-';
    final local = date.toLocal();
    return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')} ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    search.dispose();
    cash.dispose();
    ownerName.dispose();
    ownerPhone.dispose();
    shopName.dispose();
    shopAddress.dispose();
    widget.auth.removeListener(_authChanged);
    super.dispose();
  }

  void add(Product p) => setState(() => cart[p] = (cart[p] ?? 0) + 1);
  void changeQty(Product p, double delta) => setState(() {
    final next = (cart[p] ?? 0) + delta;
    if (next <= 0) {
      cart.remove(p);
    } else {
      cart[p] = next;
    }
  });

  Future<void> _editCartQuantity(Product product) async {
    final route = MaterialPageRoute<double>(
      builder: (_) => QuantityEditPage(
        name: product.name,
        unit: product.unit,
        current: cart[product] ?? 0,
        stock: product.stock,
        bulk: product.bulk,
      ),
    );
    final quantity = await Navigator.of(context).push<double>(route);
    await route.completed;
    if (quantity == null || !mounted) return;
    setState(() {
      if (quantity == 0) {
        cart.remove(product);
      } else {
        cart[product] = quantity;
      }
    });
  }

  String _formatQuantity(double quantity) =>
      quantity.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');

  @override
  Widget build(BuildContext context) {
    if (widget.auth.status == AuthStatus.restoring) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (widget.auth.status == AuthStatus.restoreFailed) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.auth.message ?? 'Gagal memulihkan sesi.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: widget.auth.restore,
                  child: const Text('Coba lagi'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (!splashPassed) return _splash();
    if (registering || widget.auth.needsOnboarding) return _storeInfo();
    if (widget.auth.status != AuthStatus.signedIn) return _login();
    final pages = [_home(), _cashier(), _stock(), _debts(), _report()];
    return Scaffold(
      body: SafeArea(child: pages[tab]),
      bottomNavigationBar: NavigationBar(
        height: 72,
        selectedIndex: tab,
        backgroundColor: Colors.white,
        indicatorColor: const Color(0xFFE7E7E7),
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Beranda',
          ),
          NavigationDestination(
            icon: Icon(Icons.shopping_basket_outlined),
            selectedIcon: Icon(Icons.shopping_basket),
            label: 'Kasir',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2),
            label: 'Stok',
          ),
          NavigationDestination(
            icon: Icon(Icons.edit_note_outlined),
            selectedIcon: Icon(Icons.edit_note),
            label: 'Utang',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart),
            label: 'Laporan',
          ),
        ],
      ),
    );
  }

  Widget _splash() => Scaffold(
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Align(alignment: Alignment.topRight, child: Text('09.41  ▮ ▰')),
            const Spacer(),
            const Icon(Icons.storefront_outlined, size: 58, color: ink),
            const SizedBox(height: 20),
            const Text(
              'KULAKAN',
              style: TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w700,
                letterSpacing: 2,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Kasir, stok, dan catatan utang',
              style: TextStyle(color: muted, fontSize: 16),
            ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              child: _primary(
                'Mulai',
                () => setState(() => splashPassed = true),
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Teman kelola warung setiap hari.',
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    ),
  );

  Widget _login() => Scaffold(
    backgroundColor: soft,
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: soft,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.storefront_outlined, color: ink),
                  ),
                  const SizedBox(width: 12),
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'KULAKAN',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Asisten usaha warung',
                        style: TextStyle(color: muted, fontSize: 13),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 28),
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: line),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: soft,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        Icons.waving_hand_outlined,
                        color: ink,
                        size: 24,
                      ),
                    ),
                    const SizedBox(height: 22),
                    const Text(
                      'Selamat Datang',
                      style: TextStyle(
                        fontSize: 27,
                        height: 1.18,
                        fontWeight: FontWeight.w700,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Masuk untuk mulai mengelola toko Anda.',
                      style: TextStyle(color: muted, fontSize: 16, height: 1.5),
                    ),
                    const SizedBox(height: 28),
                    _googleLoginButton(),
                    if (widget.auth.message != null) ...[
                      const SizedBox(height: 14),
                      Text(
                        widget.auth.message!,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ],
                    const SizedBox(height: 24),
                    const Row(
                      children: [
                        Expanded(child: Divider()),
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            'PENGGUNA BARU?',
                            style: TextStyle(
                              color: muted,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              letterSpacing: .5,
                            ),
                          ),
                        ),
                        Expanded(child: Divider()),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: widget.auth.busy
                            ? null
                            : widget.auth.signInWithGoogle,
                        icon: const Icon(Icons.add_business_outlined),
                        label: const Text('Daftarkan toko Anda'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: ink,
                          minimumSize: const Size.fromHeight(52),
                          side: const BorderSide(color: ink),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(7),
                          ),
                          textStyle: const TextStyle(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.verified_user_outlined, size: 16, color: muted),
                  SizedBox(width: 7),
                  Text(
                    'Masuk dengan aman menggunakan akun Google',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
  Widget _googleLoginButton() {
    if (widget.auth.busy) {
      return const Center(child: CircularProgressIndicator());
    }
    if (kIsWeb) {
      return FutureBuilder<void>(
        future: widget.auth.prepareGoogle(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Text('Gagal menyiapkan Google Sign-In: ${snapshot.error}');
          }
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          return Center(child: buildWebGoogleButton());
        },
      );
    }
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: widget.auth.signInWithGoogle,
        icon: const Icon(Icons.account_circle_outlined),
        label: const Text('Lanjutkan dengan Google'),
        style: OutlinedButton.styleFrom(
          foregroundColor: ink,
          minimumSize: const Size.fromHeight(52),
          side: const BorderSide(color: ink),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        ),
      ),
    );
  }

  Widget _storeInfo() => Scaffold(
    appBar: AppBar(
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        onPressed: () => setState(() => registering = false),
      ),
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          const Text(
            'Lengkapi informasi',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          const Text(
            'Isi informasi pemilik dan toko untuk mulai menggunakan Kulakan.',
            style: TextStyle(color: muted, fontSize: 16),
          ),
          const SizedBox(height: 28),
          if (widget.auth.message != null) ...[
            Text(
              widget.auth.message!,
              style: const TextStyle(color: Colors.red),
            ),
            const SizedBox(height: 12),
          ],
          _formField('Nama pemilik', 'Masukkan nama lengkap', ownerName),
          _formField(
            'Nomor telepon',
            'Masukkan nomor telepon',
            ownerPhone,
            type: TextInputType.phone,
          ),
          _formField('Nama toko', 'Contoh: Warung Berkah', shopName),
          _formField(
            'Alamat toko',
            'Masukkan alamat toko',
            shopAddress,
            lines: 2,
          ),
          const SizedBox(height: 12),
          _primary(
            widget.auth.busy ? 'Menyimpan...' : 'Simpan dan mulai',
            () async {
              if (widget.auth.busy) return;
              if (widget.auth.status != AuthStatus.signedIn) {
                await widget.auth.signInWithGoogle();
              }
              if (widget.auth.status != AuthStatus.signedIn || !mounted) return;
              await widget.auth.completeStoreSetup(
                ownerName: ownerName.text.trim(),
                phone: ownerPhone.text.trim(),
                storeName: shopName.text.trim(),
                address: shopAddress.text.trim(),
              );
              if (mounted && !widget.auth.needsOnboarding) {
                setState(() => registering = false);
              }
            },
          ),
          const SizedBox(height: 18),
          const Text(
            'Informasi toko dapat diubah kembali melalui menu pengaturan.',
            textAlign: TextAlign.center,
            style: TextStyle(color: muted),
          ),
        ],
      ),
    ),
  );

  Widget _formField(
    String label,
    String hint,
    TextEditingController controller, {
    TextInputType? type,
    int lines = 1,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          keyboardType: type,
          maxLines: lines,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            hintText: hint,
          ),
        ),
      ],
    ),
  );

  Widget _home() => ListView(
    padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
    children: [
      _header(
        widget.auth.store?.storeName ?? 'Kulakan',
        'Ringkasan toko hari ini',
        Icons.settings_outlined,
        () => _settings(),
        showNotifications: true,
      ),
      const SizedBox(height: 18),
      Text(
        'Selamat pagi, ' +
            (widget.auth.store?.ownerName ?? 'Pemilik toko') +
            '.',
        style: const TextStyle(fontSize: 17),
      ),
      const SizedBox(height: 16),
      _card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Penjualan hari ini'),
            Text(
              money(todaySales),
              style: const TextStyle(fontSize: 34, fontWeight: FontWeight.bold),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '$transactions transaksi',
                  style: const TextStyle(color: muted),
                ),
                Text(
                  'Laba ' +
                      money((_dashboardSummary['laba_sederhana'] as num?) ?? 0),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Tunai\n' +
                      money(
                        (_dashboardSummary['tunai_penjualan'] as num?) ?? 0,
                      ),
                  style: const TextStyle(height: 1.6),
                ),
                Text(
                  'Utang baru\n' +
                      money((_dashboardSummary['utang_baru'] as num?) ?? 0),
                  style: const TextStyle(height: 1.6),
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      _primary('Mulai transaksi kasir', () => setState(() => tab = 1)),
      const SizedBox(height: 18),
      const Text('Akses cepat', style: TextStyle(fontSize: 19)),
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(child: _outline('Stok masuk', () => _adjustStock())),
          const SizedBox(width: 10),
          Expanded(child: _outline('Catat cicilan', () => _addInstallment())),
        ],
      ),
      const SizedBox(height: 16),
      if (lowStockProducts.isNotEmpty)
        InfoBox(
          icon: Icons.warning_amber_outlined,
          text:
              '${lowStockProducts.length} produk menipis · ${lowStockProducts.take(2).map((product) => product.name).join(' dan ')}. Periksa stok sebelum belanja.',
        ),
      const SizedBox(height: 20),
      _sectionTitle(
        'Pengingat utang',
        'Lihat semua',
        () => setState(() => tab = 3),
      ),
      if (debts.isNotEmpty)
        _debtRow(debts.first, onTap: () => _debtDetails(debts.first))
      else
        const ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('Belum ada catatan utang.'),
          subtitle: Text('Utang pelanggan akan muncul di sini.'),
        ),
      const SizedBox(height: 14),
      _sectionTitle(
        'Transaksi terakhir',
        'Riwayat',
        () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => TransactionHistoryPage(
              api: widget.auth.api,
              formatMoney: money,
            ),
          ),
        ),
      ),
      if (_latestTransaction != null)
        ListTile(
          contentPadding: EdgeInsets.zero,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => TransactionHistoryPage(
                api: widget.auth.api,
                formatMoney: money,
                initialTransactionId: _latestTransaction!['id'] as String?,
              ),
            ),
          ),
          title: Text(
            '#${_latestTransaction!['no_transaksi']}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          subtitle: Text(
            '${_transactionTime(_latestTransaction!['created_at'] as String?)} · ${_latestTransaction!['jumlah_jenis_produk'] ?? 0} jenis produk · ${_latestTransaction!['metode_bayar'] == 'utang' ? 'Utang' : 'Tunai'}',
          ),
          trailing: Text(
            money((_latestTransaction!['total'] as num?) ?? 0),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        )
      else
        const ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('Belum ada transaksi.'),
          subtitle: Text('Transaksi yang tersimpan akan tampil di sini.'),
        ),
    ],
  );

  Widget _cashier() {
    final q = search.text.toLowerCase();
    final visible = products
        .where(
          (p) =>
              p.name.toLowerCase().contains(q) &&
              (productFilter == 'Semua' ||
                  productFilter == 'Barang curah' && p.bulk ||
                  productFilter == 'Favorit' && p.favorite),
        )
        .toList();
    return Column(
      children: [
        _header(
          'Kasir',
          'Transaksi baru · Pelanggan umum',
          Icons.settings_outlined,
          () => _message('Pengaturan kasir'),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: search,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Cari nama / kode',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              IconButton.filledTonal(
                onPressed: () => _barcodeDialog(),
                icon: const Icon(Icons.qr_code_scanner),
                style: IconButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: const BorderSide(color: ink),
                  ),
                  backgroundColor: Colors.white,
                  foregroundColor: ink,
                  fixedSize: const Size(52, 52),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: _filterButtons(
            ['Semua', 'Favorit', 'Barang curah'],
            productFilter,
            (v) => setState(() => productFilter = v),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            children: [
              ...visible.map(
                (p) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    p.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${p.bulk ? 'Curah' : 'Kemasan'} · Stok ${p.stock} ${p.unit}',
                    style: const TextStyle(color: muted),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${money(p.price)}/${p.unit}'),
                      const SizedBox(width: 10),
                      IconButton(
                        onPressed: () => add(p),
                        icon: const Icon(Icons.add),
                        style: IconButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                            side: const BorderSide(color: line),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (cart.isNotEmpty) _cartSummary(),
              if (cart.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 22),
                  child: _primary(
                    'Lanjut pembayaran · ${money(total)}',
                    () async {
                      final route = MaterialPageRoute<Map<String, dynamic>>(
                        builder: (_) => _checkout(),
                      );
                      final receipt = await Navigator.of(context)
                          .push<Map<String, dynamic>>(route);
                      await route.completed;
                      if (!mounted || receipt == null) return;
                      final stockChanges = cart.entries.map((entry) {
                        final product = entry.key;
                        final after = product.stock - entry.value;
                        return TransactionStockChange(
                          productName: product.name,
                          before: product.stock,
                          after: after < 0 ? 0 : after,
                          unit: product.unit,
                        );
                      }).toList();
                      setState(() {
                        cart.clear();
                        tab = 0;
                        _operationalDataLoaded = false;
                      });
                      final successRoute = MaterialPageRoute<String>(
                        builder: (_) => TransactionSuccessPage(
                          receipt: receipt,
                          stockChanges: stockChanges,
                          formatMoney: money,
                        ),
                      );
                      final nextStep = await Navigator.of(context)
                          .push<String>(successRoute);
                      await successRoute.completed;
                      if (!mounted) return;
                      await _loadOperationalData();
                      if (!mounted) return;
                      if (nextStep == 'new') {
                        setState(() => tab = 1);
                      } else if (nextStep == 'history') {
                        await Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(
                            builder: (_) => TransactionHistoryPage(
                              api: widget.auth.api,
                              formatMoney: money,
                            ),
                          ),
                        );
                      }
                    },
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _cartSummary() => _card(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Keranjang · $itemCount produk',
              style: const TextStyle(fontSize: 17),
            ),
            TextButton(
              onPressed: () => setState(cart.clear),
              child: const Text('Kosongkan'),
            ),
          ],
        ),
        ...cart.entries.map(
          (e) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        e.key.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        '${e.value} ${e.key.unit} × ${money(e.key.price)} = ${money(e.key.price * e.value)}',
                        style: const TextStyle(color: muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                _qtyControl(e.key),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Total belanja', style: TextStyle(color: muted)),
            Text(
              money(total),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _qtyControl(Product p) => Container(
    decoration: BoxDecoration(
      border: Border.all(color: line),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: () => changeQty(p, -1),
          icon: const Icon(Icons.remove, size: 18),
        ),
        TextButton.icon(
          onPressed: () => _editCartQuantity(p),
          icon: const Icon(Icons.edit_outlined, size: 14),
          label: Text('${_formatQuantity(cart[p]!)} ${p.unit}'),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            minimumSize: const Size(0, 40),
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: () => changeQty(p, 1),
          icon: const Icon(Icons.add, size: 18),
        ),
      ],
    ),
  );

  Widget _stock() {
    final lowStockProducts = products.where((p) => p.stock <= p.min).toList();
    final q = search.text.toLowerCase();
    final list = products
        .where(
          (p) =>
              p.name.toLowerCase().contains(q) &&
              (stockFilter == 'Semua' || p.stock <= p.min),
        )
        .toList();
    return Column(
      children: [
        _header(
          'Stok produk',
          products.length.toString() + ' produk · Satuan sesuai barang',
          Icons.settings_outlined,
          () => _settings(),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: Row(
            children: [
              Expanded(child: _outline('+ Tambah produk', _addProduct)),
              const SizedBox(width: 10),
              Expanded(child: _outline('Masuk / keluar', () => _adjustStock())),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: TextField(
            controller: search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Cari produk',
              hintText: 'Nama produk / barcode',
              border: OutlineInputBorder(),
              suffixIcon: Icon(Icons.search),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: _filterButtons(
            ['Semua', 'Menipis'],
            stockFilter,
            (v) => setState(() => stockFilter = v),
            label: (v) => v == 'Semua'
                ? 'Semua (' + products.length.toString() + ')'
                : 'Menipis (' + lowStockProducts.length.toString() + ')',
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            children: [
              if (stockFilter == 'Menipis' && lowStockProducts.isNotEmpty)
                InfoBox(
                  icon: Icons.warning_amber_outlined,
                  text:
                      lowStockProducts.length.toString() +
                      ' produk mencapai batas minimum.',
                ),
              if (list.isEmpty)
                const ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Belum ada produk untuk ditampilkan.'),
                  subtitle: Text('Tambahkan produk, termasuk barang curah.'),
                ),
              ...list.map(
                (p) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  onTap: () => _productDetails(p),
                  title: Text(
                    p.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${money(p.price)}/${p.unit} · ${p.bulk ? 'Curah' : 'Kemasan'}${p.favorite ? ' · Favorit' : ''}',
                    style: const TextStyle(color: muted),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${p.stock} ${p.unit}',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            p.stock <= p.min ? 'Menipis' : 'Cukup',
                            style: TextStyle(
                              color: p.stock <= p.min
                                  ? Colors.deepOrange
                                  : muted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => _adjustStock(p),
                        child: const Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(
                            Icons.arrow_forward_ios,
                            size: 17,
                            color: ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Stok berkurang otomatis setiap transaksi kasir.',
                  style: TextStyle(color: muted),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _debts() {
    final list = debts
        .where(
          (d) =>
              debtFilter != 'Lunas' &&
              d.balance > 0 &&
              d.name.toLowerCase().contains(search.text.toLowerCase()),
        )
        .toList();
    final outstanding = debts.fold<int>(0, (s, d) => s + d.balance);
    return Column(
      children: [
        _header(
          'Utang pelanggan',
          'Catatan piutang ' + (widget.auth.store?.storeName ?? 'toko Anda'),
          Icons.settings_outlined,
          () => _settings(),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            children: [
              _card(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Total utang belum lunas'),
                    Text(
                      money(outstanding),
                      style: const TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '${debts.length} tagihan · ${debts.where((debt) => debt.due == 'Hari ini').length} jatuh tempo hari ini',
                      style: const TextStyle(color: muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(child: _primary('+ Catat utang', _newDebt)),
                  const SizedBox(width: 10),
                  Expanded(child: _outline('+ Pelanggan', _addCustomer)),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: search,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Cari pelanggan',
                  hintText: 'Nama / nomor HP',
                  border: OutlineInputBorder(),
                  suffixIcon: Icon(Icons.search),
                ),
              ),
              const SizedBox(height: 12),
              _filterButtons(
                ['Belum lunas', 'Jatuh tempo', 'Lunas'],
                debtFilter,
                (v) => setState(() => debtFilter = v),
              ),
              const SizedBox(height: 10),
              InfoBox(
                icon: Icons.notifications_none,
                text: debts.any((debt) => debt.due == 'Hari ini')
                    ? 'Ada tagihan jatuh tempo hari ini. Pengiriman pengingat belum disediakan oleh API.'
                    : 'Tagihan dan tanggal jatuh tempo dimuat dari API toko.',
              ),
              ...list.map((d) => _debtRow(d, onTap: () => _debtDetails(d))),
            ],
          ),
        ),
      ],
    );
  }

  Widget _debtRow(Debt d, {VoidCallback? onTap}) => ListTile(
    onTap: onTap,
    contentPadding: EdgeInsets.zero,
    title: Text(d.name, style: const TextStyle(fontWeight: FontWeight.w600)),
    subtitle: Text(
      '${d.phone} · Jatuh tempo ${d.due}',
      style: const TextStyle(color: muted),
    ),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              money(d.balance),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            Text(d.due, style: const TextStyle(color: muted)),
          ],
        ),
        const SizedBox(width: 8),
        InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: const Padding(
            padding: EdgeInsets.all(8),
            child: Icon(Icons.arrow_forward_ios, size: 17, color: ink),
          ),
        ),
      ],
    ),
  );

  Map<String, dynamic> get _selectedReportSummary =>
      (((monthly ? _monthlyReport : _dailyReport)['ringkasan'])
          as Map<String, dynamic>?) ??
      <String, dynamic>{};
  Map<String, dynamic> get _monthlySummary =>
      (_monthlyReport['ringkasan'] as Map<String, dynamic>?) ??
      <String, dynamic>{};
  Map<String, dynamic> get _monthlyDebtSummary =>
      (_monthlyReport['piutang'] as Map<String, dynamic>?) ??
      <String, dynamic>{};

  Widget _salesTrendChart() {
    final points = (_salesTrend['points'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>();
    final maximum = points.fold<num>(
      0,
      (current, point) => (point['penjualan'] as num) > current
          ? point['penjualan'] as num
          : current,
    );
    if (points.isEmpty) return const Text('Belum ada data penjualan.');
    return SizedBox(
      height: 150,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: points.map((point) {
          final sales = (point['penjualan'] as num?) ?? 0;
          final date = DateTime.tryParse(point['tanggal'] as String? ?? '');
          return Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Container(
                width: 28,
                height: maximum == 0 ? 4 : (130 * sales / maximum).toDouble(),
                color: sales == maximum ? ink : const Color(0xFFE3E3E3),
              ),
              const SizedBox(height: 5),
              Text(
                date == null ? '--' : '${date.day}/${date.month}',
                style: const TextStyle(color: muted, fontSize: 11),
              ),
            ],
          );
        }).toList(),
      ),
    );
  }

  Widget _report() => ListView(
    padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
    children: [
      _header(
        'Laporan toko',
        'Data laporan dari server',
        Icons.settings_outlined,
        () => _settings(),
      ),
      const SizedBox(height: 14),
      _filterButtons(
        ['Harian', 'Bulanan'],
        monthly ? 'Bulanan' : 'Harian',
        (s) => setState(() => monthly = s == 'Bulanan'),
      ),
      const SizedBox(height: 14),
      _card(
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(Icons.chevron_left),
            Text(
              (monthly ? _monthlyReport['bulan'] : _dailyReport['tanggal'])
                      as String? ??
                  'Memuat laporan',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            Icon(Icons.chevron_right),
          ],
        ),
      ),
      const SizedBox(height: 14),
      _card(
        Column(
          children: [
            _reportRow(
              monthly ? 'Penjualan bulan ini' : 'Penjualan hari ini',
              money((_selectedReportSummary['penjualan'] as num?) ?? 0),
              bold: true,
            ),
            _reportRow(
              'Modal barang terjual',
              money(
                (_selectedReportSummary['modal_barang_terjual'] as num?) ?? 0,
              ),
            ),
            _reportRow(
              'Laba sederhana',
              money((_selectedReportSummary['laba_sederhana'] as num?) ?? 0),
              bold: true,
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '${_selectedReportSummary['jumlah_transaksi'] ?? 0} transaksi · Tunai ${money((_selectedReportSummary['tunai_penjualan'] as num?) ?? 0)} · Utang ${money((_selectedReportSummary['utang_baru'] as num?) ?? 0)}',
                style: TextStyle(color: muted, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      const Text('Tren penjualan 6 hari', style: TextStyle(fontSize: 18)),
      _salesTrendChart(),
      _card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ringkasan bulan ${_monthlyReport['bulan'] ?? ''}',
              style: const TextStyle(fontSize: 17),
            ),
            const SizedBox(height: 10),
            _reportRow(
              'Penjualan · ${_monthlySummary['jumlah_transaksi'] ?? 0} transaksi',
              money((_monthlySummary['penjualan'] as num?) ?? 0),
            ),
            _reportRow(
              'Modal barang terjual',
              money((_monthlySummary['modal_barang_terjual'] as num?) ?? 0),
            ),
            _reportRow(
              'Laba sederhana',
              money((_monthlySummary['laba_sederhana'] as num?) ?? 0),
              bold: true,
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      _card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Rekap utang bulan ini', style: TextStyle(fontSize: 17)),
            _reportRow(
              'Utang tercatat',
              money((_monthlyDebtSummary['nominal_tercatat'] as num?) ?? 0),
            ),
            _reportRow(
              'Cicilan diterima',
              money((_monthlyDebtSummary['cicilan_diterima'] as num?) ?? 0),
            ),
            _reportRow(
              'Sisa utang saat ini',
              money((_monthlyDebtSummary['saldo_saat_ini'] as num?) ?? 0),
              bold: true,
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      const Text(
        'Laba = penjualan − modal barang terjual, belum termasuk biaya toko. Cicilan bukan penjualan baru.',
        style: TextStyle(color: muted, fontSize: 12),
      ),
    ],
  );

  Widget _checkout() => StatefulBuilder(
    builder: (context, setCheckoutState) => Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back),
        ),
        title: const Text('Pembayaran'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            '$itemCount jenis produk · Pelanggan umum',
            style: const TextStyle(color: muted),
          ),
          const SizedBox(height: 18),
          _card(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Total belanja'),
                Text(
                  money(total),
                  style: const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                ...cart.entries.map(
                  (e) => _reportRow(
                    '${e.key.name} · ${e.value} ${e.key.unit}',
                    money(e.key.price * e.value),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const Text('Metode pembayaran', style: TextStyle(fontSize: 18)),
          const SizedBox(height: 10),
          _filterButtons(
            ['Tunai', 'Catat utang'],
            paymentMethod,
            (s) => setCheckoutState(() => paymentMethod = s),
          ),
          const SizedBox(height: 16),
          if (paymentMethod == 'Tunai') ...[
            const Text(
              'Uang diterima',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: cash,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              inputFormatters: [_RupiahInputFormatter()],
              onChanged: (_) => setCheckoutState(() {}),
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                prefixText: 'Rp ',
                hintText: '0',
                helperText:
                    'Ketik angka saja; titik ribuan ditambahkan otomatis.',
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _outline(
                  'Uang pas',
                  () => setCheckoutState(
                    () => cash.text = _groupDigits(total.toString()),
                  ),
                ),
                _outline(
                  'Rp50.000',
                  () => setCheckoutState(() => cash.text = '50.000'),
                ),
                _outline(
                  'Rp100.000',
                  () => setCheckoutState(() => cash.text = '100.000'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _card(
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Kembalian', style: TextStyle(color: muted)),
                  Text(
                    money((received - total).clamp(0, 999999999)),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
          ] else ...[
            if (customers.isEmpty)
              const Text(
                'Tambahkan data pelanggan terlebih dahulu untuk mencatat utang.',
              )
            else ...[
              DropdownButtonFormField<String>(
                value: customers.any((c) => c.id == checkoutCustomerId)
                    ? checkoutCustomerId
                    : customers.first.id,
                decoration: const InputDecoration(
                  labelText: 'Pilih pelanggan',
                  border: OutlineInputBorder(),
                ),
                items: customers
                    .map(
                      (customer) => DropdownMenuItem(
                        value: customer.id,
                        child: Text('${customer.name} · ${customer.phone}'),
                      ),
                    )
                    .toList(),
                onChanged: (value) =>
                    setCheckoutState(() => checkoutCustomerId = value),
              ),
              const SizedBox(height: 8),
            ],
            OutlinedButton.icon(
              onPressed: () async {
                await _addCustomer();
                if (mounted) setCheckoutState(() {});
              },
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Tambah pelanggan baru'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: checkoutDueDate.isBefore(DateTime.now())
                      ? DateTime.now()
                      : checkoutDueDate,
                  firstDate: DateTime.now(),
                  lastDate: DateTime.now().add(const Duration(days: 3650)),
                );
                if (picked != null) {
                  setCheckoutState(() => checkoutDueDate = picked);
                }
              },
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text('Jatuh tempo · ${_dateOnly(checkoutDueDate)}'),
            ),
          ],
          const SizedBox(height: 14),
          const InfoBox(
            icon: Icons.info_outline,
            text: 'Transaksi tersimpan ke riwayat dan stok barang otomatis berkurang. Catat utang akan membuat tagihan untuk pelanggan terpilih.',
          ),
          const SizedBox(height: 18),
          _primary(
            paymentMethod == 'Tunai'
                ? 'Selesaikan pembayaran'
                : 'Simpan transaksi utang',
            _finishPayment,
          ),
          const SizedBox(height: 10),
          _outline('Kembali ke keranjang', () => Navigator.pop(context)),
        ],
      ),
    ),
  );

  String _dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  Future<void> _finishPayment() async {
    if (cart.isEmpty) return;
    if (paymentMethod == 'Tunai' && received < total) {
      _message('Uang diterima belum cukup.');
      return;
    }
    if (paymentMethod == 'Catat utang' &&
        !customers.any((customer) => customer.id == checkoutCustomerId)) {
      _message('Pilih atau tambahkan pelanggan untuk mencatat utang.');
      return;
    }
    if (cart.keys.any((product) => product.id == null)) {
      _message('Produk belum tersinkron dengan server. Muat ulang aplikasi.');
      return;
    }
    try {
      final receipt = await widget.auth.api.createTransaction(
        items: cart.entries
            .map(
              (entry) => {'product_id': entry.key.id!, 'jumlah': entry.value},
            )
            .toList(),
        amountReceived: paymentMethod == 'Tunai' ? received : 0,
        expectedTotal: total,
        method: paymentMethod == 'Tunai' ? 'tunai' : 'utang',
        customerId: paymentMethod == 'Tunai' ? null : checkoutCustomerId,
        dueDate: paymentMethod == 'Tunai' ? null : _dateOnly(checkoutDueDate),
      );
      if (!mounted) return;
      Navigator.pop(context, receipt);
    } catch (error) {
      _message('Transaksi gagal disimpan: $error');
    }
  }

  Widget _header(
    String title,
    String subtitle,
    IconData icon,
    VoidCallback action, {
    bool showNotifications = false,
  }) => Container(
    padding: const EdgeInsets.fromLTRB(0, 8, 0, 14),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: line)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 23)),
              const SizedBox(height: 3),
              Text(subtitle, style: const TextStyle(color: muted)),
            ],
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showNotifications)
              IconButton(
                onPressed: () => _notifications(),
                icon: Badge(
                  isLabelVisible: _unreadNotificationCount > 0,
                  label: Text(
                    _unreadNotificationCount > 99
                        ? '99+'
                        : '$_unreadNotificationCount',
                  ),
                  child: const Icon(Icons.notifications_none),
                ),
              ),
            IconButton(onPressed: action, icon: Icon(icon)),
          ],
        ),
      ],
    ),
  );

  Widget _card(Widget child) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: soft,
      border: Border.all(color: line),
      borderRadius: BorderRadius.circular(10),
    ),
    child: child,
  );
  Widget _primary(String text, VoidCallback onPressed) => SizedBox(
    height: 52,
    child: FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: ink,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
      ),
      child: Text(
        text,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
      ),
    ),
  );
  Widget _outline(String text, VoidCallback onPressed) => SizedBox(
    height: 48,
    child: OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        side: const BorderSide(color: ink),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
  );
  Widget _filter(
    String text,
    String active,
    ValueChanged<String> select,
  ) => SizedBox(
    height: 44,
    child: OutlinedButton(
      onPressed: () => select(text),
      style: OutlinedButton.styleFrom(
        backgroundColor: text == active
            ? const Color(0xFFE5E5E5)
            : Colors.white,
        foregroundColor: ink,
        side: BorderSide(color: text == active ? ink : const Color(0xFFBDBDBD)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        padding: const EdgeInsets.symmetric(horizontal: 7),
      ),
      child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
    ),
  );
  Widget _filterButtons(
    List<String> values,
    String selected,
    ValueChanged<String> onSelect, {
    String Function(String)? label,
  }) => Row(
    children: values.map((v) {
      final text = label?.call(v) ?? v;
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.only(right: 6),
          child: _filter(text, v == selected ? text : '', (_) => onSelect(v)),
        ),
      );
    }).toList(),
  );
  Widget _sectionTitle(String title, String action, VoidCallback onTap) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(title, style: const TextStyle(fontSize: 18)),
      TextButton(onPressed: onTap, child: Text(action)),
    ],
  );
  Widget _reportRow(String label, String value, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: muted)),
        ),
        Text(
          value,
          style: TextStyle(
            fontWeight: bold ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ],
    ),
  );

  Future<void> _barcodeDialog() async {
    final route = MaterialPageRoute<String>(
      builder: (_) => const BarcodeScannerPage(),
    );
    final scannedValue = await Navigator.of(context).push<String>(route);
    await route.completed;
    if (scannedValue == null || !mounted) return;
    final code = scannedValue.trim();
    final uri = Uri.tryParse(code);
    if (uri != null && (uri.hasScheme || code.contains('/'))) {
      _message(
        'Yang terbaca QR/tautan, bukan barcode garis produk. Arahkan kamera ke garis barcode pada kemasan.',
      );
      return;
    }
    final localMatch = products.where(
      (product) => product.barcode?.trim().toLowerCase() == code.toLowerCase(),
    );
    if (localMatch.isNotEmpty) {
      final product = localMatch.first;
      if (product.stock < 1) {
        _message('Stok ' + product.name + ' tidak cukup untuk ditambahkan.');
        return;
      }
      add(product);
      _message(product.name + ' ditambahkan ke keranjang.');
      return;
    }
    try {
      final row = await widget.auth.api.getProductByBarcode(code);
      final productId = row['id'] as String;
      final existingIndex = products.indexWhere((p) => p.id == productId);
      late final Product product;
      if (existingIndex >= 0) {
        product = products[existingIndex];
      } else {
        product = Product(
          row['nama_produk'] as String,
          (row['harga_jual'] as num).round(),
          row['satuan'] as String,
          (row['stok'] as num).toDouble(),
          id: productId,
          barcode: row['barcode'] as String?,
          costPrice: (row['harga_modal'] as num).round(),
          favorite: row['is_favorit'] as bool? ?? false,
          bulk: row['jenis_barang'] == 'curah',
          min: (row['batas_stok_menipis'] as num).toDouble(),
        );
        setState(() => products.add(product));
      }
      if (product.stock < 1) {
        _message('Stok ' + product.name + ' tidak cukup untuk ditambahkan.');
        return;
      }
      add(product);
      _message(product.name + ' ditambahkan ke keranjang.');
    } catch (error) {
      if (error is ApiException && error.code == 'NOT_FOUND') {
        final cartProducts = cart.keys.toList();
        final canLinkExisting = cartProducts.any(
          (product) => product.id != null,
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Barcode belum terhubung ke produk di katalog toko.'),
            action: SnackBarAction(
              label: canLinkExisting
                  ? 'Hubungkan ke keranjang'
                  : 'Daftarkan produk',
              onPressed: canLinkExisting
                  ? () => _linkBarcodeToCartProduct(code, cartProducts)
                  : () => _addProduct(initialBarcode: code),
            ),
          ),
        );
      } else {
        _message('Gagal mencari barcode: ' + error.toString());
      }
    }
  }

  Future<void> _linkBarcodeToCartProduct(
    String code,
    List<Product> cartProducts,
  ) async {
    final eligible = cartProducts
        .where((product) => product.id != null)
        .toList();
    if (eligible.isEmpty) {
      _message('Produk di keranjang belum tersimpan di katalog toko.');
      return;
    }
    final selected = await showDialog<Product>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hubungkan barcode'),
        content: Text(
          'Pilih produk yang cocok dengan barcode $code. Setelah disimpan, scan berikutnya akan langsung mengenali produk ini.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Batal'),
          ),
          ...eligible.map(
            (product) => TextButton(
              onPressed: () => Navigator.pop(dialogContext, product),
              child: Text(product.name),
            ),
          ),
        ],
      ),
    );
    if (selected == null || !mounted) return;
    try {
      final details = await widget.auth.api.getProduct(selected.id!);
      final updated = await widget.auth.api.updateProduct(
        id: selected.id!,
        version: details['version'] as int,
        name: details['nama_produk'] as String,
        salePrice: (details['harga_jual'] as num).round(),
        costPrice: (details['harga_modal'] as num).round(),
        unit: details['satuan'] as String,
        kind: details['jenis_barang'] as String,
        lowStockLimit: (details['batas_stok_menipis'] as num).toDouble(),
        barcode: code,
        favorite: details['is_favorit'] as bool? ?? false,
      );
      if (!mounted) return;
      setState(() => selected.barcode = updated['barcode'] as String? ?? code);
      _message('Barcode berhasil dihubungkan ke ${selected.name}.');
    } catch (error) {
      _message('Gagal menghubungkan barcode: $error');
    }
  }

  Future<void> _addProduct({String? initialBarcode}) async {
    final route = MaterialPageRoute<Map<String, dynamic>>(
      builder: (_) => ProductCreatePage(
        api: widget.auth.api,
        formatMoney: money,
        initialBarcode: initialBarcode,
        scanBarcode: _scanProductBarcode,
      ),
    );
    final row = await Navigator.of(context).push<Map<String, dynamic>>(route);
    await route.completed;
    if (row == null || !mounted) return;
    setState(
      () => products.add(
        Product(
          row['nama_produk'] as String,
          (row['harga_jual'] as num).round(),
          row['satuan'] as String,
          (row['stok'] as num).toDouble(),
          id: row['id'] as String,
          barcode: row['barcode'] as String?,
          costPrice: (row['harga_modal'] as num).round(),
          favorite: row['is_favorit'] as bool? ?? false,
          bulk: row['jenis_barang'] == 'curah',
          min: (row['batas_stok_menipis'] as num).toDouble(),
        ),
      ),
    );
    _message('Produk berhasil disimpan ke API.');
  }

  Future<String?> _scanProductBarcode() async {
    final route = MaterialPageRoute<String>(
      builder: (_) => const BarcodeScannerPage(),
    );
    final scannedValue = await Navigator.of(context).push<String>(route);
    await route.completed;
    if (scannedValue == null || !mounted) return null;
    final code = scannedValue.trim();
    final uri = Uri.tryParse(code);
    if (uri != null && (uri.hasScheme || code.contains('/'))) {
      _message(
        'Yang terbaca QR/tautan, bukan barcode garis produk. Arahkan kamera ke garis barcode pada kemasan.',
      );
      return null;
    }
    return code;
  }

  Future<void> _adjustStock([Product? initialProduct]) async {
    if (products.isEmpty) {
      _message('Tambahkan produk terlebih dahulu sebelum mengubah stok.');
      return;
    }
    final route = MaterialPageRoute<Map<String, dynamic>>(
      builder: (_) => StockMovementPage(
        api: widget.auth.api,
        products: products,
        initialProduct: initialProduct,
        formatMoney: money,
      ),
    );
    final result = await Navigator.of(context)
        .push<Map<String, dynamic>>(route);
    await route.completed;
    if (result == null || !mounted) return;
    final selected = result['product'] as Product;
    final updatedProduct = result['updatedProduct'] as Map<String, dynamic>;
    setState(() {
      selected.stock = (updatedProduct['stok'] as num).toDouble();
      _operationalDataLoaded = false;
    });
    await _loadOperationalData();
    final isIn = result['type'] == 'masuk';
    _message(isIn ? 'Stok berhasil ditambahkan.' : 'Stok berhasil dikurangi.');
  }

  Future<void> _newDebt() async {
    if (customers.isEmpty) {
      _message('Tambahkan pelanggan terlebih dahulu.');
      return;
    }
    final amount = TextEditingController();
    var customerId = checkoutCustomerId ?? customers.first.id;
    var dueDate = DateTime.now();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Catat utang'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: customerId,
                decoration: const InputDecoration(labelText: 'Pelanggan'),
                items: customers
                    .map(
                      (c) => DropdownMenuItem(value: c.id, child: Text(c.name)),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) setDialogState(() => customerId = value);
                },
              ),
              TextField(
                controller: amount,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Jumlah utang'),
              ),
              TextButton.icon(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: dialogContext,
                    initialDate: dueDate,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 3650)),
                  );
                  if (picked != null) setDialogState(() => dueDate = picked);
                },
                icon: const Icon(Icons.calendar_month_outlined),
                label: Text('Jatuh tempo · ${_dateOnly(dueDate)}'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
    final nominal = int.tryParse(amount.text.replaceAll(RegExp(r'\D'), ''));
    amount.dispose();
    if (ok != true) return;
    if (nominal == null || nominal < 1) {
      _message('Jumlah utang harus lebih dari nol.');
      return;
    }
    try {
      await widget.auth.api.createManualDebt(
        customerId: customerId,
        amount: nominal,
        dueDate: _dateOnly(dueDate),
      );
      _operationalDataLoaded = false;
      await _loadOperationalData();
      _message('Utang berhasil dicatat.');
    } catch (error) {
      _message('Gagal mencatat utang: $error');
    }
  }

  Future<void> _addCustomer() async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tambah pelanggan'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Nama'),
            ),
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Nomor HP (opsional)',
                helperText: 'Boleh dikosongkan kalau pelanggan tidak punya HP.',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    if (ok == true && name.text.trim().isNotEmpty) {
      try {
        final row = await widget.auth.api.createCustomer(
          name: name.text.trim(),
          phone: phone.text.trim().isEmpty ? null : phone.text.trim(),
        );
        if (!mounted) return;
        final customer = Customer(
          row['id'] as String,
          row['nama'] as String,
          row['no_hp'] as String? ?? '-',
        );
        setState(() {
          customers.add(customer);
          checkoutCustomerId = customer.id;
        });
        _message('Pelanggan berhasil ditambahkan.');
      } catch (error) {
        _message('Gagal menambahkan pelanggan: $error');
      }
    }
    name.dispose();
    phone.dispose();
  }

  Future<void> _debtDetails(Debt d) async {
    if (d.id == null) {
      _message('Tagihan ini belum tersinkron dengan server.');
      return;
    }
    try {
      final results = await Future.wait([
        widget.auth.api.getDebt(d.id!),
        widget.auth.api.getDebtPayments(debtId: d.id!, limit: 10),
      ]);
      if (!mounted) return;
      final details = results[0] as Map<String, dynamic>;
      final payments = results[1] as List<Map<String, dynamic>>;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => DebtDetailPage(
            debt: d,
            details: details,
            payments: payments,
            formatMoney: money,
            onInstallment: () => _addInstallment(d),
          ),
        ),
      );
    } catch (error) {
      if (mounted) _message('Gagal memuat detail tagihan: $error');
    }
  }

  Future<void> _customerDetails(String customerId) async {
    try {
      final results = await Future.wait([
        widget.auth.api.getCustomer(customerId),
        widget.auth.api.getDebtPayments(customerId: customerId, limit: 10),
      ]);
      if (!mounted) return;
      final customer = results[0] as Map<String, dynamic>;
      final payments = results[1] as List<Map<String, dynamic>>;
      final action = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (sheetContext) => Padding(
          padding: const EdgeInsets.all(24),
          child: SafeArea(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    customer['nama'] as String? ?? 'Pelanggan',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    customer['no_hp'] as String? ?? 'Nomor HP belum diisi',
                    style: const TextStyle(color: muted),
                  ),
                  if ((customer['alamat'] as String?)?.isNotEmpty == true)
                    Text(customer['alamat'] as String),
                  const SizedBox(height: 16),
                  Text(
                    'Sisa utang ${money((customer['total_sisa_utang'] as num?) ?? 0)}',
                  ),
                  Text(
                    'Tagihan aktif ${customer['jumlah_tagihan_aktif'] ?? 0}',
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Riwayat pembayaran',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  if (payments.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text('Belum ada pembayaran tercatat.'),
                    )
                  else
                    ...payments.map(
                      (payment) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(money((payment['nominal'] as num?) ?? 0)),
                        subtitle: Text(
                          '${payment['tanggal_bayar'] ?? 'Tanggal tidak tersedia'} · ${payment['no_utang'] ?? 'Tagihan'}',
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  _primary(
                    'Ubah data pelanggan',
                    () => Navigator.pop(sheetContext, 'edit'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      if (action == 'edit' && mounted) {
        await _editCustomer(customer);
      }
    } catch (error) {
      if (mounted) _message('Gagal memuat detail pelanggan: $error');
    }
  }

  Future<void> _editCustomer(Map<String, dynamic> customer) async {
    final name = TextEditingController(text: customer['nama'] as String? ?? '');
    final phone = TextEditingController(
      text: customer['no_hp'] as String? ?? '',
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Ubah data pelanggan'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Nama'),
            ),
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Nomor HP'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    final customerId = customer['id'] as String?;
    final version = customer['version'] as int?;
    if (ok != true) {
      name.dispose();
      phone.dispose();
      return;
    }
    if (name.text.trim().isEmpty || customerId == null || version == null) {
      name.dispose();
      phone.dispose();
      _message('Data pelanggan tidak lengkap atau belum mendukung pembaruan.');
      return;
    }
    try {
      await widget.auth.api.updateCustomer(
        id: customerId,
        version: version,
        name: name.text.trim(),
        phone: phone.text.trim().isEmpty ? null : phone.text.trim(),
      );
      _operationalDataLoaded = false;
      await _loadOperationalData();
      _message('Data pelanggan berhasil diperbarui.');
    } catch (error) {
      _message('Gagal memperbarui data pelanggan: $error');
    } finally {
      name.dispose();
      phone.dispose();
    }
  }

  Future<void> _addInstallment([Debt? debt]) async {
    if (debt == null && debts.isEmpty) {
      _message('Belum ada utang pelanggan yang bisa dicatat cicilannya.');
      return;
    }
    final target = debt ?? debts.first;
    if (target.id == null) {
      _message('Tagihan ini belum tersinkron dengan server.');
      return;
    }
    final route = MaterialPageRoute<int>(
      builder: (_) => InstallmentPaymentPage(
        customerName: target.name,
        remaining: target.balance,
      ),
    );
    final nominal = await Navigator.of(context).push<int>(route);
    await route.completed;
    if (nominal == null || !mounted) return;
    try {
      await widget.auth.api.recordDebtPayment(
        debtId: target.id!,
        amount: nominal,
      );
      _operationalDataLoaded = false;
      await _loadOperationalData();
      _message('Cicilan berhasil dicatat.');
    } catch (error) {
      _message('Gagal mencatat cicilan: $error');
    }
  }

  Future<void> _productDetails(Product p) async {
    List<Map<String, dynamic>> movements = [];
    String? movementError;
    if (p.id != null) {
      try {
        movements = await widget.auth.api.getStockMovements(
          productId: p.id,
          limit: 10,
        );
      } catch (error) {
        movementError = '$error';
      }
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          var savingFavorite = false;
          Future<void> toggleFavorite(bool value) async {
            if (p.id == null) {
              _message('Produk ini belum tersinkron dengan server.');
              return;
            }
            setSheetState(() => savingFavorite = true);
            try {
              final details = await widget.auth.api.getProduct(p.id!);
              await widget.auth.api.updateProduct(
                id: p.id!,
                version: details['version'] as int,
                name: details['nama_produk'] as String,
                salePrice: (details['harga_jual'] as num).round(),
                costPrice: (details['harga_modal'] as num).round(),
                unit: details['satuan'] as String,
                kind: details['jenis_barang'] as String,
                lowStockLimit: (details['batas_stok_menipis'] as num)
                    .toDouble(),
                barcode: details['barcode'] as String?,
                favorite: value,
              );
              if (!mounted) return;
              setState(() => p.favorite = value);
              setSheetState(() => savingFavorite = false);
              _message(
                value
                    ? 'Produk dijadikan favorit kasir.'
                    : 'Produk dihapus dari favorit kasir.',
              );
            } catch (error) {
              setSheetState(() => savingFavorite = false);
              _message('Gagal menyimpan favorit: $error');
            }
          }

          return Padding(
            padding: const EdgeInsets.all(24),
            child: SafeArea(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '${money(p.price)} per ${p.unit} · Stok ${p.stock} ${p.unit}',
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: p.favorite,
                      onChanged: savingFavorite
                          ? null
                          : (value) => toggleFavorite(value ?? false),
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text(
                        'Jadikan favorit kasir',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Riwayat pergerakan stok',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    if (movementError != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'Gagal memuat riwayat stok: $movementError',
                          style: const TextStyle(color: Color(0xFFB3261E)),
                        ),
                      )
                    else if (movements.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text('Belum ada pergerakan stok tercatat.'),
                      )
                    else
                      ...movements.map(
                        (movement) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '${movement['tipe'] == 'masuk' ? 'Stok masuk' : 'Stok keluar'} · ${movement['jumlah'] ?? 0} ${p.unit}',
                          ),
                          subtitle: Text(
                            '${movement['tanggal'] ?? 'Tanggal tidak tersedia'} · ${movement['alasan_sumber'] ?? movement['sumber'] ?? 'Perubahan stok'}',
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    _primary('Ubah stok', () {
                      Navigator.pop(sheetContext);
                      _adjustStock(p);
                    }),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(sheetContext);
                        _confirmRemoveProduct(p);
                      },
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Hapus produk dari daftar'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 48),
                        foregroundColor: const Color(0xFFB3261E),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _confirmRemoveProduct(Product product) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hapus produk?'),
        content: Text(
          '${product.name} akan dihilangkan dari daftar kasir dan stok. Riwayat transaksi lama tetap tersimpan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFB3261E),
            ),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (product.id == null) {
      _message('Produk ini belum tersinkron dengan server.');
      return;
    }
    try {
      final details = await widget.auth.api.getProduct(product.id!);
      await widget.auth.api.setProductActive(
        id: product.id!,
        version: details['version'] as int,
        active: false,
      );
      if (!mounted) return;
      setState(() {
        products.removeWhere((item) => item.id == product.id);
        cart.remove(product);
        _operationalDataLoaded = false;
      });
      await _loadOperationalData();
      _message('${product.name} berhasil dihapus dari daftar produk.');
    } catch (error) {
      _message('Gagal menghapus produk: $error');
    }
  }

  void _settings() => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => SettingsPage(
        auth: widget.auth,
        onRestore: () async {
          _operationalDataLoaded = false;
          await _loadOperationalData();
        },
        onLogout: () {
          Navigator.pop(context);
          widget.auth.logout();
        },
      ),
    ),
  );

  void _notifications() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NotificationPage(
          api: widget.auth.api,
          onUnreadCountChanged: (count) {
            if (mounted) setState(() => _unreadNotificationCount = count);
          },
        ),
      ),
    );
  }

  Future<void> _loadUnreadNotificationCount() async {
    if (_notificationCountLoading ||
        widget.auth.status != AuthStatus.signedIn) {
      return;
    }
    _notificationCountLoading = true;
    try {
      final serverNotifications = await widget.auth.api.getNotifications();
      final results = await Future.wait([
        widget.auth.api.getUnreadNotificationCount(),
        widget.auth.api.getProducts(),
      ]);
      final liveAlerts = buildLiveAlerts(
        products: results[1] as List<Map<String, dynamic>>,
        serverNotifications: serverNotifications,
      );
      if (mounted) {
        setState(
          () => _unreadNotificationCount =
              (results[0] as int) + liveAlerts.length,
        );
      }
    } catch (error) {
      if (mounted) _message('Gagal memuat jumlah notifikasi: $error');
    } finally {
      _notificationCountLoading = false;
    }
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

class NotificationPage extends StatefulWidget {
  const NotificationPage({
    super.key,
    required this.api,
    required this.onUnreadCountChanged,
  });

  final ApiClient api;
  final ValueChanged<int> onUnreadCountChanged;

  @override
  State<NotificationPage> createState() => _NotificationPageState();
}

class _NotificationPageState extends State<NotificationPage> {
  bool _loading = true;
  bool _markingAll = false;
  String? _error;
  List<Map<String, dynamic>> _items = [];
  int _unreadCount = 0;
  int _liveAlertCount = 0;

  @override
  void initState() {
    super.initState();
    _loadNotifications();
  }

  Future<void> _loadNotifications() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final serverNotifications = await widget.api.getNotifications();
      final results = await Future.wait([
        widget.api.getUnreadNotificationCount(),
        widget.api.getProducts(),
      ]);
      if (!mounted) return;
      final liveAlerts = buildLiveAlerts(
        products: results[1] as List<Map<String, dynamic>>,
        serverNotifications: serverNotifications,
      );
      setState(() {
        _items = [...liveAlerts, ...serverNotifications];
        _unreadCount = results[0] as int;
        _liveAlertCount = liveAlerts.length;
        _loading = false;
      });
      widget.onUnreadCountChanged(_unreadCount + _liveAlertCount);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Gagal memuat notifikasi: $error';
      });
    }
  }

  Future<void> _markAllRead() async {
    setState(() => _markingAll = true);
    try {
      await widget.api.markAllNotificationsRead();
      if (!mounted) return;
      setState(() {
        _items = _items
            .map(
              (item) => item['_live_alert'] == true
                  ? item
                  : {...item, 'is_read': true},
            )
            .toList();
        _unreadCount = 0;
        _markingAll = false;
      });
      widget.onUnreadCountChanged(_liveAlertCount);
    } catch (error) {
      if (!mounted) return;
      setState(() => _markingAll = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal menandai notifikasi: $error')),
      );
    }
  }

  Future<void> _openNotification(Map<String, dynamic> item) async {
    if (item['_live_alert'] == true) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(item['judul'] as String? ?? 'Peringatan'),
          content: Text(item['pesan'] as String? ?? ''),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Tutup'),
            ),
          ],
        ),
      );
      return;
    }
    final id = item['id'] as String;
    final isRead = item['is_read'] as bool? ?? false;
    try {
      final detail = await widget.api.getNotification(id);
      if (!isRead) {
        await widget.api.markNotificationRead(id);
        if (!mounted) return;
        setState(() {
          final index = _items.indexWhere((row) => row['id'] == id);
          if (index >= 0) _items[index] = {..._items[index], 'is_read': true};
          _unreadCount = (_unreadCount - 1).clamp(0, _unreadCount);
        });
        widget.onUnreadCountChanged(_unreadCount + _liveAlertCount);
      }
      if (!mounted) return;
      final product = detail['produk'] as Map<String, dynamic>?;
      final isDebtNotification = item['tipe'] == 'hutang_jatuh_tempo';
      final debt = detail['hutang'] as Map<String, dynamic>?;
      final stockHistory = detail['riwayat_stok'] as List<dynamic>? ?? [];
      final paymentHistory =
          detail['riwayat_pembayaran'] as List<dynamic>? ?? [];
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            detail['judul'] as String? ??
                (isDebtNotification ? 'Notifikasi utang' : 'Notifikasi stok'),
          ),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(detail['pesan'] as String? ?? ''),
                if (isDebtNotification && debt != null) ...[
                  const SizedBox(height: 12),
                  if (debt['no_utang'] != null)
                    Text('No. utang: ${debt['no_utang']}'),
                  if (debt['customer'] is Map<String, dynamic>)
                    Text(
                      'Pelanggan: ${(debt['customer'] as Map<String, dynamic>)['nama'] ?? item['nama_pelanggan'] ?? 'Pelanggan'}',
                    ),
                  Text(
                    'Sisa utang: Rp${_groupDigits(((debt['sisa'] as num?) ?? (item['sisa'] as num?) ?? 0).round().toString())}',
                  ),
                  if (debt['jatuh_tempo'] != null)
                    Text('Jatuh tempo: ${debt['jatuh_tempo']}'),
                  if (debt['status'] != null) Text('Status: ${debt['status']}'),
                ] else if (product != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    '${product['nama_produk'] ?? item['nama_produk']} · ${product['stok'] ?? item['stok']} ${product['satuan'] ?? item['satuan']}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
                if (paymentHistory.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text(
                    'Riwayat pembayaran terakhir',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  for (final payment in paymentHistory.take(5))
                    Text(
                      '${payment['tanggal_bayar'] ?? '-'} · Rp${_groupDigits(((payment['nominal'] as num?) ?? 0).round().toString())}',
                      style: const TextStyle(color: muted, fontSize: 13),
                    ),
                ],
                if (stockHistory.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text(
                    'Riwayat stok terakhir',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  for (final row in stockHistory.take(5))
                    Text(
                      '${row['tanggal']} · ${row['tipe']} ${row['jumlah']} ${row['satuan'] ?? ''}',
                      style: const TextStyle(color: muted, fontSize: 13),
                    ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Tutup'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal membuka notifikasi: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Notifikasi'),
      actions: [
        if (_unreadCount > 0)
          TextButton(
            onPressed: _markingAll ? null : _markAllRead,
            child: Text(_markingAll ? 'Menyimpan...' : 'Tandai dibaca'),
          ),
      ],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: _loadNotifications,
                    child: const Text('Coba lagi'),
                  ),
                ],
              ),
            ),
          )
        : RefreshIndicator(
            onRefresh: _loadNotifications,
            child: _items.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(24),
                    children: const [
                      SizedBox(height: 100),
                      Icon(Icons.notifications_none, color: muted, size: 42),
                      SizedBox(height: 12),
                      Center(child: Text('Belum ada notifikasi.')),
                    ],
                  )
                : ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                    children: [
                      Text(
                        [
                          if (_liveAlertCount > 0)
                            '$_liveAlertCount peringatan aktif',
                          if (_unreadCount > 0) '$_unreadCount belum dibaca',
                          if (_liveAlertCount == 0 && _unreadCount == 0)
                            'Semua notifikasi sudah dibaca',
                        ].join(' · '),
                        style: const TextStyle(color: muted),
                      ),
                      const SizedBox(height: 12),
                      ..._items.map((item) {
                        final level = item['level'] as String? ?? 'menipis';
                        final isRead = item['is_read'] as bool? ?? false;
                        final isLive = item['_live_alert'] == true;
                        final isDebt =
                            item['tipe'] == 'hutang_jatuh_tempo' ||
                            item['alert_type'] == 'debt_due';
                        final isResolved =
                            item['sudah_teratasi'] as bool? ?? false;
                        final stock = item['stok'] as num?;
                        final unit = item['satuan'] as String? ?? '';
                        final remaining = item['sisa'] as num?;
                        final daysUntilDue =
                            item['hari_menuju_jatuh_tempo'] as num?;
                        return _NotificationTile(
                          icon: isDebt
                              ? Icons.event_busy_outlined
                              : level == 'habis'
                              ? Icons.error_outline
                              : Icons.inventory_2_outlined,
                          iconColor: isDebt || level == 'habis'
                              ? const Color(0xFFB34335)
                              : const Color(0xFFC96A36),
                          title:
                              item['judul'] as String? ??
                              (isDebt ? 'Tagihan jatuh tempo' : 'Stok menipis'),
                          subtitle: item['pesan'] as String? ?? '',
                          detail: [
                            if (stock != null) 'Stok $stock $unit',
                            if (isDebt && remaining != null)
                              'Sisa Rp${_groupDigits(remaining.round().toString())}',
                            if (isDebt && item['jatuh_tempo'] != null)
                              'Jatuh tempo ${item['jatuh_tempo']}',
                            if (isDebt && daysUntilDue != null)
                              daysUntilDue == 0
                                  ? 'Hari ini'
                                  : daysUntilDue < 0
                                  ? 'Terlambat ${-daysUntilDue.toInt()} hari'
                                  : 'Dalam ${daysUntilDue.toInt()} hari',
                            if (isResolved)
                              isDebt ? 'Utang lunas' : 'Stok sudah aman',
                            if (isLive) 'Perlu perhatian',
                            if (!isLive && !isRead) 'Belum dibaca',
                          ].join(' · '),
                          onTap: () => _openNotification(item),
                        );
                      }),
                    ],
                  ),
          ),
  );
}

class _TransactionReceiptDialog extends StatelessWidget {
  const _TransactionReceiptDialog({
    required this.receipt,
    required this.formatMoney,
  });

  final Map<String, dynamic> receipt;
  final String Function(num) formatMoney;

  @override
  Widget build(BuildContext context) {
    final items = receipt['items'] as List<dynamic>? ?? [];
    final customer = receipt['pelanggan'] as Map<String, dynamic>?;
    final store = receipt['toko'] as Map<String, dynamic>?;

    return AlertDialog(
      title: Text(receipt['no_transaksi'] as String? ?? 'Struk transaksi'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(store?['nama_toko'] as String? ?? ''),
              Text(store?['alamat'] as String? ?? ''),
              Text(
                '${customer?['nama'] ?? 'Pelanggan umum'} · ${receipt['metode_bayar'] == 'utang' ? 'Utang' : 'Tunai'}',
                style: const TextStyle(color: muted),
              ),
              const Divider(height: 24),
              for (final item in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          '${item['nama_produk']}\n${item['jumlah']} ${item['satuan']} × ${formatMoney((item['harga_satuan'] as num?) ?? 0)}',
                        ),
                      ),
                      Text(formatMoney((item['subtotal'] as num?) ?? 0)),
                    ],
                  ),
                ),
              const Divider(height: 24),
              _row(
                'Total',
                formatMoney((receipt['total'] as num?) ?? 0),
                bold: true,
              ),
              _row(
                'Diterima',
                formatMoney((receipt['uang_diterima'] as num?) ?? 0),
              ),
              _row(
                'Kembalian',
                formatMoney((receipt['kembalian'] as num?) ?? 0),
              ),
              if (receipt['utang_awal'] is num &&
                  (receipt['utang_awal'] as num) > 0)
                _row('Utang', formatMoney(receipt['utang_awal'] as num)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Tutup'),
        ),
      ],
    );
  }

  Widget _row(String title, String value, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: TextStyle(fontWeight: bold ? FontWeight.bold : null),
        ),
        Text(
          value,
          style: TextStyle(fontWeight: bold ? FontWeight.bold : null),
        ),
      ],
    ),
  );
}

class TransactionHistoryPage extends StatefulWidget {
  const TransactionHistoryPage({
    super.key,
    required this.api,
    required this.formatMoney,
    this.initialTransactionId,
  });

  final ApiClient api;
  final String Function(num) formatMoney;
  final String? initialTransactionId;

  @override
  State<TransactionHistoryPage> createState() => _TransactionHistoryPageState();
}

class _TransactionHistoryPageState extends State<TransactionHistoryPage> {
  static const _pageSize = 100;
  final _query = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  String _method = 'semua';
  int _page = 1;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _initialDetailOpened = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _load({bool append = false}) async {
    if (append) {
      setState(() => _loadingMore = true);
    } else {
      setState(() {
        _loading = true;
        _error = null;
        _page = 1;
      });
    }
    try {
      final page = append ? _page + 1 : 1;
      final rows = await widget.api.getTransactions(
        query: _query.text,
        method: _method,
        page: page,
        limit: _pageSize,
      );
      if (!mounted) return;
      setState(() {
        _items = append ? [..._items, ...rows] : rows;
        _page = page;
        _hasMore = rows.length == _pageSize;
        _loading = false;
        _loadingMore = false;
      });
      final initialId = widget.initialTransactionId;
      if (!append && initialId != null && !_initialDetailOpened) {
        _initialDetailOpened = true;
        await _showTransaction(initialId);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = 'Gagal memuat riwayat transaksi: $error';
      });
    }
  }

  Future<void> _showTransaction(String id) async {
    try {
      final receipt = await widget.api.getTransaction(id);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => _TransactionReceiptDialog(
          receipt: receipt,
          formatMoney: widget.formatMoney,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal memuat detail transaksi: $error')),
      );
    }
  }

  String _dateTime(String? value) {
    final date = DateTime.tryParse(value ?? '');
    if (date == null) return '-';
    final local = date.toLocal();
    return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')} ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Riwayat transaksi')),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
          child: TextField(
            controller: _query,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _load(),
            decoration: InputDecoration(
              labelText: 'Cari transaksi',
              hintText: 'Nomor transaksi / pelanggan',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                tooltip: 'Cari',
                onPressed: () => _load(),
                icon: const Icon(Icons.arrow_forward),
              ),
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'semua', label: Text('Semua')),
              ButtonSegment(value: 'tunai', label: Text('Tunai')),
              ButtonSegment(value: 'utang', label: Text('Utang')),
            ],
            selected: {_method},
            onSelectionChanged: (selection) {
              if (selection.isEmpty) return;
              setState(() => _method = selection.first);
              _load();
            },
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: _load,
                          child: const Text('Coba lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    children: [
                      if (_items.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 42),
                          child: Center(
                            child: Text('Tidak ada transaksi yang cocok.'),
                          ),
                        ),
                      ..._items.map((item) {
                        final customer =
                            item['pelanggan'] as Map<String, dynamic>?;
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          onTap: () => _showTransaction(item['id'] as String),
                          title: Text(
                            '#${item['no_transaksi']}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '${customer?['nama'] ?? 'Pelanggan umum'} · ${_dateTime(item['created_at'] as String?)} · ${item['jumlah_jenis_produk'] ?? 0} jenis produk',
                          ),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                widget.formatMoney(
                                  (item['total'] as num?) ?? 0,
                                ),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                item['metode_bayar'] == 'utang'
                                    ? 'Utang'
                                    : 'Tunai',
                                style: const TextStyle(
                                  color: muted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                      if (_hasMore)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: OutlinedButton(
                            onPressed: _loadingMore
                                ? null
                                : () => _load(append: true),
                            child: Text(
                              _loadingMore ? 'Memuat...' : 'Muat lebih banyak',
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    ),
  );
}

class NotificationSettingsPage extends StatefulWidget {
  const NotificationSettingsPage({super.key, required this.api});

  final ApiClient api;

  @override
  State<NotificationSettingsPage> createState() =>
      _NotificationSettingsPageState();
}

class _NotificationSettingsPageState extends State<NotificationSettingsPage> {
  static const _storageKey = 'kulakan_notification_settings_v1';
  static const _storage = FlutterSecureStorage();

  bool _deviceNotifications = true;
  bool _debtRemindersEnabled = true;
  int _daysBeforeDue = 3;
  bool _lowStock = true;
  bool _dailySales = false;
  bool _loading = true;
  bool _saving = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    try {
      final results = await Future.wait([
        _storage.read(key: _storageKey),
        widget.api.getNotificationSettings(),
      ]);
      final saved = results[0] as String?;
      final serverSettings = results[1] as Map<String, dynamic>;
      final debtRemindersEnabled = serverSettings['hutang_aktif'];
      final daysBeforeDue = serverSettings['hutang_hari_sebelum'];
      if (debtRemindersEnabled is! bool ||
          daysBeforeDue is! num ||
          daysBeforeDue < 0 ||
          daysBeforeDue > 30 ||
          daysBeforeDue % 1 != 0) {
        throw const FormatException(
          'Respons pengaturan pengingat utang dari API tidak valid.',
        );
      }
      var deviceNotifications = _deviceNotifications;
      var lowStock = _lowStock;
      var dailySales = _dailySales;
      if (saved != null) {
        final values = jsonDecode(saved) as Map<String, dynamic>;
        deviceNotifications = values['device'] as bool? ?? true;
        lowStock = values['lowStock'] as bool? ?? true;
        dailySales = values['dailySales'] as bool? ?? false;
      }
      if (!mounted) return;
      setState(() {
        _deviceNotifications = deviceNotifications;
        _debtRemindersEnabled = debtRemindersEnabled;
        _daysBeforeDue = daysBeforeDue.toInt();
        _lowStock = lowStock;
        _dailySales = dailySales;
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = 'Gagal memuat pengaturan notifikasi: $error';
        });
      }
    }
  }

  Future<void> _saveSettings() async {
    setState(() => _saving = true);
    var serverSettingsSaved = false;
    try {
      await widget.api.updateNotificationSettings(
        debtRemindersEnabled: _debtRemindersEnabled,
        daysBeforeDue: _daysBeforeDue,
      );
      serverSettingsSaved = true;
      await _storage.write(
        key: _storageKey,
        value: jsonEncode({
          'device': _deviceNotifications,
          'lowStock': _lowStock,
          'dailySales': _dailySales,
        }),
      );
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pengaturan notifikasi berhasil disimpan.'),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            serverSettingsSaved
                ? 'Pengaturan API tersimpan, tetapi pengaturan perangkat gagal disimpan: $error'
                : 'Gagal menyimpan pengaturan notifikasi ke API: $error',
          ),
        ),
      );
    }
  }

  Widget _settingRow({
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: const TextStyle(color: muted, fontSize: 12),
              ),
            ],
          ),
        ),
        Switch(value: value, activeTrackColor: ink, onChanged: onChanged),
      ],
    ),
  );

  Widget _settingsGroup(List<Widget> children) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: line),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      children: [
        for (var index = 0; index < children.length; index++) ...[
          if (index > 0) const Divider(height: 1, indent: 14, endIndent: 14),
          children[index],
        ],
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Pengaturan notifikasi'),
          Text(
            'Atur pengingat dan aktivitas toko',
            style: TextStyle(fontSize: 12, color: muted),
          ),
        ],
      ),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _loadError != null
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_loadError!, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () {
                      setState(() {
                        _loading = true;
                        _loadError = null;
                      });
                      _loadSettings();
                    },
                    child: const Text('Coba lagi'),
                  ),
                ],
              ),
            ),
          )
        : ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            children: [
              const Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: Text(
                  'PENGATURAN / 16 · NOTIFIKASI',
                  style: TextStyle(
                    color: muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                decoration: BoxDecoration(
                  color: soft,
                  border: Border.all(color: line),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: _settingRow(
                  title: 'Notifikasi perangkat',
                  subtitle:
                      'Tampilkan pemberitahuan dari Kulakan di perangkat ini.',
                  value: _deviceNotifications,
                  onChanged: (value) =>
                      setState(() => _deviceNotifications = value),
                ),
              ),
              const SizedBox(height: 16),
              const Text('Pengingat utang', style: TextStyle(fontSize: 18)),
              const SizedBox(height: 8),
              _settingsGroup([
                _settingRow(
                  title: 'Pengingat utang jatuh tempo',
                  subtitle: 'Termasuk sebelum jatuh tempo, hari H, dan setelah terlambat.',
                  value: _debtRemindersEnabled,
                  onChanged: (value) =>
                      setState(() => _debtRemindersEnabled = value),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                  child: DropdownButtonFormField<int>(
                    initialValue: _daysBeforeDue,
                    decoration: const InputDecoration(
                      labelText: 'Ingatkan sebelum jatuh tempo',
                      helperText: '0 = hanya hari jatuh tempo.',
                      border: OutlineInputBorder(),
                    ),
                    items: List.generate(
                      31,
                      (days) => DropdownMenuItem(
                        value: days,
                        child: Text(
                          days == 0 ? 'Hari jatuh tempo saja' : '$days hari',
                        ),
                      ),
                    ),
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _daysBeforeDue = value);
                      }
                    },
                  ),
                ),
              ]),
              const SizedBox(height: 16),
              const Text('Aktivitas toko', style: TextStyle(fontSize: 18)),
              const SizedBox(height: 8),
              _settingsGroup([
                _settingRow(
                  title: 'Stok menipis',
                  subtitle: 'Beri tahu saat stok mencapai batas minimum.',
                  value: _lowStock,
                  onChanged: (value) => setState(() => _lowStock = value),
                ),
                _settingRow(
                  title: 'Ringkasan penjualan',
                  subtitle: 'Terima ringkasan penjualan setiap hari.',
                  value: _dailySales,
                  onChanged: (value) => setState(() => _dailySales = value),
                ),
              ]),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: soft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.notifications_none, size: 18, color: muted),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Pengingat ini hanya untuk kamu. Pesan WhatsApp ke pelanggan tetap perlu dikonfirmasi sebelum dikirim.',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 48,
                child: FilledButton(
                  onPressed: _saving ? null : _saveSettings,
                  style: FilledButton.styleFrom(
                    backgroundColor: ink,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(7),
                    ),
                  ),
                  child: Text(
                    _saving ? 'Menyimpan...' : 'Simpan perubahan',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
  );
}

class StockMovementPage extends StatefulWidget {
  const StockMovementPage({
    super.key,
    required this.api,
    required this.products,
    required this.formatMoney,
    this.initialProduct,
  });

  final ApiClient api;
  final List<Product> products;
  final String Function(num) formatMoney;
  final Product? initialProduct;

  @override
  State<StockMovementPage> createState() => _StockMovementPageState();
}

class _StockMovementPageState extends State<StockMovementPage> {
  late Product _selected;
  final _quantity = TextEditingController(text: '10');
  final _reason = TextEditingController();
  bool _isIn = true;
  bool _saving = false;
  bool _savingFavorite = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialProduct ?? widget.products.first;
  }

  @override
  void dispose() {
    _quantity.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _toggleFavorite(bool value) async {
    if (_selected.id == null) {
      setState(() => _error = 'Produk ini belum tersinkron dengan server.');
      return;
    }
    setState(() {
      _savingFavorite = true;
      _error = null;
    });
    try {
      final details = await widget.api.getProduct(_selected.id!);
      await widget.api.updateProduct(
        id: _selected.id!,
        version: details['version'] as int,
        name: details['nama_produk'] as String,
        salePrice: (details['harga_jual'] as num).round(),
        costPrice: (details['harga_modal'] as num).round(),
        unit: details['satuan'] as String,
        kind: details['jenis_barang'] as String,
        lowStockLimit: (details['batas_stok_menipis'] as num).toDouble(),
        barcode: details['barcode'] as String?,
        favorite: value,
      );
      if (!mounted) return;
      setState(() => _selected.favorite = value);
    } catch (error) {
      if (mounted) setState(() => _error = 'Gagal menyimpan favorit: $error');
    } finally {
      if (mounted) setState(() => _savingFavorite = false);
    }
  }

  Future<void> _save() async {
    final quantity = double.tryParse(
      _quantity.text.trim().replaceAll(',', '.'),
    );
    if (quantity == null ||
        quantity <= 0 ||
        (!_selected.bulk && quantity % 1 != 0)) {
      setState(() {
        _error = _selected.bulk
            ? 'Masukkan jumlah stok yang valid.'
            : 'Stok kemasan harus berupa bilangan bulat.';
      });
      return;
    }

    if (_selected.id == null) {
      setState(() {
        _error = 'Produk ini belum tersinkron dengan server.';
      });
      return;
    }
    if (!_isIn && quantity > _selected.stock) {
      setState(() => _error = 'Stok tidak cukup untuk dikurangi.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await widget.api.createStockMovement(
        productId: _selected.id!,
        type: _isIn ? 'masuk' : 'keluar',
        quantity: quantity,
        reason: _reason.text.trim().isEmpty
            ? (_isIn ? 'Penambahan stok manual' : 'Pengurangan stok manual')
            : _reason.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(<String, dynamic>{
        'product': _selected,
        'updatedProduct': result['produk'] as Map<String, dynamic>,
        'type': _isIn ? 'masuk' : 'keluar',
      });
    } catch (error) {
      if (mounted) setState(() => _error = 'Gagal mengubah stok: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('Stok masuk & keluar'),
        centerTitle: true,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<Product>(
                initialValue: _selected,
                decoration: const InputDecoration(
                  labelText: 'Produk',
                  border: OutlineInputBorder(),
                ),
                items: widget.products
                    .map((p) => DropdownMenuItem(value: p, child: Text(p.name)))
                    .toList(),
                onChanged: (value) {
                  if (value != null) {
                    setState(() {
                      _selected = value;
                      _error = null;
                    });
                  }
                },
              ),
              const SizedBox(height: 16),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _selected.favorite,
                onChanged: _savingFavorite
                    ? null
                    : (value) => _toggleFavorite(value ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  'Jadikan favorit kasir',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment<bool>(value: true, label: Text('Stok masuk')),
                  ButtonSegment<bool>(value: false, label: Text('Stok keluar')),
                ],
                selected: {_isIn},
                onSelectionChanged: (values) {
                  setState(() {
                    _isIn = values.first;
                    _error = null;
                  });
                },
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _quantity,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: _isIn ? 'Jumlah masuk' : 'Jumlah keluar',
                  hintText: 'Masukkan jumlah',
                  border: const OutlineInputBorder(),
                  suffixText: _selected.unit,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _reason,
                decoration: const InputDecoration(
                  labelText: 'Alasan / sumber',
                  hintText: 'Contoh: Pembelian dari supplier',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: soft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Stok saat ini', style: TextStyle(color: muted)),
                    const SizedBox(height: 4),
                    Text(
                      '${_selected.stock} ${_selected.unit}',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: Color(0xFFB3261E))),
              ],
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(double.infinity, 48),
                  backgroundColor: ink,
                ),
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(_isIn ? 'Simpan stok masuk' : 'Simpan stok keluar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ProductCreatePage extends StatefulWidget {
  const ProductCreatePage({
    super.key,
    required this.api,
    required this.formatMoney,
    required this.scanBarcode,
    this.initialBarcode,
  });

  final ApiClient api;
  final String Function(num) formatMoney;
  final Future<String?> Function() scanBarcode;
  final String? initialBarcode;

  @override
  State<ProductCreatePage> createState() => _ProductCreatePageState();
}

class _ProductCreatePageState extends State<ProductCreatePage> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _salePrice = TextEditingController();
  final _costPrice = TextEditingController();
  final _initialStock = TextEditingController(text: '0');
  final _lowStockLimit = TextEditingController(
    text: defaultLowStockThreshold.toStringAsFixed(0),
  );
  late final TextEditingController _barcode;
  String _kind = 'kemasan';
  String _unit = 'pcs';
  bool _favorite = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _barcode = TextEditingController(text: widget.initialBarcode ?? '');
    _salePrice.addListener(_priceChanged);
    _costPrice.addListener(_priceChanged);
  }

  void _priceChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _salePrice.removeListener(_priceChanged);
    _costPrice.removeListener(_priceChanged);
    _name.dispose();
    _salePrice.dispose();
    _costPrice.dispose();
    _initialStock.dispose();
    _lowStockLimit.dispose();
    _barcode.dispose();
    super.dispose();
  }

  int? _parseMoney(String value) =>
      int.tryParse(value.replaceAll(RegExp(r'\D'), ''));

  double? _parseQuantity(String value) =>
      double.tryParse(value.trim().replaceAll(',', '.'));

  String? _validateMoney(String? value) {
    final amount = _parseMoney(value ?? '');
    if (amount == null) return 'Masukkan harga.';
    if (amount > 1000000000) return 'Harga maksimal Rp1.000.000.000.';
    return null;
  }

  String? _validateQuantity(String? value, {required bool allowDecimal}) {
    final amount = _parseQuantity(value ?? '');
    if (amount == null || amount < 0 || amount > 1000000) {
      return 'Masukkan jumlah antara 0 dan 1.000.000.';
    }
    if (!allowDecimal && amount % 1 != 0) {
      return 'Stok kemasan harus berupa bilangan bulat.';
    }
    return null;
  }

  Future<void> _scan() async {
    final scanned = await widget.scanBarcode();
    if (!mounted || scanned == null) return;
    setState(() => _barcode.text = scanned);
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      final product = await widget.api.createProduct(
        name: _name.text.trim(),
        salePrice: _parseMoney(_salePrice.text)!,
        costPrice: _parseMoney(_costPrice.text)!,
        unit: _unit,
        kind: _kind,
        initialStock: _parseQuantity(_initialStock.text)!,
        barcode: _barcode.text.trim().isEmpty ? null : _barcode.text.trim(),
        lowStockLimit: _parseQuantity(_lowStockLimit.text)!,
        favorite: _favorite,
      );
      if (mounted) Navigator.of(context).pop(product);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal menyimpan produk: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _priceField({
    required TextEditingController controller,
    required String label,
  }) => Expanded(
    child: TextFormField(
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: [_RupiahInputFormatter()],
      validator: _validateMoney,
      decoration: InputDecoration(
        labelText: label,
        prefixText: 'Rp',
        border: const OutlineInputBorder(),
      ),
    ),
  );

  Widget _numberField({
    required TextEditingController controller,
    required String label,
    required String helper,
    required String? Function(String?) validator,
    bool decimal = false,
  }) => TextFormField(
    controller: controller,
    keyboardType: TextInputType.numberWithOptions(decimal: decimal),
    validator: validator,
    decoration: InputDecoration(
      labelText: label,
      helperText: helper,
      border: const OutlineInputBorder(),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(
        tooltip: 'Kembali',
        onPressed: () => Navigator.pop(context),
        icon: const Icon(Icons.arrow_back),
      ),
      title: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Tambah produk'),
          Text(
            'Detail produk baru',
            style: TextStyle(fontSize: 12, color: muted),
          ),
        ],
      ),
    ),
    body: SafeArea(
      top: false,
      child: Column(
        children: [
          Expanded(
            child: Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(color: line),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          controller: _name,
                          textCapitalization: TextCapitalization.sentences,
                          maxLength: 150,
                          validator: (value) => value?.trim().isNotEmpty == true
                              ? null
                              : 'Nama produk wajib diisi.',
                          decoration: const InputDecoration(
                            labelText: 'Nama produk',
                            border: OutlineInputBorder(),
                            counterText: '',
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            _priceField(
                              controller: _salePrice,
                              label: 'Harga jual / $_unit',
                            ),
                            const SizedBox(width: 10),
                            _priceField(
                              controller: _costPrice,
                              label: 'Harga modal / $_unit',
                            ),
                          ],
                        ),
                        if (_parseMoney(_salePrice.text) != null &&
                            _parseMoney(_costPrice.text) != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Selisih ${widget.formatMoney(_parseMoney(_salePrice.text)! - _parseMoney(_costPrice.text)!)} per $_unit untuk perhitungan laba sederhana.',
                            style: const TextStyle(color: muted, fontSize: 11),
                          ),
                        ],
                        const SizedBox(height: 16),
                        DropdownButtonFormField<String>(
                          initialValue: _kind,
                          decoration: const InputDecoration(
                            labelText: 'Jenis barang',
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'kemasan',
                              child: Text('Kemasan'),
                            ),
                            DropdownMenuItem(
                              value: 'curah',
                              child: Text('Curah'),
                            ),
                          ],
                          onChanged: (value) {
                            if (value == null) return;
                            setState(() {
                              _kind = value;
                              _unit = value == 'curah' ? 'kg' : 'pcs';
                            });
                          },
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          key: ValueKey(_kind),
                          initialValue: _unit,
                          decoration: const InputDecoration(
                            labelText: 'Satuan',
                            border: OutlineInputBorder(),
                          ),
                          items:
                              (_kind == 'curah'
                                      ? const ['kg', 'liter']
                                      : const [
                                          'pcs',
                                          'botol',
                                          'bungkus',
                                          'kotak',
                                        ])
                                  .map(
                                    (unit) => DropdownMenuItem(
                                      value: unit,
                                      child: Text(unit),
                                    ),
                                  )
                                  .toList(),
                          onChanged: (value) {
                            if (value != null) setState(() => _unit = value);
                          },
                        ),
                        const SizedBox(height: 12),
                        _numberField(
                          controller: _lowStockLimit,
                          label: 'Batas stok menipis',
                          helper: 'Stok akan ditandai menipis saat mencapai batas ini.',
                          validator: (value) {
                            final amount = _parseQuantity(value ?? '');
                            if (amount == null ||
                                amount < 0 ||
                                amount > 1000000) {
                              return 'Masukkan batas stok yang valid.';
                            }
                            if (_kind == 'kemasan' && amount % 1 != 0) {
                              return 'Batas stok kemasan harus bilangan bulat.';
                            }
                            return null;
                          },
                          decimal: _kind == 'curah',
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _barcode,
                          maxLength: 64,
                          validator: (value) {
                            final code = value?.trim() ?? '';
                            if (code.isEmpty) return null;
                            if (!RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(code)) {
                              return 'Gunakan huruf, angka, titik, tanda hubung, atau garis bawah.';
                            }
                            return null;
                          },
                          decoration: InputDecoration(
                            labelText: 'Barcode (opsional)',
                            counterText: '',
                            border: const OutlineInputBorder(),
                            suffixIcon: IconButton(
                              tooltip: 'Pindai barcode',
                              onPressed: _scan,
                              icon: const Icon(Icons.qr_code_scanner),
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            Checkbox(
                              value: _favorite,
                              onChanged: (value) =>
                                  setState(() => _favorite = value ?? false),
                            ),
                            const Expanded(
                              child: Text(
                                'Jadikan favorit kasir',
                                style: TextStyle(fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                        _numberField(
                          controller: _initialStock,
                          label: 'Stok awal ($_unit)',
                          helper:
                              'Jumlah stok saat produk pertama kali dibuat.',
                          validator: (value) => _validateQuantity(
                            value,
                            allowDecimal: _kind == 'curah',
                          ),
                          decimal: _kind == 'curah',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: soft,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline, size: 18, color: muted),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Stok awal dicatat saat produk dibuat. Perubahan berikutnya sebaiknya melalui catatan stok masuk / keluar agar riwayat tetap akurat.',
                            style: TextStyle(color: muted, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: SizedBox(
              width: double.infinity,
              height: 50,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: ink,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(7),
                  ),
                ),
                child: Text(_saving ? 'Menyimpan...' : 'Simpan produk'),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    this.detail,
    this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final String? detail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      color: soft,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Icon(icon, color: iconColor),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(subtitle, style: const TextStyle(color: muted)),
                    if (detail != null && detail!.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        detail!,
                        style: const TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (onTap != null)
                const Padding(
                  padding: EdgeInsets.only(left: 8, top: 10),
                  child: Icon(Icons.chevron_right, color: muted),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class BarcodeScannerPage extends StatefulWidget {
  const BarcodeScannerPage({super.key});

  @override
  State<BarcodeScannerPage> createState() => _BarcodeScannerPageState();
}

class _BarcodeScannerPageState extends State<BarcodeScannerPage> {
  bool _didScan = false;
  late final MobileScannerController _scannerController =
      MobileScannerController(
        formats: const [
          BarcodeFormat.ean13,
          BarcodeFormat.ean8,
          BarcodeFormat.upcA,
          BarcodeFormat.upcE,
          BarcodeFormat.code128,
          BarcodeFormat.code39,
          BarcodeFormat.itf,
        ],
      );

  @override
  void dispose() {
    _scannerController.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_didScan) return;
    final code = capture.barcodes
        .map((barcode) => barcode.rawValue)
        .whereType<String>()
        .firstWhere((value) => value.isNotEmpty, orElse: () => '');
    if (code.isEmpty) return;
    _didScan = true;
    Navigator.of(context).pop(code);
  }

  Future<void> _enterManually() async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Masukkan barcode'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Nomor barcode',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Cari'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (code != null && code.trim().isNotEmpty && mounted) {
      Navigator.of(context).pop(code.trim());
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Pindai barcode')),
    body: Column(
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              MobileScanner(
                controller: _scannerController,
                onDetect: _onDetect,
              ),
              Center(
                child: Container(
                  width: 280,
                  height: 180,
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.white, width: 3),
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            children: [
              const Text(
                'Arahkan kamera ke barcode produk.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _enterManually,
                  icon: const Icon(Icons.keyboard_alt_outlined),
                  label: const Text('Masukkan kode manual'),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class InfoBox extends StatelessWidget {
  const InfoBox({super.key, required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: soft,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: const TextStyle(height: 1.35))),
      ],
    ),
  );
}

class QuantityEditPage extends StatefulWidget {
  const QuantityEditPage({
    super.key,
    required this.name,
    required this.unit,
    required this.current,
    required this.stock,
    required this.bulk,
  });

  final String name;
  final String unit;
  final double current;
  final double stock;
  final bool bulk;

  @override
  State<QuantityEditPage> createState() => _QuantityEditPageState();
}

class _QuantityEditPageState extends State<QuantityEditPage> {
  late final TextEditingController quantity;
  String? errorText;

  @override
  void initState() {
    super.initState();
    quantity = TextEditingController(
      text: widget.current.toString().replaceAll('.', ','),
    );
  }

  @override
  void dispose() {
    quantity.dispose();
    super.dispose();
  }

  void _submit() {
    final value = double.tryParse(quantity.text.trim().replaceAll(',', '.'));
    if (value == null ||
        value < 0 ||
        (!widget.bulk && value % 1 != 0) ||
        (value * 1000).roundToDouble() != value * 1000) {
      setState(
        () => errorText = widget.bulk
            ? 'Masukkan jumlah valid, maksimal 3 angka desimal.'
            : 'Jumlah produk kemasan harus bilangan bulat.',
      );
      return;
    }
    if (value > widget.stock) {
      setState(() => errorText = 'Jumlah melebihi stok ${widget.name}.');
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(
        onPressed: () => Navigator.of(context).pop(),
        icon: const Icon(Icons.arrow_back),
      ),
      title: const Text('Ubah jumlah'),
    ),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(widget.name, style: const TextStyle(fontSize: 20)),
        const SizedBox(height: 8),
        Text('Stok tersedia: ${widget.stock} ${widget.unit}'),
        const SizedBox(height: 20),
        TextField(
          controller: quantity,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
          ],
          decoration: InputDecoration(
            labelText: 'Jumlah (${widget.unit})',
            hintText: widget.bulk ? 'Contoh: 0,25 atau 0,5' : 'Masukkan jumlah',
            helperText: widget.bulk
                ? 'Gunakan koma untuk pecahan, misalnya 0,5.'
                : 'Masukkan jumlah bilangan bulat.',
            errorText: errorText,
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(onPressed: _submit, child: const Text('Simpan jumlah')),
      ],
    ),
  );
}

class DebtDetailPage extends StatelessWidget {
  const DebtDetailPage({
    super.key,
    required this.debt,
    required this.details,
    required this.payments,
    required this.formatMoney,
    required this.onInstallment,
  });

  final Debt debt;
  final Map<String, dynamic> details;
  final List<Map<String, dynamic>> payments;
  final String Function(num) formatMoney;
  final VoidCallback onInstallment;

  @override
  Widget build(BuildContext context) {
    final remaining = (details['sisa'] as num?)?.toInt() ?? debt.balance;
    final nominal = (details['nominal'] as num?)?.toInt() ?? 0;
    final paid = (details['paid_total'] as num?)?.toInt() ?? 0;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('Detail pelanggan'),
        centerTitle: true,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              debt.name,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(debt.phone, style: const TextStyle(color: muted)),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: soft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Sisa utang', style: TextStyle(color: muted)),
                  const SizedBox(height: 4),
                  Text(
                    formatMoney(remaining),
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: Text('Total\n${formatMoney(nominal)}')),
                      Expanded(
                        child: Text('Sudah dibayar\n${formatMoney(paid)}'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Jatuh tempo ${details['jatuh_tempo'] ?? debt.due}',
                    style: const TextStyle(color: muted),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: remaining > 0
                  ? () {
                      Navigator.of(context).pop();
                      onInstallment();
                    }
                  : null,
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 48),
                backgroundColor: ink,
              ),
              child: const Text('Catat cicilan'),
            ),
            const SizedBox(height: 20),
            const Text(
              'Riwayat cicilan & pelunasan',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (payments.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('Belum ada pembayaran tercatat.'),
              )
            else
              ...payments.map(
                (payment) => Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    title: Text(
                      formatMoney((payment['nominal'] as num?) ?? 0),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      '${payment['tanggal_bayar'] ?? 'Tanggal tidak tersedia'} · ${payment['sumber'] ?? 'pembayaran'}',
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class InstallmentPaymentPage extends StatefulWidget {
  const InstallmentPaymentPage({
    super.key,
    required this.customerName,
    required this.remaining,
  });

  final String customerName;
  final int remaining;

  @override
  State<InstallmentPaymentPage> createState() => _InstallmentPaymentPageState();
}

class _InstallmentPaymentPageState extends State<InstallmentPaymentPage> {
  final amount = TextEditingController();
  String? errorText;

  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  void _submit() {
    final nominal = int.tryParse(amount.text.replaceAll(RegExp(r'\D'), ''));
    if (nominal == null || nominal < 1) {
      setState(() => errorText = 'Masukkan nominal cicilan yang valid.');
      return;
    }
    if (nominal > widget.remaining) {
      setState(() => errorText = 'Nominal melebihi sisa utang.');
      return;
    }
    Navigator.of(context).pop(nominal);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(
        onPressed: () => Navigator.of(context).pop(),
        icon: const Icon(Icons.arrow_back),
      ),
      title: const Text('Bayar cicilan'),
    ),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(widget.customerName, style: const TextStyle(fontSize: 20)),
        const SizedBox(height: 8),
        Text('Sisa utang ${moneyStatic(widget.remaining)}'),
        const SizedBox(height: 20),
        TextField(
          controller: amount,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [_RupiahInputFormatter()],
          decoration: InputDecoration(
            labelText: 'Jumlah cicilan',
            prefixText: 'Rp',
            border: const OutlineInputBorder(),
            errorText: errorText,
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _submit,
          child: const Text('Lanjutkan pembayaran'),
        ),
      ],
    ),
  );

  String moneyStatic(num value) {
    final digits = value.round().toString();
    final output = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      output.write(digits[i]);
      final remaining = digits.length - i - 1;
      if (remaining > 0 && remaining % 3 == 0) output.write('.');
    }
    return 'Rp$output';
  }
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.auth,
    required this.onLogout,
    required this.onRestore,
  });
  final AuthController auth;
  final VoidCallback onLogout;
  final Future<void> Function() onRestore;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final owner = TextEditingController();
  final phone = TextEditingController();
  final storeName = TextEditingController();
  final address = TextEditingController();
  StoreProfile? profile;
  bool loading = true;
  bool saving = false;
  bool loadingBackups = true;
  bool creatingBackup = false;
  bool restoringBackup = false;
  String? downloadingBackupId;
  Map<String, dynamic>? latestBackup;
  List<Map<String, dynamic>> backups = [];
  String? backupError;

  @override
  void initState() {
    super.initState();
    _loadProfile();
    _loadBackups();
  }

  Future<void> _loadProfile() async {
    try {
      final result = await widget.auth.api.businessMe();
      if (!mounted) return;
      final store = result.store;
      setState(() {
        profile = store;
        owner.text = store?.ownerName ?? '';
        phone.text = store?.phone ?? '';
        storeName.text = store?.storeName ?? '';
        address.text = store?.address ?? '';
        loading = false;
      });
    } catch (error) {
      if (mounted) setState(() => loading = false);
      _showMessage('Gagal memuat pengaturan toko: $error');
    }
  }

  Future<void> _saveProfile() async {
    if (owner.text.trim().isEmpty ||
        phone.text.trim().isEmpty ||
        storeName.text.trim().isEmpty ||
        address.text.trim().isEmpty) {
      _showMessage('Lengkapi nama pemilik, nomor HP, nama toko, dan alamat.');
      return;
    }
    setState(() => saving = true);
    try {
      final updated = await widget.auth.api.saveStoreProfile(
        ownerName: owner.text.trim(),
        phone: phone.text.trim(),
        storeName: storeName.text.trim(),
        address: address.text.trim(),
        version: profile?.version,
      );
      if (!mounted) return;
      setState(() {
        profile = updated;
        widget.auth.store = updated;
        saving = false;
      });
      _showMessage('Pengaturan toko berhasil disimpan ke API.');
    } catch (error) {
      if (mounted) setState(() => saving = false);
      _showMessage('Gagal menyimpan pengaturan toko: $error');
    }
  }

  Future<void> _loadBackups() async {
    try {
      final result = await widget.auth.api.getBackups();
      if (!mounted) return;
      setState(() {
        latestBackup = result['latest'] as Map<String, dynamic>?;
        backups = (result['backups'] as List<dynamic>? ?? [])
            .cast<Map<String, dynamic>>();
        loadingBackups = false;
        backupError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        loadingBackups = false;
        backupError = 'Gagal memuat cadangan dari API: $error';
      });
    }
  }

  Future<void> _createBackup() async {
    setState(() => creatingBackup = true);
    try {
      await widget.auth.api.createBackup();
      if (!mounted) return;
      setState(() => creatingBackup = false);
      await _loadBackups();
      _showMessage('Cadangan berhasil dibuat di server.');
    } catch (error) {
      if (mounted) setState(() => creatingBackup = false);
      _showMessage('Gagal membuat cadangan: $error');
    }
  }

  Future<void> _downloadBackup(Map<String, dynamic> backup) async {
    final backupId = backup['id'] as String?;
    if (backupId == null || backupId.isEmpty) {
      _showMessage('ID cadangan tidak tersedia.');
      return;
    }
    setState(() => downloadingBackupId = backupId);
    try {
      final bytes = await widget.auth.api.downloadBackup(backupId);
      if (!mounted) return;
      final savedPath = await FileSaver.instance.saveAs(
        name: 'kulakan-backup-$backupId',
        bytes: bytes,
        fileExtension: 'json',
        mimeType: MimeType.custom,
        customMimeType: 'application/json',
        dialogTitle: 'Simpan cadangan Kulakan',
      );
      if (!mounted) return;
      if (savedPath != null) _showMessage('Cadangan berhasil diunduh.');
    } catch (error) {
      if (mounted) _showMessage('Gagal mengunduh cadangan: $error');
    } finally {
      if (mounted) setState(() => downloadingBackupId = null);
    }
  }

  Future<void> _restoreFromBackup() async {
    if (backups.isEmpty) {
      _showMessage('Belum ada cadangan yang bisa dipulihkan.');
      return;
    }
    final selected = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(16),
          children: [
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'Pilih cadangan',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
            ),
            ...backups.map(
              (backup) => ListTile(
                leading: const Icon(Icons.cloud_outlined),
                title: Text(_backupDate(backup['created_at'] as String?)),
                subtitle: Text(
                  'Revisi data ${backup['data_revision'] ?? '-'} · ${backup['status'] ?? ''}',
                ),
                trailing: downloadingBackupId == backup['id']
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : IconButton(
                        tooltip: 'Unduh cadangan',
                        onPressed: downloadingBackupId != null
                            ? null
                            : () => _downloadBackup(backup),
                        icon: const Icon(Icons.download_outlined),
                      ),
                onTap: () => Navigator.pop(context, backup),
              ),
            ),
          ],
        ),
      ),
    );
    if (selected == null || !mounted) return;

    setState(() => restoringBackup = true);
    try {
      final preview = await widget.auth.api.previewRestore(
        selected['id'] as String,
      );
      if (!mounted) return;
      setState(() => restoringBackup = false);
      final summary = preview['summary'];
      final warnings = preview['warnings'] as List<dynamic>? ?? [];
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Pulihkan cadangan?'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Data toko di server akan diganti dengan isi cadangan ini. Tindakan ini berlaku untuk semua perangkat.',
                ),
                const SizedBox(height: 12),
                if (summary != null) Text(jsonEncode(summary)),
                for (final warning in warnings)
                  Text(
                    warning.toString(),
                    style: const TextStyle(color: Colors.deepOrange),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFB3261E),
              ),
              child: const Text('Pulihkan data'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;

      setState(() => restoringBackup = true);
      await widget.auth.api.commitRestore(
        backupId: selected['id'] as String,
        restoreRequestId: preview['restore_request_id'] as String,
        confirmationToken: preview['confirmation_token'] as String,
        expectedRevision: (preview['expected_revision'] as num).toInt(),
      );
      if (!mounted) return;
      setState(() => restoringBackup = false);
      await widget.onRestore();
      _showMessage('Data toko berhasil dipulihkan dari server.');
    } catch (error) {
      if (mounted) {
        setState(() => restoringBackup = false);
        _showMessage('Gagal memulihkan data: $error');
      }
    }
  }

  String _backupDate(String? value) {
    final date = DateTime.tryParse(value ?? '');
    if (date == null) return 'Tanggal tidak tersedia';
    final local = date.toLocal();
    return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year} · ${local.hour.toString().padLeft(2, '0')}.${local.minute.toString().padLeft(2, '0')}';
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    owner.dispose();
    phone.dispose();
    storeName.dispose();
    address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Pengaturan toko')),
    body: loading
        ? const Center(child: CircularProgressIndicator())
        : ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                'Kelola identitas, akun, dan cadangan',
                style: TextStyle(color: muted),
              ),
              const SizedBox(height: 20),
              Card(
                margin: EdgeInsets.zero,
                elevation: 0,
                color: soft,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: const BorderSide(color: line),
                ),
                child: ListTile(
                  leading: const Icon(Icons.notifications_none, color: ink),
                  title: const Text('Pengaturan notifikasi'),
                  subtitle: const Text('Atur pengingat dan aktivitas toko'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          NotificationSettingsPage(api: widget.auth.api),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              const Text('Identitas toko', style: TextStyle(fontSize: 20)),
              const SizedBox(height: 12),
              TextField(
                controller: owner,
                decoration: const InputDecoration(
                  labelText: 'Nama pemilik',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Nomor HP',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: storeName,
                decoration: const InputDecoration(
                  labelText: 'Nama toko',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: address,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Alamat pada struk',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: saving ? null : _saveProfile,
                child: Text(saving ? 'Menyimpan...' : 'Simpan pengaturan toko'),
              ),
              const SizedBox(height: 20),
              const Text('Akun pemilik', style: TextStyle(fontSize: 20)),
              ListTile(
                title: const Text('Akun Google'),
                subtitle: Text(
                  widget.auth.user?.email ?? 'Email tidak tersedia',
                ),
              ),
              const ListTile(
                title: Text('Ubah kata sandi'),
                subtitle: Text(
                  'Belum didukung API autentikasi untuk akun Google.',
                ),
                enabled: false,
              ),
              const SizedBox(height: 18),
              const Text('Cadangan data', style: TextStyle(fontSize: 20)),
              const SizedBox(height: 10),
              Card(
                color: soft,
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        backupError ??
                            (loadingBackups
                                ? 'Memuat cadangan dari server...'
                                : latestBackup == null
                                ? 'Belum ada cadangan data.'
                                : 'Cadangan terakhir · ${_backupDate(latestBackup!['created_at'] as String?)}'),
                      ),
                      if (latestBackup != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            '${backups.length} cadangan tersedia · revisi data ${latestBackup!['data_revision'] ?? '-'}',
                            style: const TextStyle(color: muted),
                          ),
                        ),
                      if (backupError != null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () {
                              setState(() {
                                loadingBackups = true;
                                backupError = null;
                              });
                              _loadBackups();
                            },
                            child: const Text('Coba muat ulang'),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: creatingBackup || loadingBackups
                      ? null
                      : _createBackup,
                  child: Text(
                    creatingBackup
                        ? 'Membuat cadangan...'
                        : 'Cadangkan data sekarang',
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: backups.isEmpty || restoringBackup
                      ? null
                      : _restoreFromBackup,
                  child: Text(
                    restoringBackup
                        ? 'Memulihkan data...'
                        : 'Pulihkan dari cadangan',
                  ),
                ),
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: widget.onLogout,
                child: const Text('Keluar dari akun'),
              ),
              const Center(
                child: Text(
                  'KULAKAN · Versi 1.0',
                  style: TextStyle(color: muted),
                ),
              ),
            ],
          ),
  );
}
