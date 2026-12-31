import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';

import 'api.dart';
import 'image_white.dart';
import 'models.dart';
import 'notifications.dart';
import 'printer.dart';
import 'receipt.dart';

void main() => runApp(const PosApp());

const _green = Color(0xFF1B7A43);

String aed(double v) => 'AED ${v.toStringAsFixed(2)}';

void showMsg(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));
}

class PosApp extends StatelessWidget {
  const PosApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Tariq Hussan POS',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: _green),
        useMaterial3: true,
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
        ),
      ),
      home: const RootPage(),
    );
  }
}

class RootPage extends StatefulWidget {
  const RootPage({super.key});
  @override
  State<RootPage> createState() => _RootPageState();
}

class _RootPageState extends State<RootPage> {
  final Api _api = Api();
  String? _token;
  bool _booting = true;
  int _tab = 0;
  List<Product> _products = [];
  List<Sale> _sales = [];
  final Map<int, double> _cart = {};
  bool _loadingProducts = false;
  bool _loadingSales = false;
  String? _offlineMessage;
  String? _salesMessage;

  @override
  void initState() {
    super.initState();
    _api.onUnauthorized = () {
      if (mounted && _token != null) _logout(expired: true);
    };
    _boot();
  }

  Future<void> _boot() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString('pos_token');
    _api.token = _token;
    final cached = prefs.getString('pos_products_cache');
    if (cached != null) {
      try {
        _products = (jsonDecode(cached) as List)
            .map((e) =>
                Product.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      } catch (_) {}
    }
    if (mounted) setState(() => _booting = false);
    if (_token != null) {
      await _loadProducts();
      _loadSales();
    }
  }

  Future<void> _onLoggedIn(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('pos_token', token);
    setState(() {
      _token = token;
      _api.token = token;
    });
    await _loadProducts();
    _loadSales();
  }

  Future<void> _logout({bool expired = false}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('pos_token');
    if (!mounted) return;
    setState(() {
      _token = null;
      _api.token = null;
      _cart.clear();
      _tab = 0;
    });
    if (expired) showMsg(context, 'Login-এর মেয়াদ শেষ, আবার PIN দিন।');
  }

  Future<void> _loadProducts() async {
    setState(() => _loadingProducts = true);
    try {
      final products = await _api.fetchProducts();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('pos_products_cache',
          jsonEncode(products.map((p) => p.toJson()).toList()));
      if (!mounted) return;
      setState(() {
        _products = products;
        _offlineMessage = null;
      });
      ExpiryNotifications.reschedule(products);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _offlineMessage = _products.isEmpty
          ? e.message
          : 'ইন্টারনেট নেই — শেষ save করা তালিকা দেখানো হচ্ছে। '
              'নতুন বিল করতে ইন্টারনেট লাগবে।');
    } finally {
      if (mounted) setState(() => _loadingProducts = false);
    }
  }

  Future<void> _loadSales() async {
    setState(() => _loadingSales = true);
    try {
      final sales = await _api.fetchSales();
      if (!mounted) return;
      setState(() {
        _sales = sales;
        _salesMessage = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _salesMessage = e.message);
    } finally {
      if (mounted) setState(() => _loadingSales = false);
    }
  }

  double qtyOf(int productId) => _cart[productId] ?? 0;

  void setQty(Product p, double qty) {
    setState(() {
      qty = (qty * 1000).round() / 1000;
      if (qty <= 0) {
        _cart.remove(p.id);
      } else {
        _cart[p.id] = qty > p.stock && p.stock > 0 ? p.stock : qty;
      }
    });
  }

  int get _expiryBadge =>
      _products.where((p) => (p.daysToExpiry ?? 9999) <= 30).length;

  @override
  Widget build(BuildContext context) {
    if (_booting) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_token == null) {
      return LoginPage(api: _api, onLoggedIn: _onLoggedIn);
    }
    final pages = [
      BillPage(
        api: _api,
        products: _products,
        cart: _cart,
        qtyOf: qtyOf,
        setQty: setQty,
        loading: _loadingProducts,
        offlineMessage: _offlineMessage,
        onRefresh: _loadProducts,
        onProductSaved: _loadProducts,
        onSaleDone: () {
          setState(_cart.clear);
          _loadProducts();
          _loadSales();
        },
      ),
      ProductsPage(
        api: _api,
        products: _products,
        qtyOf: qtyOf,
        setQty: setQty,
        loading: _loadingProducts,
        offlineMessage: _offlineMessage,
        onRefresh: _loadProducts,
      ),
      ExpiryPage(
        products: _products,
        qtyOf: qtyOf,
        setQty: setQty,
        onRefresh: _loadProducts,
      ),
      SalesPage(
        sales: _sales,
        loading: _loadingSales,
        message: _salesMessage,
        onRefresh: _loadSales,
      ),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tariq Hussan POS'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings, size: 28),
            tooltip: 'Settings',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) =>
                    SettingsPage(api: _api, onLogout: () => _logout()),
              ),
            ),
          ),
        ],
      ),
      body: IndexedStack(index: _tab, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) {
          setState(() => _tab = i);
          if (i == 3) _loadSales();
        },
        destinations: [
          const NavigationDestination(
              icon: Icon(Icons.receipt_long), label: 'বিল'),
          const NavigationDestination(
              icon: Icon(Icons.inventory_2), label: 'Product'),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: _expiryBadge > 0,
              label: Text('$_expiryBadge'),
              child: const Icon(Icons.event_busy),
            ),
            label: 'মেয়াদ',
          ),
          const NavigationDestination(
              icon: Icon(Icons.point_of_sale), label: 'বিক্রি'),
        ],
      ),
    );
  }
}

class LoginPage extends StatefulWidget {
  final Api api;
  final Future<void> Function(String token) onLoggedIn;
  const LoginPage({super.key, required this.api, required this.onLoggedIn});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _pin = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    final pin = _pin.text.trim();
    if (pin.isEmpty) {
      setState(() => _error = 'PIN দিন।');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final token = await widget.api.login(pin);
      await widget.onLoggedIn(token);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.storefront, size: 72, color: _green),
                const SizedBox(height: 12),
                const Text('Tariq Hussan Grocery',
                    style:
                        TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                const Text('POS — PIN দিয়ে ঢুকুন',
                    style: TextStyle(fontSize: 17)),
                const SizedBox(height: 28),
                TextField(
                  controller: _pin,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 26, letterSpacing: 6),
                  decoration: const InputDecoration(labelText: 'PIN'),
                  onSubmitted: (_) => _submit(),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!,
                      style: const TextStyle(color: Colors.red, fontSize: 16)),
                ],
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: _busy
                        ? const CircularProgressIndicator(color: Colors.white)
                        : const Text('ঢুকুন', style: TextStyle(fontSize: 20)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class QtyStepper extends StatelessWidget {
  final Product product;
  final double qty;
  final ValueChanged<double> onChanged;
  final bool big;
  const QtyStepper(
      {super.key,
      required this.product,
      required this.qty,
      required this.onChanged,
      this.big = false});

  Future<void> _editKg(BuildContext context) async {
    final grams = TextEditingController(
        text: qty > 0 ? (qty * 1000).round().toString() : '');
    final result = await showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${product.name} — কত গ্রাম?'),
        content: TextField(
          controller: grams,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
              labelText: 'গ্রাম (যেমন 500 = আধা কেজি)', suffixText: 'গ্রাম'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('বাতিল')),
          FilledButton(
            onPressed: () {
              final g = double.tryParse(grams.text.trim()) ?? 0;
              Navigator.pop(context, g / 1000);
            },
            child: const Text('বসান'),
          ),
        ],
      ),
    );
    if (result != null) onChanged(result);
  }

  @override
  Widget build(BuildContext context) {
    final size = big ? 52.0 : 44.0;
    final step = product.qtyStep;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: size,
          height: size,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor:
                  qty == 0 ? Colors.grey.shade300 : Colors.red.shade600,
              foregroundColor: qty == 0 ? Colors.grey : Colors.white,
              padding: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: qty == 0 ? null : () => onChanged(qty - step),
            child: const Icon(Icons.remove, size: 26),
          ),
        ),
        SizedBox(
          width: 58,
          child: InkWell(
            onTap: product.isKg ? () => _editKg(context) : null,
            child: Text(
                product.isKg ? '${fmtQty(qty)} কেজি' : fmtQty(qty),
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: big ? 20 : 17, fontWeight: FontWeight.bold)),
          ),
        ),
        SizedBox(
          width: size,
          height: size,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _green,
              padding: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => onChanged(qty + step),
            child: const Icon(Icons.add, size: 26),
          ),
        ),
      ],
    );
  }
}

class ProductImage extends StatelessWidget {
  final Product product;
  final double height;
  const ProductImage({super.key, required this.product, this.height = 110});

  @override
  Widget build(BuildContext context) {
    final url = product.imageUrl;
    return Container(
      height: height,
      width: double.infinity,
      color: Colors.white,
      child: url == null || url.isEmpty
          ? const Icon(Icons.image_not_supported_outlined,
              size: 44, color: Colors.grey)
          : Image.network(url,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const Icon(
                  Icons.broken_image_outlined,
                  size: 44,
                  color: Colors.grey)),
    );
  }
}

String expiryText(Product p) {
  final days = p.daysToExpiry;
  if (p.expiryDate == null) return 'মেয়াদ দেওয়া নেই';
  if (days == null) return p.expiryDate!;
  if (days < 0) return 'মেয়াদ শেষ (${p.expiryDate})';
  if (days == 0) return 'আজই মেয়াদ শেষ (${p.expiryDate})';
  return 'মেয়াদ ${p.expiryDate} — আর $days দিন';
}

class ProductDetailsPage extends StatefulWidget {
  final Product product;
  final double Function(int id) qtyOf;
  final void Function(Product p, double qty) setQty;
  const ProductDetailsPage(
      {super.key,
      required this.product,
      required this.qtyOf,
      required this.setQty});
  @override
  State<ProductDetailsPage> createState() => _ProductDetailsPageState();
}

class _ProductDetailsPageState extends State<ProductDetailsPage> {
  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                  width: 130,
                  child: Text(label,
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 16))),
              Expanded(child: Text(value, style: const TextStyle(fontSize: 16))),
            ],
          ),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Product-এর details')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ProductImage(product: p, height: 260),
          const SizedBox(height: 12),
          Text(p.name,
              style:
                  const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
          const Divider(height: 28),
          row('Barcode', p.barcode ?? '—'),
          row('Category', p.category ?? '—'),
          row('একক', p.isKg
              ? 'কেজি'
              : p.isBundle
                  ? 'Bundle (${p.bundleQty} পিস)'
                  : 'পিস'),
          row('ক্রয় মূল্য', p.isKg
              ? '${aed(p.purchasePrice)} / কেজি'
              : aed(p.purchasePrice)),
          row('বিক্রি মূল্য', p.priceLabel(aed)),
          row('লাভ', p.isKg ? '${aed(p.profit)} / কেজি' : aed(p.profit)),
          row('Stock', '${fmtQty(p.stock)} ${p.unitWord}'),
          row('Expiry', expiryText(p)),
          if (p.description != null && p.description!.isNotEmpty)
            row('বিবরণ', p.description!),
          const SizedBox(height: 20),
          Center(
            child: QtyStepper(
              big: true,
              product: p,
              qty: widget.qtyOf(p.id),
              onChanged: (q) => setState(() => widget.setQty(p, q)),
            ),
          ),
          const SizedBox(height: 8),
          const Center(child: Text('বিলে যোগ করতে + চাপুন')),
        ],
      ),
    );
  }
}

class ScannerPage extends StatefulWidget {
  const ScannerPage({super.key});
  @override
  State<ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<ScannerPage> {
  bool _done = false;
  final _controller = MobileScannerController(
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
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Barcode scan করুন')),
      body: MobileScanner(
        controller: _controller,
        onDetect: (capture) {
          if (_done) return;
          for (final barcode in capture.barcodes) {
            final value = barcode.rawValue;
            if (value != null && value.isNotEmpty) {
              _done = true;
              Navigator.of(context).pop(value);
              return;
            }
          }
        },
      ),
    );
  }
}

Future<String?> scanBarcode(BuildContext context) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute(builder: (_) => const ScannerPage()),
  );
}

class BillPage extends StatefulWidget {
  final Api api;
  final List<Product> products;
  final Map<int, double> cart;
  final double Function(int id) qtyOf;
  final void Function(Product p, double qty) setQty;
  final bool loading;
  final String? offlineMessage;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onProductSaved;
  final VoidCallback onSaleDone;
  const BillPage({
    super.key,
    required this.api,
    required this.products,
    required this.cart,
    required this.qtyOf,
    required this.setQty,
    required this.loading,
    required this.offlineMessage,
    required this.onRefresh,
    required this.onProductSaved,
    required this.onSaleDone,
  });
  @override
  State<BillPage> createState() => _BillPageState();
}

class _BillPageState extends State<BillPage> {
  String _discountType = 'none'; // none | percent | amount
  final _discount = TextEditingController();
  final _cash = TextEditingController();
  bool _checkingOut = false;

  List<Product> get _cartProducts => widget.products
      .where((p) => widget.qtyOf(p.id) > 0)
      .toList();

  double get _subtotal => _cartProducts.fold(
      0.0, (sum, p) => sum + p.amountFor(widget.qtyOf(p.id)));

  double get _discountAmount {
    final v = double.tryParse(_discount.text.trim()) ?? 0;
    if (_discountType == 'percent') {
      return (_subtotal * v.clamp(0, 100) / 100 * 100).round() / 100;
    }
    if (_discountType == 'amount') return v.clamp(0, _subtotal);
    return 0;
  }

  double get _total => _subtotal - _discountAmount;
  double get _cashValue => double.tryParse(_cash.text.trim()) ?? 0;
  double get _change => _cashValue - _total;

  Future<void> _scan() async {
    final code = await scanBarcode(context);
    if (code == null || !mounted) return;
    Product? found;
    for (final p in widget.products) {
      if (p.barcode == code) found = p;
    }
    if (found != null) {
      widget.setQty(found, widget.qtyOf(found.id) + found.qtyStep);
      showMsg(context, '${found.name} বিলে যোগ হয়েছে।');
    } else {
      final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => ProductFormPage(
            api: widget.api,
            products: widget.products,
            initialBarcode: code,
          ),
        ),
      );
      if (saved == true) await widget.onProductSaved();
    }
  }

  Future<void> _checkout() async {
    if (_cartProducts.isEmpty) {
      showMsg(context, 'আগে বিলে product যোগ করুন।');
      return;
    }
    if (_cashValue < _total) {
      showMsg(context, 'পাওয়া টাকা মোট বিলের চেয়ে কম।');
      return;
    }
    setState(() => _checkingOut = true);
    try {
      final sale = await widget.api.createSale(
        items: _cartProducts
            .map((p) => {'product_id': p.id, 'qty': widget.qtyOf(p.id)})
            .toList(),
        discountType: _discountType,
        discountValue: _discountType == 'none'
            ? 0
            : (double.tryParse(_discount.text.trim()) ?? 0),
        cashReceived: _cashValue,
      );
      if (!mounted) return;
      _discount.clear();
      _cash.clear();
      setState(() => _discountType = 'none');
      widget.onSaleDone();
      final printMsg = await PrinterService.autoPrintSale(sale);
      if (!mounted) return;
      if (printMsg != null) showMsg(context, printMsg);
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => ReceiptPage(sale: sale)),
      );
    } on ApiException catch (e) {
      if (mounted) showMsg(context, e.message);
    } finally {
      if (mounted) setState(() => _checkingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (widget.offlineMessage != null)
          MaterialBanner(
            content: Text(widget.offlineMessage!),
            actions: [
              TextButton(
                  onPressed: widget.onRefresh,
                  child: const Text('আবার চেষ্টা')),
            ],
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: SizedBox(
            width: double.infinity,
            height: 54,
            child: FilledButton.icon(
              onPressed: _scan,
              icon: const Icon(Icons.barcode_reader, size: 28),
              label: const Text('Barcode scan করুন',
                  style: TextStyle(fontSize: 19)),
            ),
          ),
        ),
        Expanded(
          child: widget.loading && widget.products.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : widget.products.isEmpty
                  ? const Center(
                      child: Text(
                          'কোনো product নেই। Product ট্যাব থেকে যোগ করুন।',
                          style: TextStyle(fontSize: 17)))
                  : RefreshIndicator(
                      onRefresh: widget.onRefresh,
                      child: GridView.builder(
                        padding: const EdgeInsets.all(12),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                          childAspectRatio: 0.72,
                        ),
                        itemCount: widget.products.length,
                        itemBuilder: (context, i) {
                          final p = widget.products[i];
                          return Card(
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: InkWell(
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => ProductDetailsPage(
                                          product: p,
                                          qtyOf: widget.qtyOf,
                                          setQty: widget.setQty,
                                        ),
                                      ),
                                    ),
                                    child: ProductImage(product: p),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(p.name,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 16)),
                                      Text(
                                          '${p.priceLabel(aed)}  •  ${p.stockLabel}',
                                          style: const TextStyle(fontSize: 14)),
                                      const SizedBox(height: 6),
                                      Center(
                                        child: QtyStepper(
                                          product: p,
                                          qty: widget.qtyOf(p.id),
                                          onChanged: (q) =>
                                              widget.setQty(p, q),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
        ),
        _cartPanel(context),
      ],
    );
  }

  Widget _cartPanel(BuildContext context) {
    return Material(
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_cartProducts.isNotEmpty)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 110),
                  child: ListView(
                    shrinkWrap: true,
                    children: _cartProducts
                        .map((p) => Row(
                              children: [
                                Expanded(
                                    child: Text(
                                        '${p.name} × ${fmtQty(widget.qtyOf(p.id))} ${p.unitWord}')),
                                Text(aed(p.amountFor(widget.qtyOf(p.id)))),
                              ],
                            ))
                        .toList(),
                  ),
                ),
              Row(
                children: [
                  const Text('Subtotal', style: TextStyle(fontSize: 16)),
                  const Spacer(),
                  Text(aed(_subtotal),
                      style: const TextStyle(fontSize: 16)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'none', label: Text('নেই')),
                      ButtonSegment(value: 'percent', label: Text('%')),
                      ButtonSegment(value: 'amount', label: Text('AED')),
                    ],
                    selected: {_discountType},
                    onSelectionChanged: (s) =>
                        setState(() => _discountType = s.first),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _discount,
                      enabled: _discountType != 'none',
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                          labelText: 'Discount', isDense: true),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _cash,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                          labelText: 'Cash পেয়েছেন (AED)', isDense: true),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('TOTAL ${aed(_total)}',
                          style: const TextStyle(
                              fontSize: 19, fontWeight: FontWeight.bold)),
                      Text(
                        _cashValue > 0
                            ? (_change >= 0
                                ? 'ফেরত ${aed(_change)}'
                                : 'আরও ${aed(-_change)} লাগবে')
                            : 'VAT সহ',
                        style: TextStyle(
                            color: _change < 0 && _cashValue > 0
                                ? Colors.red
                                : Colors.grey.shade700),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton.icon(
                  onPressed: _checkingOut ? null : _checkout,
                  icon: const Icon(Icons.receipt_long, size: 26),
                  label: Text(_checkingOut ? 'বিল হচ্ছে…' : 'বিল করুন',
                      style: const TextStyle(fontSize: 20)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ReceiptPage extends StatelessWidget {
  final Sale sale;
  const ReceiptPage({super.key, required this.sale});

  @override
  Widget build(BuildContext context) {
    final text = buildReceiptText(sale);
    return Scaffold(
      appBar: AppBar(title: Text('Receipt No ${sale.receiptNo}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            color: Colors.white,
            child: SelectableText(
              text,
              style: const TextStyle(
                  fontFamily: 'monospace', fontSize: 15, color: Colors.black),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 54,
            child: FilledButton.icon(
              onPressed: () async {
                final settings = await PrinterSettings.load();
                final error =
                    await PrinterService.printSale(sale, settings);
                if (context.mounted) {
                  showMsg(context,
                      error ?? 'Receipt print হয়েছে।');
                }
              },
              icon: const Icon(Icons.print),
              label:
                  const Text('Print করুন', style: TextStyle(fontSize: 18)),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 54,
            child: OutlinedButton.icon(
              onPressed: () => Share.share(text,
                  subject: 'Receipt No ${sale.receiptNo}'),
              icon: const Icon(Icons.share),
              label:
                  const Text('Receipt share করুন', style: TextStyle(fontSize: 18)),
            ),
          ),
        ],
      ),
    );
  }
}

class ProductsPage extends StatefulWidget {
  final Api api;
  final List<Product> products;
  final double Function(int id) qtyOf;
  final void Function(Product p, double qty) setQty;
  final bool loading;
  final String? offlineMessage;
  final Future<void> Function() onRefresh;
  const ProductsPage({
    super.key,
    required this.api,
    required this.products,
    required this.qtyOf,
    required this.setQty,
    required this.loading,
    required this.offlineMessage,
    required this.onRefresh,
  });
  @override
  State<ProductsPage> createState() => _ProductsPageState();
}

class _ProductsPageState extends State<ProductsPage> {
  String _query = '';

  Future<void> _openForm({Product? product}) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ProductFormPage(
          api: widget.api,
          products: widget.products,
          product: product,
        ),
      ),
    );
    if (saved == true) await widget.onRefresh();
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final list = widget.products
        .where((p) =>
            q.isEmpty ||
            p.name.toLowerCase().contains(q) ||
            (p.barcode ?? '').contains(q) ||
            (p.category ?? '').toLowerCase().contains(q))
        .toList();
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add),
        label: const Text('নতুন product', style: TextStyle(fontSize: 17)),
      ),
      body: Column(
        children: [
          if (widget.offlineMessage != null)
            MaterialBanner(
              content: Text(widget.offlineMessage!),
              actions: [
                TextButton(
                    onPressed: widget.onRefresh,
                    child: const Text('আবার চেষ্টা')),
              ],
            ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: const InputDecoration(
                labelText: 'নাম / barcode / category দিয়ে খুঁজুন',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: widget.loading && widget.products.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : list.isEmpty
                    ? const Center(child: Text('কোনো product পাওয়া যায়নি।'))
                    : RefreshIndicator(
                        onRefresh: widget.onRefresh,
                        child: ListView.builder(
                          itemCount: list.length,
                          itemBuilder: (context, i) {
                            final p = list[i];
                            return Card(
                              margin: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 5),
                              child: ListTile(
                                leading: SizedBox(
                                  width: 56,
                                  child: ProductImage(product: p, height: 56),
                                ),
                                title: Text(p.name,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold)),
                                subtitle: Text(
                                    '${p.priceLabel(aed)} • ${p.stockLabel}\n${expiryText(p)}'),
                                isThreeLine: true,
                                trailing: IconButton(
                                  icon: const Icon(Icons.edit, size: 28),
                                  tooltip: 'সম্পাদনা',
                                  onPressed: () => _openForm(product: p),
                                ),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => ProductDetailsPage(
                                      product: p,
                                      qtyOf: widget.qtyOf,
                                      setQty: widget.setQty,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}

class ProductFormPage extends StatefulWidget {
  final Api api;
  final List<Product> products;
  final Product? product;
  final String? initialBarcode;
  const ProductFormPage({
    super.key,
    required this.api,
    required this.products,
    this.product,
    this.initialBarcode,
  });
  @override
  State<ProductFormPage> createState() => _ProductFormPageState();
}

class _ProductFormPageState extends State<ProductFormPage> {
  final _picker = ImagePicker();
  final _name = TextEditingController();
  final _barcode = TextEditingController();
  final _category = TextEditingController();
  final _description = TextEditingController();
  final _purchase = TextEditingController();
  final _selling = TextEditingController();
  final _bundleQty = TextEditingController();
  final _bundlePrice = TextEditingController();
  final _stock = TextEditingController();
  String _unitType = 'piece'; // piece | bundle | kg
  DateTime? _expiry;

  Uint8List? _mainBytes;
  Uint8List? _frontBytes;
  Uint8List? _backBytes;
  String? _mainUrl;
  String? _frontUrl;
  String? _backUrl;
  bool _busy = false;
  bool _readingPhotos = false;
  String? _photoMessage;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    if (p != null) {
      _name.text = p.name;
      _barcode.text = p.barcode ?? '';
      _category.text = p.category ?? '';
      _description.text = p.description ?? '';
      _purchase.text = p.purchasePrice.toStringAsFixed(2);
      _selling.text = p.sellingPrice.toStringAsFixed(2);
      _unitType = p.unitType;
      _bundleQty.text = p.bundleQty?.toString() ?? '';
      _bundlePrice.text = p.bundlePrice?.toStringAsFixed(2) ?? '';
      _stock.text = fmtQty(p.stock);
      _expiry = p.expiry;
      _mainUrl = p.imageUrl;
      _frontUrl = p.frontImageUrl;
      _backUrl = p.backImageUrl;
    } else {
      _stock.text = '0';
      if (widget.initialBarcode != null) {
        _barcode.text = widget.initialBarcode!;
      }
    }
  }

  Product? get _duplicate {
    final code = _barcode.text.trim();
    if (code.isEmpty) return null;
    for (final p in widget.products) {
      if (p.barcode == code && p.id != widget.product?.id) return p;
    }
    return null;
  }

  Future<ImageSource?> _chooseSource() {
    return showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera, size: 30),
              title: const Text('Camera দিয়ে তুলুন',
                  style: TextStyle(fontSize: 18)),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library, size: 30),
              title: const Text('Gallery থেকে নিন',
                  style: TextStyle(fontSize: 18)),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
  }

  Future<Uint8List?> _pickBytes() async {
    final source = await _chooseSource();
    if (source == null) return null;
    final file = await _picker.pickImage(
      source: source,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85,
    );
    if (file == null) return null;
    return file.readAsBytes();
  }

  Future<void> _pickMain() async {
    final bytes = await _pickBytes();
    if (bytes == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final white = await compute(whitenBackground, bytes);
      if (mounted) {
        setState(() {
          _mainBytes = white;
          _mainUrl = null;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickLabel({required bool front}) async {
    final bytes = await _pickBytes();
    if (bytes == null || !mounted) return;
    setState(() {
      if (front) {
        _frontBytes = bytes;
        _frontUrl = null;
      } else {
        _backBytes = bytes;
        _backUrl = null;
      }
    });
    if (_frontBytes != null && _backBytes != null) {
      await _readPhotos();
    }
  }

  Future<void> _readPhotos() async {
    if (_frontBytes == null && _backBytes == null) {
      showMsg(context, 'আগে সামনের বা পেছনের ছবি দিন।');
      return;
    }
    setState(() {
      _readingPhotos = true;
      _photoMessage = null;
    });
    try {
      final d = await widget.api
          .photoDetails(front: _frontBytes, back: _backBytes);
      if (!mounted) return;
      final filled = <String>[];
      void fill(TextEditingController c, Object? v, String label) {
        if (v is String && v.trim().isNotEmpty) {
          c.text = v.trim();
          filled.add(label);
        }
      }

      fill(_name, d['name'], 'নাম');
      fill(_category, d['category'], 'category');
      fill(_description, d['description'], 'বিবরণ');
      final expiry = d['expiry_date'];
      if (expiry is String && DateTime.tryParse(expiry) != null) {
        _expiry = DateTime.parse(expiry);
        filled.add('expiry date');
      }
      setState(() => _photoMessage = filled.isEmpty
          ? 'ছবি থেকে কিছু পড়া যায়নি — হাতে লিখুন।'
          : 'ছবি থেকে বসেছে: ${filled.join(', ')}। যাচাই করে নিন।');
    } on ApiException catch (e) {
      if (mounted) setState(() => _photoMessage = e.message);
    } finally {
      if (mounted) setState(() => _readingPhotos = false);
    }
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      showMsg(context, 'পণ্যের নাম দিতে হবে।');
      return;
    }
    if (_duplicate != null) {
      showMsg(context,
          'সতর্কতা: এই barcode দিয়ে আগেই "${_duplicate!.name}" আছে।');
      return;
    }
    if (_unitType == 'bundle') {
      final bq = int.tryParse(_bundleQty.text.trim()) ?? 0;
      final bp = double.tryParse(_bundlePrice.text.trim()) ?? 0;
      if (bq < 2 || bp <= 0) {
        showMsg(context,
            'Bundle-এর জন্য কত পিস ও bundle-এর দাম ঠিকমতো দিন (যেমন ২ পিস ১ AED)।');
        return;
      }
    }
    setState(() => _busy = true);
    try {
      var mainUrl = _mainUrl;
      var frontUrl = _frontUrl;
      var backUrl = _backUrl;
      if (_frontBytes != null) {
        frontUrl = await widget.api.uploadPhoto(_frontBytes!, 'front.jpg');
      }
      if (_backBytes != null) {
        backUrl = await widget.api.uploadPhoto(_backBytes!, 'back.jpg');
      }
      if (_mainBytes != null) {
        mainUrl = await widget.api.uploadPhoto(_mainBytes!, 'main.jpg');
      } else if (mainUrl == null && _frontBytes != null) {
        // No main photo: use the front photo, whitened, as main.
        final white = await compute(whitenBackground, _frontBytes!);
        mainUrl = await widget.api.uploadPhoto(white, 'main.jpg');
      }
      await widget.api.saveProduct(
        {
          'name': _name.text.trim(),
          'barcode': _barcode.text.trim(),
          'category': _category.text.trim(),
          'description': _description.text.trim(),
          'purchase_price': double.tryParse(_purchase.text.trim()) ?? 0,
          'selling_price': double.tryParse(_selling.text.trim()) ?? 0,
          'unit_type': _unitType,
          'bundle_qty':
              _unitType == 'bundle' ? int.tryParse(_bundleQty.text.trim()) : null,
          'bundle_price': _unitType == 'bundle'
              ? double.tryParse(_bundlePrice.text.trim())
              : null,
          'stock': double.tryParse(_stock.text.trim()) ?? 0,
          'expiry_date': _expiry == null
              ? null
              : '${_expiry!.year.toString().padLeft(4, '0')}-'
                  '${_expiry!.month.toString().padLeft(2, '0')}-'
                  '${_expiry!.day.toString().padLeft(2, '0')}',
          'image_url': mainUrl,
          'front_image_url': frontUrl,
          'back_image_url': backUrl,
        },
        id: widget.product?.id,
      );
      if (!mounted) return;
      showMsg(context, 'Product save হয়েছে।');
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) showMsg(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final p = widget.product;
    if (p == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Product মুছবেন?'),
        content: Text('"${p.name}" তালিকা থেকে সরে যাবে।'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('না')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('হ্যাঁ, মুছুন')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.api.deleteProduct(p.id);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) showMsg(context, e.message);
    }
  }

  Widget _photoSlot({
    required String label,
    required Uint8List? bytes,
    required String? url,
    required VoidCallback onTap,
    double height = 120,
  }) {
    return InkWell(
      onTap: onTap,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: Colors.grey.shade400),
          borderRadius: BorderRadius.circular(12),
        ),
        clipBehavior: Clip.antiAlias,
        child: bytes != null
            ? Image.memory(bytes, fit: BoxFit.contain, width: double.infinity)
            : url != null && url.isNotEmpty
                ? Image.network(url,
                    fit: BoxFit.contain, width: double.infinity)
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.add_a_photo_outlined,
                          size: 36, color: _green),
                      const SizedBox(height: 6),
                      Text(label,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 15)),
                    ],
                  ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final duplicate = _duplicate;
    return Scaffold(
      appBar: AppBar(
        title: Text(
            widget.product == null ? 'নতুন product' : 'Product সম্পাদনা'),
        actions: [
          if (widget.product != null)
            IconButton(
              icon: const Icon(Icons.delete_outline, size: 28),
              tooltip: 'মুছুন',
              onPressed: _delete,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  children: [
                    _photoSlot(
                      label: 'Main ছবি\n(background সাদা হবে)',
                      bytes: _mainBytes,
                      url: _mainUrl,
                      onTap: _pickMain,
                      height: 190,
                    ),
                    const Text('Main ছবি', style: TextStyle(fontSize: 14)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: Column(
                  children: [
                    _photoSlot(
                      label: 'সামনের ছবি',
                      bytes: _frontBytes,
                      url: _frontUrl,
                      onTap: () => _pickLabel(front: true),
                      height: 88,
                    ),
                    const SizedBox(height: 10),
                    _photoSlot(
                      label: 'পেছনের ছবি',
                      bytes: _backBytes,
                      url: _backUrl,
                      onTap: () => _pickLabel(front: false),
                      height: 88,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 50,
            child: OutlinedButton.icon(
              onPressed: _readingPhotos ? null : _readPhotos,
              icon: _readingPhotos
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.auto_awesome),
              label: Text(
                  _readingPhotos
                      ? 'ছবি পড়া হচ্ছে…'
                      : '২টা ছবি থেকে details বসাও',
                  style: const TextStyle(fontSize: 17)),
            ),
          ),
          if (_photoMessage != null) ...[
            const SizedBox(height: 8),
            Text(_photoMessage!,
                style: const TextStyle(fontSize: 15, color: Colors.brown)),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Product-এর নাম *'),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _barcode,
                  keyboardType: TextInputType.number,
                  decoration:
                      const InputDecoration(labelText: 'Barcode নম্বর'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                iconSize: 30,
                tooltip: 'Barcode scan',
                onPressed: () async {
                  final code = await scanBarcode(context);
                  if (code != null && mounted) {
                    setState(() => _barcode.text = code);
                  }
                },
                icon: const Icon(Icons.barcode_reader),
              ),
            ],
          ),
          if (duplicate != null) ...[
            const SizedBox(height: 8),
            Text(
              'সতর্কতা: এই barcode দিয়ে আগেই "${duplicate.name}" save আছে।',
              style: const TextStyle(color: Colors.red, fontSize: 15),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _category,
            decoration: const InputDecoration(labelText: 'Category'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _description,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'বিবরণ / details'),
          ),
          const SizedBox(height: 12),
          const Text('বিক্রির একক',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'piece', label: Text('পিস')),
              ButtonSegment(value: 'bundle', label: Text('Bundle')),
              ButtonSegment(value: 'kg', label: Text('কেজি')),
            ],
            selected: {_unitType},
            onSelectionChanged: (sel) =>
                setState(() => _unitType = sel.first),
          ),
          if (_unitType == 'bundle') ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _bundleQty,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'কত পিসে bundle *', hintText: 'যেমন 2'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _bundlePrice,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                        labelText: 'Bundle-এর দাম (AED) *',
                        hintText: 'যেমন 1.00'),
                  ),
                ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                  'যেমন ২ পিস ১ AED হলে ১ পিস ০.৫০, ৩ পিস ১.৫০ — অনুপাতে হিসাব হবে।'),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _purchase,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                      labelText: _unitType == 'kg'
                          ? 'ক্রয় মূল্য (AED/কেজি)'
                          : 'ক্রয় মূল্য (AED/পিস)'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _selling,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                      labelText: _unitType == 'kg'
                          ? 'বিক্রি মূল্য (AED/কেজি) *'
                          : _unitType == 'bundle'
                              ? 'বিক্রি মূল্য (AED/পিস, ঐচ্ছিক)'
                              : 'বিক্রি মূল্য (AED) *'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _stock,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                      labelText:
                          _unitType == 'kg' ? 'Stock (কেজি)' : 'Stock (পিস)'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(56)),
                  icon: const Icon(Icons.calendar_month),
                  label: Text(_expiry == null
                      ? 'Expiry date'
                      : '${_expiry!.day}/${_expiry!.month}/${_expiry!.year}'),
                  onPressed: () async {
                    final now = DateTime.now();
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _expiry ?? now,
                      firstDate: DateTime(now.year - 1),
                      lastDate: DateTime(now.year + 10),
                    );
                    if (picked != null && mounted) {
                      setState(() => _expiry = picked);
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 56,
            child: FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy ? 'Save হচ্ছে…' : 'Save করুন',
                  style: const TextStyle(fontSize: 20)),
            ),
          ),
        ],
      ),
    );
  }
}

class ExpiryPage extends StatelessWidget {
  final List<Product> products;
  final double Function(int id) qtyOf;
  final void Function(Product p, double qty) setQty;
  final Future<void> Function() onRefresh;
  const ExpiryPage({
    super.key,
    required this.products,
    required this.qtyOf,
    required this.setQty,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final withExpiry =
        products.where((p) => p.daysToExpiry != null).toList()
          ..sort((a, b) => a.daysToExpiry!.compareTo(b.daysToExpiry!));
    final expired = withExpiry.where((p) => p.daysToExpiry! < 0).toList();
    final within7 =
        withExpiry.where((p) => p.daysToExpiry! >= 0 && p.daysToExpiry! <= 7).toList();
    final within30 = withExpiry
        .where((p) => p.daysToExpiry! > 7 && p.daysToExpiry! <= 30)
        .toList();

    Widget group(String title, List<Product> list, Color color) {
      if (list.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
            child: Text('$title (${list.length})',
                style: TextStyle(
                    fontSize: 19, fontWeight: FontWeight.bold, color: color)),
          ),
          ...list.map((p) => Card(
                margin:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: ListTile(
                  leading: SizedBox(
                      width: 52,
                      child: ProductImage(product: p, height: 52)),
                  title: Text(p.name,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text('${expiryText(p)} • ${p.stockLabel}'),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ProductDetailsPage(
                          product: p, qtyOf: qtyOf, setQty: setQty),
                    ),
                  ),
                ),
              )),
        ],
      );
    }

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        children: [
          if (expired.isEmpty && within7.isEmpty && within30.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(
                child: Text(
                    'আগামী ১ মাসে কোনো product-এর মেয়াদ শেষ হচ্ছে না। ✅',
                    style: TextStyle(fontSize: 17)),
              ),
            ),
          group('মেয়াদ শেষ হয়ে গেছে', expired, Colors.red.shade700),
          group('৭ দিনের মধ্যে মেয়াদ শেষ', within7, Colors.red.shade700),
          group('১ মাসের মধ্যে মেয়াদ শেষ', within30, Colors.orange.shade800),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
                'মেয়াদ শেষের ৩০ দিন ও ৭ দিন আগে সকাল ৯টায় ফোনে notification আসবে।'),
          ),
        ],
      ),
    );
  }
}

class SalesPage extends StatelessWidget {
  final List<Sale> sales;
  final bool loading;
  final String? message;
  final Future<void> Function() onRefresh;
  const SalesPage({
    super.key,
    required this.sales,
    required this.loading,
    required this.message,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    if (loading && sales.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        children: [
          if (message != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(message!,
                  style: const TextStyle(color: Colors.red, fontSize: 16)),
            ),
          if (sales.isEmpty && message == null)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: Text('এখনো কোনো বিক্রি হয়নি।')),
            ),
          ...sales.map((s) => Card(
                margin:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                child: ListTile(
                  leading: const Icon(Icons.receipt_long, size: 32),
                  title: Text('Receipt No ${s.receiptNo} — ${aed(s.total)}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(
                      '${s.createdAt} • ${fmtQty(s.itemCount)} পণ্য'
                      '${s.discountAmount > 0 ? ' • Discount ${aed(s.discountAmount)}' : ''}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => ReceiptPage(sale: s)),
                  ),
                ),
              )),
        ],
      ),
    );
  }
}

class SettingsPage extends StatefulWidget {
  final Api api;
  final VoidCallback onLogout;
  const SettingsPage({super.key, required this.api, required this.onLogout});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _current = TextEditingController();
  final _newPin = TextEditingController();
  bool _busy = false;
  PrinterSettings _printer = const PrinterSettings();
  List<dynamic> _devices = [];
  bool _loadingDevices = false;
  bool _printingTest = false;

  @override
  void initState() {
    super.initState();
    _loadPrinter();
  }

  Future<void> _loadPrinter() async {
    final settings = await PrinterSettings.load();
    if (mounted) setState(() => _printer = settings);
  }

  Future<void> _savePrinter(PrinterSettings settings) async {
    setState(() => _printer = settings);
    await settings.save();
  }

  Future<void> _refreshDevices() async {
    setState(() => _loadingDevices = true);
    try {
      final devices = await PrinterService.pairedDevices();
      if (!mounted) return;
      setState(() => _devices = devices);
      if (devices.isEmpty) {
        showMsg(context,
            'কোনো paired Bluetooth device পাওয়া যায়নি। আগে ফোনের Bluetooth settings থেকে printer pair করুন।');
      }
    } catch (_) {
      if (mounted) {
        showMsg(context,
            'Bluetooth device তালিকা আনা যায়নি। Bluetooth চালু ও permission দেওয়া আছে কিনা দেখুন।');
      }
    } finally {
      if (mounted) setState(() => _loadingDevices = false);
    }
  }

  Future<void> _testPrint() async {
    setState(() => _printingTest = true);
    final error = await PrinterService.printTest(_printer);
    if (!mounted) return;
    setState(() => _printingTest = false);
    showMsg(context, error ?? 'Test print হয়েছে।');
  }

  Future<void> _changePin() async {
    if (_current.text.trim().isEmpty || _newPin.text.trim().length < 4) {
      showMsg(context, 'বর্তমান PIN ও কমপক্ষে 4 সংখ্যার নতুন PIN দিন।');
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.api.changePin(_current.text.trim(), _newPin.text.trim());
      if (!mounted) return;
      _current.clear();
      _newPin.clear();
      showMsg(context,
          'PIN বদলে গেছে। এই ফোনের login থাকবে, অন্য সব login বন্ধ হয়ে গেছে।');
    } on ApiException catch (e) {
      if (mounted) showMsg(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('PIN বদলান',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          TextField(
            controller: _current,
            obscureText: true,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'বর্তমান PIN'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _newPin,
            obscureText: true,
            keyboardType: TextInputType.number,
            decoration:
                const InputDecoration(labelText: 'নতুন PIN (কমপক্ষে 4 সংখ্যা)'),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 54,
            child: FilledButton(
              onPressed: _busy ? null : _changePin,
              child: const Text('PIN বদলান', style: TextStyle(fontSize: 18)),
            ),
          ),
          const Divider(height: 48),
          const Text('Printer (Bluetooth thermal)',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(_printer.mac == null
              ? 'কোনো printer বাছাই করা নেই। Printer আগে ফোনের Bluetooth settings থেকে pair করুন, তারপর এখানে বেছে নিন।'
              : 'বাছাই করা printer: ${_printer.name ?? ''} (${_printer.mac})'),
          const SizedBox(height: 12),
          SizedBox(
            height: 52,
            child: OutlinedButton.icon(
              onPressed: _loadingDevices ? null : _refreshDevices,
              icon: _loadingDevices
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.bluetooth_searching),
              label: const Text('Paired device খুঁজুন',
                  style: TextStyle(fontSize: 17)),
            ),
          ),
          ..._devices.map((d) => RadioListTile<String>(
                value: d.macAdress as String,
                groupValue: _printer.mac,
                title: Text((d.name as String?)?.isNotEmpty == true
                    ? d.name as String
                    : 'Bluetooth device'),
                subtitle: Text(d.macAdress as String),
                onChanged: (mac) {
                  if (mac == null) return;
                  _savePrinter(
                      _printer.copyWith(mac: mac, name: d.name as String?));
                  showMsg(context, 'Printer save হয়েছে।');
                },
              )),
          const SizedBox(height: 12),
          const Text('কাগজের মাপ', style: TextStyle(fontSize: 16)),
          const SizedBox(height: 8),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 58, label: Text('58mm')),
              ButtonSegment(value: 80, label: Text('80mm')),
            ],
            selected: {_printer.paperMm},
            onSelectionChanged: (sel) =>
                _savePrinter(_printer.copyWith(paperMm: sel.first)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('বিল হলে অটোমেটিক print',
                style: TextStyle(fontSize: 17)),
            subtitle: const Text(
                'Printer লাগানো থাকলে বিল save হলেই receipt print হবে'),
            value: _printer.autoPrint,
            onChanged: (v) =>
                _savePrinter(_printer.copyWith(autoPrint: v)),
          ),
          SizedBox(
            height: 52,
            child: FilledButton.icon(
              onPressed: _printingTest ? null : _testPrint,
              icon: const Icon(Icons.print),
              label: Text(_printingTest ? 'Print হচ্ছে…' : 'Test print',
                  style: const TextStyle(fontSize: 17)),
            ),
          ),
          const Divider(height: 48),
          SizedBox(
            height: 54,
            child: OutlinedButton.icon(
              onPressed: () {
                Navigator.of(context).pop();
                widget.onLogout();
              },
              icon: const Icon(Icons.logout, color: Colors.red),
              label: const Text('Logout',
                  style: TextStyle(fontSize: 18, color: Colors.red)),
            ),
          ),
          const SizedBox(height: 24),
          const Text(
              'Tariq Hussan POS v1.1.0\nServer: grocery.droplomart.com/pos'),
        ],
      ),
    );
  }
}
