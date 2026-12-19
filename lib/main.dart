import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show FilteringTextInputFormatter, TextInputFormatter;
import 'package:mobile_scanner/mobile_scanner.dart';

import 'auth/auth_controller.dart';
import 'auth/models.dart';
import 'widgets/google_button.dart';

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
    this.min = 5,
  });
  final String? id;
  String? barcode;
  final String name;
  final int price;
  final int costPrice;
  final String unit;
  double stock;
  final bool favorite;
  final bool bulk;
  final double min;
}

class Debt {
  Debt(this.name, this.phone, this.balance, this.due, {this.id});
  final String? id;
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
    if (shouldLoadData) _loadOperationalData();
  }

  bool _operationalDataLoaded = false;
  bool _operationalDataLoading = false;
  Map<String, dynamic> _dashboardData = {};
  Map<String, dynamic> _dailyReport = {};
  Map<String, dynamic> _monthlyReport = {};
  Map<String, dynamic> _salesTrend = {};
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
  final products = <Product>[
    Product('Beras medium', 14000, 'kg', 18, favorite: true, bulk: true),
    Product('Gula pasir', 15000, 'kg', 10, favorite: true, bulk: true),
    Product('Minyak goreng', 18000, 'botol', 3, min: 5),
    Product('Mi instan', 3500, 'bungkus', 8, min: 10),
    Product('Telur ayam', 28000, 'kg', 12, bulk: true),
    Product('Kopi sachet', 2000, 'sachet', 35),
  ];
  final cart = <Product, double>{};
  final debts = <Debt>[
    Debt('Bu Siti', '0813 1111 2233', 125000, 'Hari ini'),
    Debt('Pak Budi', '0813 2222 3344', 85000, '7 hari lagi'),
    Debt('Bu Rina', '0813 3333 4455', 75000, '4 hari lagi'),
    Debt('Pak Agus', '0813 4444 5566', 40000, '6 hari lagi'),
  ];
  final customers = <Customer>[];
  String? checkoutCustomerId;
  DateTime checkoutDueDate = DateTime.now();
  int transactions = 12;
  int todaySales = 486000;
  int recentTotal = 43000;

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
      ]);
      final dashboard = results[0] as Map<String, dynamic>;
      final productRows = results[1] as List<Map<String, dynamic>>;
      final debtRows = results[2] as List<Map<String, dynamic>>;
      final customerRows = results[3] as List<Map<String, dynamic>>;
      if (!mounted) return;
      setState(() {
        _dashboardData = dashboard;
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
        _dailyReport = results[0] as Map<String, dynamic>;
        _monthlyReport = results[1] as Map<String, dynamic>;
        _salesTrend = results[2] as Map<String, dynamic>;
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
    final quantity = await Navigator.of(context).push<double>(
      MaterialPageRoute<double>(
        builder: (_) => QuantityEditPage(
          name: product.name,
          unit: product.unit,
          current: cart[product] ?? 0,
          stock: product.stock,
          bulk: product.bulk,
        ),
      ),
    );
    if (quantity == null || !mounted) return;
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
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
      const InfoBox(
        icon: Icons.warning_amber_outlined,
        text: '2 produk menipis · Minyak goreng dan Mi instan. Periksa stok sebelum belanja.',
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
        () => _message('Riwayat transaksi toko'),
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text(
          '#TRX-241026-012',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: const Text('09.41 · 2 jenis produk · Tunai'),
        trailing: Text(
          money(recentTotal),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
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
                    () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => _checkout()),
                    ),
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
              Expanded(child: _outline('Masuk / keluar', _adjustStock)),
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
                  trailing: Column(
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
                          color: p.stock <= p.min ? Colors.deepOrange : muted,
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
    trailing: Column(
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
                prefixText: 'Rp',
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
      await widget.auth.api.createTransaction(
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
      setState(() {
        recentTotal = total;
        cart.clear();
        tab = 0;
        _operationalDataLoaded = false;
      });
      Navigator.pop(context);
      await _loadOperationalData();
      _message(
        paymentMethod == 'Tunai'
            ? 'Transaksi berhasil disimpan ke API.'
            : 'Transaksi berhasil dicatat sebagai utang.',
      );
    } catch (error) {
      _message('Transaksi gagal disimpan: $error');
    }
  }

  Widget _header(
    String title,
    String subtitle,
    IconData icon,
    VoidCallback action,
  ) => Container(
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
        IconButton(onPressed: action, icon: Icon(icon)),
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
    final scannedValue = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(builder: (_) => const BarcodeScannerPage()),
    );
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
    final name = TextEditingController();
    final price = TextEditingController();
    final costPrice = TextEditingController();
    final initialStock = TextEditingController(text: '0');
    final barcodeValue = TextEditingController(text: initialBarcode ?? '');
    var kind = 'kemasan';
    var unit = 'pcs';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Tambah produk'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Nama produk'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: kind,
                  decoration: const InputDecoration(labelText: 'Jenis barang'),
                  items: const [
                    DropdownMenuItem(value: 'kemasan', child: Text('Kemasan')),
                    DropdownMenuItem(value: 'curah', child: Text('Curah')),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    setDialogState(() {
                      kind = value;
                      unit = value == 'curah' ? 'kg' : 'pcs';
                    });
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: unit,
                  decoration: const InputDecoration(labelText: 'Satuan'),
                  items:
                      (kind == 'curah'
                              ? const ['kg', 'liter']
                              : const ['pcs', 'botol', 'bungkus', 'kotak'])
                          .map(
                            (value) => DropdownMenuItem(
                              value: value,
                              child: Text(value),
                            ),
                          )
                          .toList(),
                  onChanged: (value) {
                    if (value != null) setDialogState(() => unit = value);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: barcodeValue,
                  decoration: const InputDecoration(
                    labelText: 'Barcode (opsional)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: price,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Harga jual per $unit',
                  ),
                ),
                TextField(
                  controller: costPrice,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Harga modal per $unit',
                  ),
                ),
                TextField(
                  controller: initialStock,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(labelText: 'Stok awal ($unit)'),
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
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) {
      name.dispose();
      price.dispose();
      costPrice.dispose();
      initialStock.dispose();
      barcodeValue.dispose();
      return;
    }
    final sale = int.tryParse(price.text);
    final cost = int.tryParse(costPrice.text);
    final stock = double.tryParse(initialStock.text.replaceAll(',', '.'));
    if (name.text.trim().isEmpty ||
        sale == null ||
        cost == null ||
        stock == null ||
        stock < 0 ||
        (kind == 'kemasan' && stock % 1 != 0)) {
      name.dispose();
      price.dispose();
      costPrice.dispose();
      initialStock.dispose();
      barcodeValue.dispose();
      _message(
        kind == 'kemasan'
            ? 'Isi data dengan benar. Stok kemasan harus bilangan bulat.'
            : 'Isi nama, harga, dan stok curah dengan benar.',
      );
      return;
    }
    try {
      final row = await widget.auth.api.createProduct(
        name: name.text.trim(),
        salePrice: sale,
        costPrice: cost,
        unit: unit,
        kind: kind,
        initialStock: stock,
        barcode: barcodeValue.text.trim().isEmpty
            ? null
            : barcodeValue.text.trim(),
      );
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
            bulk: row['jenis_barang'] == 'curah',
            min: (row['batas_stok_menipis'] as num).toDouble(),
          ),
        ),
      );
      _message('Produk berhasil disimpan ke API.');
    } catch (error) {
      _message('Gagal menyimpan produk: $error');
    } finally {
      name.dispose();
      price.dispose();
      costPrice.dispose();
      initialStock.dispose();
      barcodeValue.dispose();
    }
  }

  Future<void> _adjustStock() async {
    if (products.isEmpty) {
      _message('Tambahkan produk terlebih dahulu sebelum mengubah stok.');
      return;
    }
    Product selected = products.first;
    final amount = TextEditingController(text: '10');
    final mode = ValueNotifier<bool>(true);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Stok masuk / keluar'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<Product>(
              value: selected,
              items: products
                  .map(
                    (p) => DropdownMenuItem(
                      value: p,
                      child: Text(p.name + ' (' + p.unit + ')'),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) selected = v;
              },
            ),
            TextField(
              controller: amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Jumlah stok (' + selected.unit + ')',
              ),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: mode,
              builder: (_, v, __) => SwitchListTile(
                title: Text(v ? 'Stok masuk' : 'Stok keluar'),
                value: v,
                onChanged: (x) => mode.value = x,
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
    if (ok != true) {
      amount.dispose();
      mode.dispose();
      return;
    }
    final quantity = double.tryParse(amount.text.trim().replaceAll(',', '.'));
    if (quantity == null ||
        quantity <= 0 ||
        (!selected.bulk && quantity % 1 != 0)) {
      _message(
        selected.bulk
            ? 'Masukkan jumlah stok yang valid.'
            : 'Stok kemasan harus berupa bilangan bulat.',
      );
      amount.dispose();
      mode.dispose();
      return;
    }
    if (selected.id == null) {
      _message('Produk ini belum tersinkron dengan server.');
      amount.dispose();
      mode.dispose();
      return;
    }
    if (!mode.value && quantity > selected.stock) {
      _message('Stok tidak cukup untuk dikurangi.');
      amount.dispose();
      mode.dispose();
      return;
    }
    try {
      final result = await widget.auth.api.createStockMovement(
        productId: selected.id!,
        type: mode.value ? 'masuk' : 'keluar',
        quantity: quantity,
        reason: mode.value
            ? 'Penambahan stok manual'
            : 'Pengurangan stok manual',
      );
      final updatedProduct = result['produk'] as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        selected.stock = (updatedProduct['stok'] as num).toDouble();
        _operationalDataLoaded = false;
      });
      await _loadOperationalData();
      _message(
        mode.value ? 'Stok berhasil ditambahkan.' : 'Stok berhasil dikurangi.',
      );
    } catch (error) {
      _message('Gagal mengubah stok: $error');
    } finally {
      amount.dispose();
      mode.dispose();
    }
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
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.all(24),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                d.name,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(d.phone, style: const TextStyle(color: muted)),
              const SizedBox(height: 16),
              Text('Sisa utang ${money(d.balance)}'),
              const SizedBox(height: 16),
              _primary(
                'Catat cicilan',
                () => Navigator.pop(sheetContext, 'installment'),
              ),
              const SizedBox(height: 10),
              const OutlinedButton(
                onPressed: null,
                child: Text('Pengingat otomatis belum tersedia'),
              ),
            ],
          ),
        ),
      ),
    );
    if (action == 'installment' && mounted) {
      await _addInstallment(d);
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
    final nominal = await Navigator.of(context).push<int>(
      MaterialPageRoute<int>(
        builder: (_) => InstallmentPaymentPage(
          customerName: target.name,
          remaining: target.balance,
        ),
      ),
    );
    if (nominal == null || !mounted) return;
    // Finish the page transition before rebuilding the debt list.
    await Future<void>.delayed(const Duration(milliseconds: 350));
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

  Future<void> _addInstallmentDialogOld([Debt? debt]) async {
    if (debt == null && debts.isEmpty) {
      _message('Belum ada utang pelanggan yang bisa dicatat cicilannya.');
      return;
    }
    final target = debt ?? debts.first;
    final amount = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Cicilan · ${target.name}'),
        content: TextField(
          controller: amount,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Jumlah diterima'),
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
    final nominal = int.tryParse(amount.text.replaceAll(RegExp(r'\D'), ''));
    amount.dispose();
    if (ok != true) return;
    // Let the dialog route finish its reverse transition before refreshing
    // the page tree; otherwise Android can hit an inherited-element assertion.
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (target.id == null || nominal == null || nominal < 1) {
      _message('Masukkan nominal cicilan yang valid.');
      return;
    }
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

  void _productDetails(Product p) => showModalBottomSheet<void>(
    context: context,
    builder: (context) => Padding(
      padding: const EdgeInsets.all(24),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              p.name,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            Text('${money(p.price)} per ${p.unit} · Stok ${p.stock} ${p.unit}'),
            const SizedBox(height: 18),
            _primary('Ubah stok', () {
              Navigator.pop(context);
              _adjustStock();
            }),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(context);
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
        onLogout: () {
          Navigator.pop(context);
          widget.auth.logout();
        },
      ),
    ),
  );
  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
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
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
          ],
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
  const SettingsPage({super.key, required this.auth, required this.onLogout});
  final AuthController auth;
  final VoidCallback onLogout;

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

  @override
  void initState() {
    super.initState();
    _loadProfile();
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
              const Card(
                color: soft,
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Fitur cadangan per toko belum tersedia pada API yang terpasang.',
                      ),
                    ],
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
