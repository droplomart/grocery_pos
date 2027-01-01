import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

/// Shop green (mockup) + orange accent on a pale green-white ground.
const _green = Color(0xFF006032);
const _greenDark = Color(0xFF004A27);
const _orange = Color(0xFFF97316);
const _bg = Color(0xFFF2F7F3);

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
        scaffoldBackgroundColor: _bg,
        appBarTheme: const AppBarTheme(
          backgroundColor: _green,
          foregroundColor: Colors.white,
          titleTextStyle: TextStyle(
              fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white),
        ),
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          filled: true,
          fillColor: Colors.white,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: _green,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12)),
          ),
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 1,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: Colors.white,
          indicatorColor: _green.withValues(alpha: 0.16),
          labelTextStyle: WidgetStateProperty.resolveWith(
            (states) => TextStyle(
              fontSize: 11.5,
              fontWeight: states.contains(WidgetState.selected)
                  ? FontWeight.bold
                  : FontWeight.normal,
              color: states.contains(WidgetState.selected)
                  ? _greenDark
                  : Colors.black87,
            ),
          ),
        ),
      ),
      home: const RootPage(),
    );
  }
}

/// Branch switcher chips: Main / Branch 1 / Foodstuff.
class BranchSwitcher extends StatelessWidget {
  final int branchId;
  final ValueChanged<int> onChanged;
  const BranchSwitcher(
      {super.key, required this.branchId, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          const Icon(Icons.storefront, color: _green, size: 22),
          const SizedBox(width: 6),
          const Text('Branch:',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(width: 8),
          for (final b in kBranches) ...[
            ChoiceChip(
              label: Text(b.name,
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: branchId == b.id ? Colors.white : _greenDark)),
              selected: branchId == b.id,
              selectedColor: _green,
              backgroundColor: Colors.white,
              side: const BorderSide(color: _green),
              showCheckmark: false,
              onSelected: (_) => onChanged(b.id),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

/// Branch PIN login: no switcher, just where you are (locked).
class LockedBranchChip extends StatelessWidget {
  final String branchName;
  const LockedBranchChip({super.key, required this.branchName});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.storefront, color: _green, size: 22),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: _green,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(branchName,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold)),
              const SizedBox(width: 6),
              const Icon(Icons.lock, color: Colors.white, size: 16),
            ],
          ),
        ),
      ],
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

  /// 0 Dashboard, 1 বিল, 2 Product, 3 মেয়াদ, 4 বিক্রি.
  /// Opens on the bill screen, like a POS should.
  int _tab = 1;
  int _branchId = 1;

  /// Who logged in (v4): 'admin' sees every branch; 'branch' is
  /// locked to _authBranchId — the PIN decided, no switcher.
  String _role = 'admin';
  int? _authBranchId;
  String _displayName = 'Admin';
  bool get _isAdmin => _role == 'admin';
  int _dashboardReload = 0;
  List<Product> _products = [];
  List<Sale> _sales = [];
  final Map<int, double> _cart = {};
  bool _loadingProducts = false;
  bool _loadingSales = false;
  String? _offlineMessage;
  String? _salesMessage;

  String get _branchName => branchNameFor(_branchId);

  /// "Foodstuff • Sajja, Sharjah" for a branch PIN (display name
  /// is the branch name), "Admin • Main • Sajja, Sharjah" else.
  String get _headerSubtitle => _displayName == _branchName
      ? '$_branchName • Sajja, Sharjah'
      : '$_displayName • $_branchName • Sajja, Sharjah';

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
    _role = prefs.getString('pos_role') == 'branch' ? 'branch' : 'admin';
    _authBranchId = prefs.getInt('pos_auth_branch_id');
    _displayName = prefs.getString('pos_display_name') ??
        (_isAdmin ? 'Admin' : branchNameFor(_authBranchId ?? 1));
    final savedBranch = prefs.getInt('pos_branch_id') ?? 1;
    _branchId = kBranches.any((b) => b.id == savedBranch) ? savedBranch : 1;
    if (!_isAdmin && _authBranchId != null) {
      // Branch PIN: always its own branch, whatever was saved.
      _branchId = _authBranchId!;
    }
    final cached = prefs.getString('pos_products_cache_$_branchId') ??
        (_branchId == 1 ? prefs.getString('pos_products_cache') : null);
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

  Future<void> _onLoggedIn(AuthSession session) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('pos_token', session.token);
    await prefs.setString('pos_role', session.role);
    await prefs.setString('pos_display_name', session.displayName);
    if (session.branchId != null) {
      await prefs.setInt('pos_auth_branch_id', session.branchId!);
      await prefs.setInt('pos_branch_id', session.branchId!);
    } else {
      await prefs.remove('pos_auth_branch_id');
    }
    setState(() {
      _token = session.token;
      _api.token = session.token;
      _role = session.role;
      _authBranchId = session.branchId;
      _displayName = session.displayName;
      if (session.branchId != null) _branchId = session.branchId!;
      _cart.clear();
      _tab = 1;
      _dashboardReload++;
    });
    showMsg(context, '${session.displayName} হিসেবে ঢুকেছেন।');
    await _loadProducts();
    _loadSales();
  }

  Future<void> _logout({bool expired = false}) async {
    if (!expired && _token != null) {
      try {
        await _api.logout();
      } catch (_) {
        // Offline: local logout still happens; token expires alone.
      }
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('pos_token');
    await prefs.remove('pos_role');
    await prefs.remove('pos_auth_branch_id');
    await prefs.remove('pos_display_name');
    if (!mounted) return;
    setState(() {
      _token = null;
      _api.token = null;
      _role = 'admin';
      _authBranchId = null;
      _displayName = 'Admin';
      _cart.clear();
      _tab = 1;
    });
    if (expired) showMsg(context, 'Login-এর মেয়াদ শেষ, আবার PIN দিন।');
  }

  /// Switch branch: cart is cleared (confirmed first when the
  /// bill has items), choice is remembered, everything reloads.
  Future<void> _switchBranch(int branchId) async {
    if (!_isAdmin || branchId == _branchId) return;
    if (_cart.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Branch বদলাবেন?'),
          content: Text(
              'চলতি বিলে জিনিস আছে। ${branchNameFor(branchId)} branch-এ গেলে '
              'বিল খালি হয়ে যাবে। দরকার হলে আগে HOLD করে রাখুন।'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('না')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('হ্যাঁ, বদলান')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    await _applyBranch(branchId, clearCart: true);
  }

  Future<void> _applyBranch(int branchId, {required bool clearCart}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('pos_branch_id', branchId);
    if (!mounted) return;
    setState(() {
      _branchId = branchId;
      if (clearCart) _cart.clear();
      _dashboardReload++;
    });
    await _loadProducts();
    _loadSales();
  }

  /// Restore a held bill: switch to its branch (no confirm —
  /// the bill screen already asked) and put its cart back.
  Future<void> _restoreHeld(int branchId, Map<int, double> cart) async {
    if (!_isAdmin && branchId != _authBranchId) {
      showMsg(context, 'ওই held বিলটা অন্য branch-এর।');
      return;
    }
    setState(() {
      _cart
        ..clear()
        ..addAll(cart);
    });
    if (branchId != _branchId) {
      await _applyBranch(branchId, clearCart: false);
    }
  }

  Future<void> _loadProducts() async {
    final branchId = _branchId;
    setState(() => _loadingProducts = true);
    try {
      final products = await _api.fetchProducts(branchId);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('pos_products_cache_$branchId',
          jsonEncode(products.map((p) => p.toJson()).toList()));
      if (!mounted || branchId != _branchId) return;
      setState(() {
        _products = products;
        _offlineMessage = null;
      });
      ExpiryNotifications.reschedule(products);
    } on ApiException catch (e) {
      if (!mounted || branchId != _branchId) return;
      setState(() => _offlineMessage = _products.isEmpty
          ? e.message
          : 'ইন্টারনেট নেই — শেষ save করা তালিকা দেখানো হচ্ছে। '
              'নতুন বিল করতে ইন্টারনেট লাগবে।');
    } finally {
      if (mounted && branchId == _branchId) {
        setState(() => _loadingProducts = false);
      }
    }
  }

  Future<void> _loadSales() async {
    final branchId = _branchId;
    setState(() => _loadingSales = true);
    try {
      final sales = await _api.fetchSales(branchId);
      if (!mounted || branchId != _branchId) return;
      setState(() {
        _sales = sales;
        _salesMessage = null;
      });
    } on ApiException catch (e) {
      if (mounted && branchId == _branchId) {
        setState(() => _salesMessage = e.message);
      }
    } finally {
      if (mounted && branchId == _branchId) {
        setState(() => _loadingSales = false);
      }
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

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SettingsPage(
          api: _api,
          branchId: _branchId,
          role: _role,
          authBranchId: _authBranchId,
          displayName: _displayName,
          onLogout: () => _logout(),
        ),
      ),
    );
  }

  void _selectTab(int i) {
    setState(() => _tab = i);
    if (i == 0) setState(() => _dashboardReload++);
    // Products/stock are shared: refresh so a product Admin just
    // added (or stock just sold elsewhere) shows up at once.
    if (i == 1 || i == 2 || i == 3) _loadProducts();
    if (i == 4) _loadSales();
  }

  @override
  Widget build(BuildContext context) {
    if (_booting) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_token == null) {
      return LoginPage(api: _api, onLoggedIn: _onLoggedIn);
    }
    final pages = [
      DashboardPage(
        key: ValueKey(
            'dashboard-$_role-$_branchId-$_dashboardReload'),
        api: _api,
        currentBranchId: _branchId,
        isAdmin: _isAdmin,
        lockedBranchId: _isAdmin ? null : _authBranchId,
      ),
      BillPage(
        api: _api,
        branchId: _branchId,
        canEditProducts: _isAdmin,
        products: _products,
        cart: _cart,
        qtyOf: qtyOf,
        setQty: setQty,
        loading: _loadingProducts,
        offlineMessage: _offlineMessage,
        onRefresh: _loadProducts,
        onProductSaved: _loadProducts,
        onClearCart: () => setState(_cart.clear),
        onRestoreHeld: _restoreHeld,
        onSaleDone: () {
          setState(() {
            _cart.clear();
            _dashboardReload++;
          });
          _loadProducts();
          _loadSales();
        },
      ),
      ProductsPage(
        api: _api,
        branchId: _branchId,
        canEdit: _isAdmin,
        products: _products,
        qtyOf: qtyOf,
        setQty: setQty,
        loading: _loadingProducts,
        offlineMessage: _offlineMessage,
        onRefresh: _loadProducts,
      ),
      ExpiryPage(
        branchId: _branchId,
        products: _products,
        qtyOf: qtyOf,
        setQty: setQty,
        onRefresh: _loadProducts,
      ),
      SalesPage(
        branchId: _branchId,
        sales: _sales,
        loading: _loadingSales,
        message: _salesMessage,
        onRefresh: _loadSales,
      ),
    ];
    final wide = MediaQuery.sizeOf(context).width >= 900;
    if (wide) return _wideScaffold(pages);
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('TARIQ HUSSAN GROCERY',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            Text(_headerSubtitle,
                style: const TextStyle(fontSize: 13)),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings, size: 28),
            tooltip: 'Settings',
            onPressed: _openSettings,
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: _isAdmin
                ? BranchSwitcher(
                    branchId: _branchId, onChanged: _switchBranch)
                : LockedBranchChip(branchName: _branchName),
          ),
          Expanded(child: IndexedStack(index: _tab, children: pages)),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: _selectTab,
        destinations: [
          const NavigationDestination(
              icon: Icon(Icons.dashboard), label: 'Dashboard'),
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

  /// Big screen: green sidebar + top bar, like the mockup.
  Widget _wideScaffold(List<Widget> pages) {
    Widget item(int index, IconData icon, String label, {int badge = 0}) {
      final selected = _tab == index;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        child: Material(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _selectTab(index),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Row(
                children: [
                  Icon(icon,
                      color: selected ? _greenDark : Colors.white, size: 26),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(label,
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: selected ? _greenDark : Colors.white)),
                  ),
                  if (badge > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: _orange,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text('$badge',
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold)),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      body: Row(
        children: [
          Container(
            width: 216,
            color: _greenDark,
            child: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 20, 16, 4),
                    child: Icon(Icons.shopping_cart_checkout,
                        color: Colors.white, size: 52),
                  ),
                  const Text('TARIQ HUSSAN',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1)),
                  const Text('GROCERY / FOODSTUFF',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _orange, fontSize: 12)),
                  const SizedBox(height: 22),
                  item(0, Icons.dashboard, 'Dashboard'),
                  item(1, Icons.receipt_long, 'বিল'),
                  item(2, Icons.inventory_2, 'Product'),
                  item(3, Icons.event_busy, 'মেয়াদ', badge: _expiryBadge),
                  item(4, Icons.point_of_sale, 'বিক্রি'),
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    child: Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: _openSettings,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                              horizontal: 14, vertical: 13),
                          child: Row(
                            children: [
                              Icon(Icons.settings,
                                  color: Colors.white, size: 26),
                              SizedBox(width: 12),
                              Text('Settings',
                                  style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                        '$_headerSubtitle\nPOS v2.1.1',
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 13)),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Column(
              children: [
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                  child: Row(
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('TARIQ HUSSAN GROCERY',
                              style: TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.bold,
                                  color: _greenDark)),
                          Text(_headerSubtitle,
                              style: TextStyle(
                                  fontSize: 14, color: Colors.grey.shade700)),
                        ],
                      ),
                      const SizedBox(width: 24),
                      Expanded(
                        child: _isAdmin
                            ? BranchSwitcher(
                                branchId: _branchId,
                                onChanged: _switchBranch)
                            : Align(
                                alignment: Alignment.centerLeft,
                                child: LockedBranchChip(
                                    branchName: _branchName),
                              ),
                      ),
                    ],
                  ),
                ),
                Expanded(child: IndexedStack(index: _tab, children: pages)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Professional PIN login: shop logo, big PIN dots and a number
/// pad. The PIN decides the place — Admin, Main, Branch 1 or
/// Foodstuff — there is no branch picker here.
class LoginPage extends StatefulWidget {
  final Api api;
  final Future<void> Function(AuthSession session) onLoggedIn;
  const LoginPage({super.key, required this.api, required this.onLoggedIn});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  String _pin = '';
  bool _busy = false;
  String? _error;

  void _press(String digit) {
    if (_busy || _pin.length >= 8) return;
    setState(() {
      _pin += digit;
      _error = null;
    });
  }

  void _backspace() {
    if (_busy || _pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Future<void> _submit() async {
    if (_pin.length < 4) {
      setState(() => _error = 'কমপক্ষে 4 সংখ্যার PIN দিন।');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = await widget.api.login(_pin);
      await widget.onLoggedIn(session);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _pin = '';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _padButton(String label, VoidCallback? onTap,
      {IconData? icon, bool filled = false}) {
    return Padding(
      padding: const EdgeInsets.all(6),
      child: Material(
        color: filled ? _green : Colors.white,
        borderRadius: BorderRadius.circular(18),
        elevation: 1,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: _busy ? null : onTap,
          child: SizedBox(
            height: 68,
            child: Center(
              child: icon != null
                  ? Icon(icon,
                      size: 30,
                      color: filled ? Colors.white : _greenDark)
                  : Text(label,
                      style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                          color: filled ? Colors.white : _greenDark)),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_greenDark, _green, _bg],
            stops: [0, 0.42, 0.42],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: Image.asset('assets/icon.png',
                          width: 104, height: 104, fit: BoxFit.cover),
                    ),
                    const SizedBox(height: 14),
                    const Text('TARIQ HUSSAN GROCERY',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.5)),
                    const Text('GROCERY / FOODSTUFF • Sajja, Sharjah',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white70, fontSize: 14)),
                    const SizedBox(height: 26),
                    Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 20, 18, 14),
                        child: Column(
                          children: [
                            const Text('PIN দিয়ে ঢুকুন',
                                style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                    color: _greenDark)),
                            const SizedBox(height: 4),
                            const Text(
                              'Admin / Main / Branch 1 / Foodstuff — '
                              'যার PIN, সে শুধু ওই জায়গাতেই যাবে',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 13.5),
                            ),
                            const SizedBox(height: 16),
                            // PIN dots (at least 4, grows with entry).
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                for (var i = 0;
                                    i < (_pin.length < 4 ? 4 : _pin.length);
                                    i++)
                                  Container(
                                    width: 18,
                                    height: 18,
                                    margin: const EdgeInsets.symmetric(
                                        horizontal: 7),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: i < _pin.length
                                          ? _green
                                          : Colors.transparent,
                                      border: Border.all(
                                          color: _green, width: 2),
                                    ),
                                  ),
                              ],
                            ),
                            if (_error != null) ...[
                              const SizedBox(height: 12),
                              Text(_error!,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                      color: Colors.red, fontSize: 16)),
                            ],
                            const SizedBox(height: 14),
                            for (final row in [
                              ['1', '2', '3'],
                              ['4', '5', '6'],
                              ['7', '8', '9'],
                            ])
                              Row(
                                children: [
                                  for (final d in row)
                                    Expanded(
                                        child: _padButton(
                                            d, () => _press(d))),
                                ],
                              ),
                            Row(
                              children: [
                                Expanded(
                                    child: _padButton('', _backspace,
                                        icon: Icons.backspace_outlined)),
                                Expanded(
                                    child: _padButton(
                                        '0', () => _press('0'))),
                                Expanded(
                                  child: _busy
                                      ? const Padding(
                                          padding: EdgeInsets.all(6),
                                          child: SizedBox(
                                            height: 68,
                                            child: Center(
                                              child:
                                                  CircularProgressIndicator(
                                                      color: _green),
                                            ),
                                          ),
                                        )
                                      : _padButton('', _submit,
                                          icon: Icons.arrow_forward,
                                          filled: true),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text('Tariq Hussan POS v2.1.0',
                        style: TextStyle(color: Colors.black54)),
                  ],
                ),
              ),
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

  /// Smaller buttons for the bill panel lines.
  final bool compact;
  const QtyStepper(
      {super.key,
      required this.product,
      required this.qty,
      required this.onChanged,
      this.big = false,
      this.compact = false});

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
    final size = big ? 52.0 : (compact ? 38.0 : 44.0);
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
          width: compact ? 46 : 58,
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
  final int branchId;
  final double Function(int id) qtyOf;
  final void Function(Product p, double qty) setQty;
  const ProductDetailsPage(
      {super.key,
      required this.product,
      this.branchId = 1,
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
          row('Stock (${branchNameFor(widget.branchId)})',
              '${fmtQty(p.stock)} ${p.unitWord}'),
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

/// Scanner beep: a short tone + vibration on every successful
/// scan, with a cooldown so rapid repeat scans do not stack up.
final AudioPlayer _beepPlayer = AudioPlayer();
DateTime? _lastBeepAt;

void playScanBeep() {
  final now = DateTime.now();
  if (_lastBeepAt != null &&
      now.difference(_lastBeepAt!) < const Duration(milliseconds: 800)) {
    return;
  }
  _lastBeepAt = now;
  HapticFeedback.mediumImpact();
  _beepPlayer.stop().then((_) => _beepPlayer.play(
        AssetSource('beep.wav'),
        volume: 1.0,
        mode: PlayerMode.lowLatency,
      )).catchError((_) {
    // Sound must never break scanning; vibration already fired.
  });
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
              playScanBeep();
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

/// A bill put on HOLD: cart + discount + cash + branch,
/// kept on the phone until it is brought back or deleted.
class HeldBill {
  final String id;
  final int branchId;
  final Map<int, double> cart;
  final String discountType;
  final String discountText;
  final String cashText;
  final String createdAt;
  const HeldBill({
    required this.id,
    required this.branchId,
    required this.cart,
    this.discountType = 'none',
    this.discountText = '',
    this.cashText = '',
    this.createdAt = '',
  });

  String get branchName => branchNameFor(branchId);
  double get itemQty => cart.values.fold(0.0, (a, b) => a + b);

  Map<String, dynamic> toJson() => {
        'id': id,
        'branch_id': branchId,
        'cart': cart.map((k, v) => MapEntry('$k', v)),
        'discount_type': discountType,
        'discount_text': discountText,
        'cash_text': cashText,
        'created_at': createdAt,
      };

  factory HeldBill.fromJson(Map<String, dynamic> j) => HeldBill(
        id: (j['id'] ?? '') as String,
        branchId: (j['branch_id'] as num? ?? 1).toInt(),
        cart: ((j['cart'] as Map?) ?? {}).map((k, v) =>
            MapEntry(int.tryParse('$k') ?? 0, (v as num).toDouble())),
        discountType: (j['discount_type'] as String?) ?? 'none',
        discountText: (j['discount_text'] as String?) ?? '',
        cashText: (j['cash_text'] as String?) ?? '',
        createdAt: (j['created_at'] as String?) ?? '',
      );

  static Future<List<HeldBill>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('pos_held_bills');
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => HeldBill.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveAll(List<HeldBill> bills) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        'pos_held_bills', jsonEncode(bills.map((b) => b.toJson()).toList()));
  }
}

class BillPage extends StatefulWidget {
  final Api api;
  final int branchId;

  /// Admin only: unknown barcode may open the add-product form.
  final bool canEditProducts;
  final List<Product> products;
  final Map<int, double> cart;
  final double Function(int id) qtyOf;
  final void Function(Product p, double qty) setQty;
  final bool loading;
  final String? offlineMessage;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onProductSaved;
  final VoidCallback onClearCart;
  final Future<void> Function(int branchId, Map<int, double> cart)
      onRestoreHeld;
  final VoidCallback onSaleDone;
  const BillPage({
    super.key,
    required this.api,
    required this.branchId,
    this.canEditProducts = true,
    required this.products,
    required this.cart,
    required this.qtyOf,
    required this.setQty,
    required this.loading,
    required this.offlineMessage,
    required this.onRefresh,
    required this.onProductSaved,
    required this.onClearCart,
    required this.onRestoreHeld,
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
  String _query = '';
  final _search = TextEditingController();
  String? _category;
  List<HeldBill> _held = [];

  /// Set while restoring a held bill from another branch, so
  /// the branch-change reset below does not wipe the restored
  /// discount/cash.
  bool _restoring = false;

  @override
  void initState() {
    super.initState();
    HeldBill.loadAll().then((bills) {
      if (mounted) setState(() => _held = bills);
    });
  }

  @override
  void didUpdateWidget(BillPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.branchId != widget.branchId) {
      if (_restoring) {
        _restoring = false;
      } else {
        // New branch, new bill: discount/cash/search reset too.
        _discount.clear();
        _cash.clear();
        _discountType = 'none';
        _query = '';
        _search.clear();
        _category = null;
      }
    }
  }

  List<Product> get _cartProducts =>
      widget.products.where((p) => widget.qtyOf(p.id) > 0).toList();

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

  /// Prices already include 5% VAT.
  double get _vatAmount => _total - _total / 1.05;
  double get _cashValue => double.tryParse(_cash.text.trim()) ?? 0;
  double get _change => _cashValue - _total;

  List<String> get _categories {
    final set = <String>{};
    for (final p in widget.products) {
      final c = p.category?.trim();
      if (c != null && c.isNotEmpty) set.add(c);
    }
    return set.toList()..sort();
  }

  List<Product> get _visible {
    final q = _query.trim().toLowerCase();
    return widget.products.where((p) {
      if (_category != null && p.category?.trim() != _category) return false;
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          (p.barcode ?? '').contains(q) ||
          (p.category ?? '').toLowerCase().contains(q);
    }).toList();
  }

  double _heldTotal(HeldBill bill) {
    var sum = 0.0;
    for (final entry in bill.cart.entries) {
      for (final p in widget.products) {
        if (p.id == entry.key) sum += p.amountFor(entry.value);
      }
    }
    return sum;
  }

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
    } else if (!widget.canEditProducts) {
      showMsg(context,
          'এই barcode-এর product নেই। নতুন product শুধু Admin যোগ করতে পারবে।');
    } else {
      final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => ProductFormPage(
            api: widget.api,
            branchId: widget.branchId,
            products: widget.products,
            initialBarcode: code,
          ),
        ),
      );
      if (saved == true) await widget.onProductSaved();
    }
  }

  void _clearBill() {
    widget.onClearCart();
    setState(() {
      _discount.clear();
      _cash.clear();
      _discountType = 'none';
    });
  }

  Future<void> _holdBill() async {
    if (widget.cart.isEmpty) {
      showMsg(context, 'বিলে কিছু নেই — HOLD করার মতো বিল নেই।');
      return;
    }
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final bill = HeldBill(
      id: '${now.millisecondsSinceEpoch}',
      branchId: widget.branchId,
      cart: Map<int, double>.from(widget.cart),
      discountType: _discountType,
      discountText: _discount.text.trim(),
      cashText: _cash.text.trim(),
      createdAt:
          '${two(now.day)}/${two(now.month)} ${two(now.hour)}:${two(now.minute)}',
    );
    final bills = [bill, ..._held];
    await HeldBill.saveAll(bills);
    if (!mounted) return;
    setState(() => _held = bills);
    _clearBill();
    showMsg(context,
        'বিল HOLD হয়েছে (${bill.branchName})। Held বাটন থেকে ফিরিয়ে আনতে পারবেন।');
  }

  Future<void> _restoreBill(HeldBill bill) async {
    if (widget.cart.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('চলতি বিল বদলে যাবে'),
          content: const Text(
              'চলতি বিলে জিনিস আছে। Held বিল আনলে চলতি বিল সরে যাবে। '
              'দরকার হলে আগে চলতি বিল HOLD করুন।'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('না')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('হ্যাঁ, আনুন')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    final bills = _held.where((b) => b.id != bill.id).toList();
    await HeldBill.saveAll(bills);
    if (!mounted) return;
    setState(() {
      _held = bills;
      _discountType = bill.discountType;
      _discount.text = bill.discountText;
      _cash.text = bill.cashText;
    });
    _restoring = bill.branchId != widget.branchId;
    await widget.onRestoreHeld(bill.branchId, bill.cart);
    if (mounted) {
      showMsg(context, 'Held বিল ফিরে এসেছে (${bill.branchName})।');
    }
  }

  Future<void> _deleteHeld(HeldBill bill) async {
    final bills = _held.where((b) => b.id != bill.id).toList();
    await HeldBill.saveAll(bills);
    if (mounted) setState(() => _held = bills);
  }

  /// Held bills this user may see: Admin all, a branch PIN only
  /// its own branch's (other branches' held bills stay saved).
  List<HeldBill> get _visibleHeld => widget.canEditProducts
      ? _held
      : _held.where((b) => b.branchId == widget.branchId).toList();

  void _showHeld() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Held বিল (${_visibleHeld.length})',
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                if (_visibleHeld.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text('কোনো held বিল নেই।',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 16)),
                  ),
                ConstrainedBox(
                  constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.55),
                  child: ListView(
                    shrinkWrap: true,
                    children: _visibleHeld
                        .map((bill) => Card(
                              child: ListTile(
                                leading: const Icon(Icons.pause_circle,
                                    color: _orange, size: 32),
                                title: Text(
                                    '${bill.branchName} • ${aed(_heldTotal(bill))}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold)),
                                subtitle: Text(
                                    '${bill.cart.length} ধরনের পণ্য • '
                                    'মোট ${fmtQty(bill.itemQty)} • ${bill.createdAt}'),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    FilledButton(
                                      onPressed: () {
                                        Navigator.pop(sheetContext);
                                        _restoreBill(bill);
                                      },
                                      child: const Text('ফিরিয়ে আনুন'),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline,
                                          color: Colors.red),
                                      tooltip: 'মুছুন',
                                      onPressed: () async {
                                        await _deleteHeld(bill);
                                        setSheetState(() {});
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ))
                        .toList(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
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
        branchId: widget.branchId,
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
      // Auto-print on this branch's printer.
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
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 900;
    // Search + scan stay on top, full width, so the two columns
    // below are purely product (left) and bill (right).
    final searchRow = Padding(
      padding: EdgeInsets.fromLTRB(10, wide ? 12 : 8, 10, 2),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _search,
              decoration: const InputDecoration(
                hintText: 'নাম / barcode দিয়ে খুঁজুন',
                prefixIcon: Icon(Icons.search),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: wide ? 50 : 44,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: _orange,
                padding: EdgeInsets.symmetric(horizontal: wide ? 16 : 10),
              ),
              onPressed: _scan,
              icon: const Icon(Icons.barcode_reader, size: 24),
              label: Text(wide ? 'Scan Barcode' : 'Scan',
                  style: TextStyle(
                      fontSize: wide ? 17 : 15,
                      fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
    final categoryRow = SizedBox(
      height: wide ? 52 : 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        children: [
          ChoiceChip(
            label: Text('সব',
                style: TextStyle(
                    fontSize: wide ? 16 : 14, fontWeight: FontWeight.bold)),
            selected: _category == null,
            selectedColor: _green,
            labelStyle:
                TextStyle(color: _category == null ? Colors.white : _greenDark),
            backgroundColor: Colors.white,
            showCheckmark: false,
            onSelected: (_) => setState(() => _category = null),
          ),
          for (final c in _categories) ...[
            const SizedBox(width: 8),
            ChoiceChip(
              label: Text(c,
                  style: TextStyle(
                      fontSize: wide ? 16 : 14, fontWeight: FontWeight.bold)),
              selected: _category == c,
              selectedColor: _green,
              labelStyle:
                  TextStyle(color: _category == c ? Colors.white : _greenDark),
              backgroundColor: Colors.white,
              showCheckmark: false,
              onSelected: (_) => setState(() => _category = c),
            ),
          ],
        ],
      ),
    );
    final productSide = Column(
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
        categoryRow,
        Expanded(child: _productGrid()),
      ],
    );
    if (wide) {
      return Column(
        children: [
          searchRow,
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: productSide),
                SizedBox(
                  width: 372,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(4, 8, 12, 12),
                    child: _billPanel(),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }
    // Phone portrait: still side by side, like the mockup —
    // product left (~54%), bill right (~46%), each scrolling on
    // its own; the bill never covers the products.
    return Column(
      children: [
        searchRow,
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 54, child: productSide),
              Expanded(
                flex: 46,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(2, 6, 8, 8),
                  child: _billPanel(compact: true),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _productGrid() {
    if (widget.loading && widget.products.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (widget.products.isEmpty) {
      return const Center(
          child: Text('কোনো product নেই। Product ট্যাব থেকে যোগ করুন।',
              style: TextStyle(fontSize: 17)));
    }
    final list = _visible;
    if (list.isEmpty) {
      return const Center(
          child: Text('কোনো product পাওয়া যায়নি।',
              style: TextStyle(fontSize: 17)));
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final columns = w >= 950 ? 4 : (w >= 640 ? 3 : (w >= 330 ? 2 : 1));
        return RefreshIndicator(
          onRefresh: widget.onRefresh,
          child: GridView.builder(
            padding: EdgeInsets.all(columns == 1 ? 8 : 12),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: columns == 1 ? 8 : 12,
              mainAxisSpacing: columns == 1 ? 8 : 12,
              childAspectRatio:
                  columns >= 3 ? 0.82 : (columns == 2 ? 0.74 : 0.88),
            ),
            itemCount: list.length,
            itemBuilder: (context, i) => _productCard(list[i]),
          ),
        );
      },
    );
  }

  Widget _productCard(Product p) {
    final compact = MediaQuery.sizeOf(context).width < 900;
    final qty = widget.qtyOf(p.id);
    final low = p.stock <= 5;
    final badgeColor = p.stock <= 0
        ? Colors.red.shade700
        : (low ? _orange : _green);
    final badgeText = p.stock <= 0
        ? 'Stock নেই'
        : (low
            ? 'Low Stock ${fmtQty(p.stock)}'
            : 'In Stock ${fmtQty(p.stock)}');
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: qty > 0
            ? const BorderSide(color: _green, width: 2.5)
            : BorderSide.none,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: InkWell(
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ProductDetailsPage(
                          product: p,
                          branchId: widget.branchId,
                          qtyOf: widget.qtyOf,
                          setQty: widget.setQty,
                        ),
                      ),
                    ),
                    child: ProductImage(product: p),
                  ),
                ),
                Positioned(
                  left: compact ? 5 : 8,
                  top: compact ? 5 : 8,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(badgeText,
                        style: TextStyle(
                            color: badgeColor,
                            fontWeight: FontWeight.bold,
                            fontSize: compact ? 11 : 13)),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.all(compact ? 6 : 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: compact ? 14 : 16)),
                if (p.category != null && p.category!.trim().isNotEmpty)
                  Text(p.category!.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 13, color: Colors.grey.shade600)),
                Text(p.priceLabel(aed),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: compact ? 14 : 16,
                        fontWeight: FontWeight.bold,
                        color: _greenDark)),
                SizedBox(height: compact ? 4 : 6),
                Center(
                  child: QtyStepper(
                    compact: compact,
                    product: p,
                    qty: qty,
                    onChanged: (q) => widget.setQty(p, q),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _totalRow(String label, String value,
      {bool bold = false, bool compact = false}) {
    final size = compact ? 13.5 : 16.0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Flexible(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: size,
                    fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
          ),
          const SizedBox(width: 6),
          Text(value,
              style: TextStyle(
                  fontSize: size,
                  fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
        ],
      ),
    );
  }

  Widget _billPanel({bool compact = false}) {
    final branchName = branchNameFor(widget.branchId);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: EdgeInsets.all(compact ? 9 : 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text('Current Bill',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: compact ? 16 : 21,
                          fontWeight: FontWeight.bold,
                          color: _greenDark)),
                ),
                SizedBox(width: compact ? 4 : 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: _green.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(branchName,
                      style: TextStyle(
                          color: _greenDark,
                          fontWeight: FontWeight.bold,
                          fontSize: compact ? 11 : 14)),
                ),
                const Spacer(),
                Badge(
                  isLabelVisible: _visibleHeld.isNotEmpty,
                  label: Text('${_visibleHeld.length}'),
                  child: compact
                      ? IconButton(
                          onPressed: _showHeld,
                          tooltip: 'Held বিল',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.pause_circle,
                              color: _orange, size: 24),
                        )
                      : OutlinedButton.icon(
                          onPressed: _showHeld,
                          icon:
                              const Icon(Icons.pause_circle, color: _orange),
                          label: const Text('Held'),
                        ),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  visualDensity: VisualDensity.compact,
                  tooltip: 'বিল খালি করুন',
                  onPressed: widget.cart.isEmpty ? null : _clearBill,
                ),
              ],
            ),
            const Divider(),
            if (_cartProducts.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: compact ? 10 : 14),
                child: Text('বিলে এখনো কিছু নেই — বামে product-এ + চাপুন।',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: compact ? 13.5 : 16)),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 240),
                child: ListView(
                  shrinkWrap: true,
                  children: _cartProducts.map((p) {
                    final qty = widget.qtyOf(p.id);
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(p.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: compact ? 13.5 : 16,
                                        fontWeight: FontWeight.bold)),
                              ),
                              Text(aed(p.amountFor(qty)),
                                  style: TextStyle(
                                      fontSize: compact ? 13.5 : 16,
                                      fontWeight: FontWeight.bold)),
                              IconButton(
                                icon: const Icon(Icons.close, size: 20),
                                tooltip: 'বাদ দিন',
                                visualDensity: VisualDensity.compact,
                                onPressed: () => widget.setQty(p, 0),
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              Flexible(
                                child: Text(p.priceLabel(aed),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        color: Colors.grey.shade700,
                                        fontSize: compact ? 12 : 14)),
                              ),
                              const SizedBox(width: 4),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: QtyStepper(
                                  compact: true,
                                  product: p,
                                  qty: qty,
                                  onChanged: (q) => widget.setQty(p, q),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ),
            const Divider(),
            _totalRow('Subtotal', aed(_subtotal), compact: compact),
            if (compact) ...[
              const Text('Discount',
                  style: TextStyle(fontSize: 13.5)),
              const SizedBox(height: 4),
              SegmentedButton<String>(
                style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    padding: WidgetStatePropertyAll(
                        EdgeInsets.symmetric(horizontal: 4))),
                segments: const [
                  ButtonSegment(value: 'none', label: Text('নেই')),
                  ButtonSegment(value: 'percent', label: Text('%')),
                  ButtonSegment(value: 'amount', label: Text('AED')),
                ],
                selected: {_discountType},
                onSelectionChanged: (s) =>
                    setState(() => _discountType = s.first),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _discount,
                enabled: _discountType != 'none',
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    isDense: true, hintText: 'Discount-এর পরিমাণ'),
                onChanged: (_) => setState(() {}),
              ),
            ] else
              Row(
                children: [
                  const Text('Discount', style: TextStyle(fontSize: 16)),
                  const SizedBox(width: 8),
                  SegmentedButton<String>(
                    style: const ButtonStyle(
                        visualDensity: VisualDensity.compact),
                    segments: const [
                      ButtonSegment(value: 'none', label: Text('নেই')),
                      ButtonSegment(value: 'percent', label: Text('%')),
                      ButtonSegment(value: 'amount', label: Text('AED')),
                    ],
                    selected: {_discountType},
                    onSelectionChanged: (s) =>
                        setState(() => _discountType = s.first),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _discount,
                      enabled: _discountType != 'none',
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      decoration: const InputDecoration(isDense: true),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
            if (_discountAmount > 0)
              _totalRow('Discount বাদ', '- ${aed(_discountAmount)}',
                  compact: compact),
            _totalRow('VAT (5%, দামে সহ)', aed(_vatAmount), compact: compact),
            const SizedBox(height: 8),
            Container(
              padding: EdgeInsets.symmetric(
                  horizontal: compact ? 10 : 14, vertical: compact ? 8 : 10),
              decoration: BoxDecoration(
                color: _green,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('TOTAL',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: compact ? 14 : 17,
                              fontWeight: FontWeight.bold)),
                      Text('Incl. VAT',
                          style: TextStyle(
                              color: Colors.white70,
                              fontSize: compact ? 11 : 13)),
                    ],
                  ),
                  const Spacer(),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(aed(_total),
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: compact ? 21 : 28,
                              fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (compact) ...[
              TextField(
                controller: _cash,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    labelText: 'Cash পেয়েছেন (AED)', isDense: true),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: _change < 0 && _cashValue > 0
                      ? Colors.red.shade50
                      : _green.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Text(
                        _cashValue > 0 && _change < 0
                            ? 'আরও লাগবে'
                            : 'ফেরত (Change)',
                        style: TextStyle(
                            fontSize: 12.5, color: Colors.grey.shade700)),
                    const Spacer(),
                    Text(_cashValue > 0 ? aed(_change.abs()) : aed(0),
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: _change < 0 && _cashValue > 0
                                ? Colors.red.shade700
                                : _greenDark)),
                  ],
                ),
              ),
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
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
                const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: _change < 0 && _cashValue > 0
                          ? Colors.red.shade50
                          : _green.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                            _cashValue > 0 && _change < 0
                                ? 'আরও লাগবে'
                                : 'ফেরত (Change)',
                            style: TextStyle(
                                fontSize: 13, color: Colors.grey.shade700)),
                        Text(
                            _cashValue > 0
                                ? aed(_change.abs())
                                : aed(0),
                            style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                color: _change < 0 && _cashValue > 0
                                    ? Colors.red.shade700
                                    : _greenDark)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final amount in [20, 50, 100, 200])
                  ActionChip(
                    label: Text('$amount',
                        style: TextStyle(
                            fontSize: compact ? 13.5 : 16,
                            fontWeight: FontWeight.bold)),
                    backgroundColor: Colors.white,
                    side: BorderSide(color: Colors.grey.shade400),
                    onPressed: () => setState(
                        () => _cash.text = amount.toStringAsFixed(2)),
                  ),
                ActionChip(
                  label: Text('Exact',
                      style: TextStyle(
                          fontSize: compact ? 13.5 : 16,
                          fontWeight: FontWeight.bold,
                          color: _greenDark)),
                  backgroundColor: _green.withValues(alpha: 0.14),
                  side: BorderSide.none,
                  onPressed: () =>
                      setState(() => _cash.text = _total.toStringAsFixed(2)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: SizedBox(
                    height: compact ? 50 : 58,
                    child: FilledButton.icon(
                      onPressed: _checkingOut ? null : _checkout,
                      icon: Icon(Icons.print, size: compact ? 21 : 26),
                      label: FittedBox(
                        child: Text(
                            _checkingOut
                                ? 'বিল হচ্ছে…'
                                : (compact
                                    ? 'PRINT BILL'
                                    : 'PRINT BILL / বিল করুন'),
                            style: TextStyle(
                                fontSize: compact ? 15 : 19,
                                fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: SizedBox(
                    height: compact ? 50 : 58,
                    child: FilledButton.icon(
                      style:
                          FilledButton.styleFrom(backgroundColor: _orange),
                      onPressed: _holdBill,
                      icon: Icon(Icons.pause_circle, size: compact ? 21 : 26),
                      label: Text('HOLD',
                          style: TextStyle(
                              fontSize: compact ? 15 : 19,
                              fontWeight: FontWeight.bold)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class DashboardPage extends StatefulWidget {
  final Api api;

  /// Admin sees every branch; a branch PIN only its own.
  final bool isAdmin;
  final int? lockedBranchId;

  /// Branch currently selected in the app (report printing
  /// falls back to this branch's printer for "all branches").
  final int currentBranchId;
  const DashboardPage(
      {super.key,
      required this.api,
      required this.currentBranchId,
      this.isAdmin = true,
      this.lockedBranchId});
  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  /// 0 = সব branch (Admin only), else branch id.
  late int _filter = widget.lockedBranchId ?? 0;
  DashboardData? _data;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data =
          await widget.api.fetchDashboard(_filter == 0 ? null : _filter);
      if (mounted) setState(() => _data = data);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String get _filterLabel =>
      _filter == 0 ? 'সব branch' : branchNameFor(_filter);

  String _dayLabel(String date) {
    final dt = DateTime.tryParse(date);
    if (dt == null) return date;
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return '${days[dt.weekday - 1]}\n${dt.day}/${dt.month}';
  }

  Widget _statCard(IconData icon, String label, String value, Color color) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 28),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(label,
                      style: TextStyle(
                          fontSize: 14, color: Colors.grey.shade700)),
                  FittedBox(
                    alignment: Alignment.centerLeft,
                    fit: BoxFit.scaleDown,
                    child: Text(value,
                        style: const TextStyle(
                            fontSize: 26, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionCard(String title, List<Widget> children) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title,
                style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                    color: _greenDark)),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _chart(List<DaySales> days) {
    if (days.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Text('বিক্রির তথ্য নেই।', textAlign: TextAlign.center),
      );
    }
    final maxSales =
        days.map((d) => d.sales).fold(0.0, (a, b) => a > b ? a : b);
    return SizedBox(
      height: 210,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < days.length; i++)
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    days[i].sales > 0
                        ? days[i].sales.toStringAsFixed(0)
                        : '0',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: i == days.length - 1
                            ? _orange
                            : Colors.grey.shade700),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    width: 34,
                    height: maxSales <= 0
                        ? 6
                        : 8 + 130 * (days[i].sales / maxSales),
                    decoration: BoxDecoration(
                      color: i == days.length - 1 ? _orange : _green,
                      borderRadius:
                          const BorderRadius.vertical(top: Radius.circular(6)),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(_dayLabel(days[i].date),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  void _showRecentBill(RecentBill bill) {
    // Recent bills carry no items, so show the facts only —
    // never invent a receipt from them.
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Receipt No ${bill.receiptNo}'),
        content: Text(
          'Branch: ${bill.branchName}\n'
          'মোট: ${aed(bill.total)}\n'
          'পণ্য: ${fmtQty(bill.itemCount)}\n'
          'সময়: ${bill.createdAt}\n\n'
          'পূর্ণ receipt দেখতে বিক্রি ট্যাব থেকে ওই branch-এর বিল খুলুন।',
          style: const TextStyle(fontSize: 16),
        ),
        actions: [
          FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('ঠিক আছে')),
        ],
      ),
    );
  }

  String _reportText(DashboardData data) {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final t = data.today;
    final b = StringBuffer();
    b.writeln('TARIQ HUSSAN GROCERY');
    b.writeln('SAJJA, SHARJAH, U.A.E');
    b.writeln('MOB: 055 2918560');
    b.writeln('TRN:100054762800003');
    b.writeln('DAY END REPORT');
    b.writeln('Branch: $_filterLabel');
    b.writeln(
        'Date: ${two(now.day)}/${two(now.month)}/${now.year}');
    b.writeln('-' * 32);
    b.writeln('Sales (AED)      ${t.sales.toStringAsFixed(2)}');
    b.writeln('Bills            ${t.bills}');
    b.writeln('Items            ${fmtQty(t.items)}');
    b.writeln('VAT 5% (AED)     ${t.vat.toStringAsFixed(2)}');
    b.writeln('Cash (AED)       ${t.cash.toStringAsFixed(2)}');
    b.writeln('Profit (AED)     ${t.profit.toStringAsFixed(2)}');
    b.writeln('-' * 32);
    return b.toString();
  }

  void _showReport(DashboardData data) {
    final text = _reportText(data);
    final printerBranch = _filter == 0 ? widget.currentBranchId : _filter;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('দিন শেষের report'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              SelectableText(text,
                  style: const TextStyle(
                      fontFamily: 'monospace', fontSize: 14)),
              Text(
                  'Print হবে ${branchNameFor(printerBranch)} branch-এর printer-এ।',
                  style: TextStyle(color: Colors.grey.shade700)),
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () =>
                Share.share(text, subject: 'Day end report — $_filterLabel'),
            icon: const Icon(Icons.share),
            label: const Text('Share'),
          ),
          FilledButton.icon(
            onPressed: () async {
              final settings = await PrinterSettings.load(printerBranch);
              final error = await PrinterService.printText(text, settings);
              if (dialogContext.mounted) {
                showMsg(dialogContext,
                    error ?? 'Report print হয়েছে।');
              }
            },
            icon: const Icon(Icons.print),
            label: const Text('Print'),
          ),
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('বন্ধ')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Dashboard',
                        style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                            color: _greenDark)),
                    Text('আজকের হিসাব এক নজরে',
                        style: TextStyle(fontSize: 14)),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.refresh, size: 28),
                tooltip: 'আবার load করুন',
                onPressed: _loading ? null : _load,
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (!widget.isAdmin)
            Align(
              alignment: Alignment.centerLeft,
              child: LockedBranchChip(
                  branchName: branchNameFor(_filter)),
            )
          else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final entry in [
                  (0, 'সব branch'),
                  for (final b in kBranches) (b.id, b.name),
                ]) ...[
                  ChoiceChip(
                    label: Text(entry.$2,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                    selected: _filter == entry.$1,
                    selectedColor: _green,
                    labelStyle: TextStyle(
                        color:
                            _filter == entry.$1 ? Colors.white : _greenDark),
                    backgroundColor: Colors.white,
                    showCheckmark: false,
                    onSelected: (_) {
                      setState(() => _filter = entry.$1);
                      _load();
                    },
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (_loading && data == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 60),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null && data == null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Text(_error!,
                        textAlign: TextAlign.center,
                        style:
                            const TextStyle(fontSize: 16, color: Colors.red)),
                    const SizedBox(height: 12),
                    FilledButton(
                        onPressed: _load, child: const Text('আবার চেষ্টা')),
                  ],
                ),
              ),
            )
          else if (data != null) ...[
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 900 ? 4 : 2;
                final cardWidth =
                    (constraints.maxWidth - (columns - 1) * 12) / columns;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                        width: cardWidth,
                        child: _statCard(Icons.trending_up, 'আজকের বিক্রি',
                            aed(data.today.sales), _green)),
                    SizedBox(
                        width: cardWidth,
                        child: _statCard(Icons.receipt_long, 'আজকের বিল',
                            '${data.today.bills}', _orange)),
                    SizedBox(
                        width: cardWidth,
                        child: _statCard(Icons.savings, 'আজকের লাভ',
                            aed(data.today.profit), _green)),
                    SizedBox(
                        width: cardWidth,
                        child: _statCard(
                            Icons.warning_amber,
                            'Low stock',
                            '${data.lowStock.length} টি',
                            Colors.red.shade600)),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
            _sectionCard('শেষ ৭ দিনের বিক্রি (AED)', [_chart(data.last7Days)]),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                final topCard = _sectionCard('Top product (আজ)', [
                  if (data.topProducts.isEmpty)
                    const Text('আজ এখনো বিক্রি হয়নি।'),
                  for (final p in data.topProducts)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.star, color: _orange),
                      title: Text(p.name,
                          style:
                              const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle:
                          Text('${fmtQty(p.qty)} ${p.unitLabel} বিক্রি'),
                      trailing: Text(aed(p.amount),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, color: _greenDark)),
                    ),
                ]);
                final expiryCard = _sectionCard('মেয়াদ alert', [
                  if (data.expiryAlerts.isEmpty)
                    const Text('মেয়াদ নিয়ে সতর্কতা নেই। ✅'),
                  for (final e in data.expiryAlerts)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.event_busy,
                          color: e.daysLeft <= 7
                              ? Colors.red.shade700
                              : _orange),
                      title: Text(e.name,
                          style:
                              const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text(
                          'মেয়াদ ${e.expiryDate} • Stock ${fmtQty(e.stock)}'),
                      trailing: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: (e.daysLeft <= 7
                                  ? Colors.red.shade700
                                  : _orange)
                              .withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                            e.daysLeft < 0
                                ? 'মেয়াদ শেষ'
                                : '${e.daysLeft} দিন',
                            style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: e.daysLeft <= 7
                                    ? Colors.red.shade700
                                    : _orange)),
                      ),
                    ),
                ]);
                if (constraints.maxWidth >= 900) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: topCard),
                      const SizedBox(width: 14),
                      Expanded(child: expiryCard),
                    ],
                  );
                }
                return Column(
                  children: [
                    topCard,
                    const SizedBox(height: 14),
                    expiryCard,
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
            _sectionCard('Low stock', [
              if (data.lowStock.isEmpty) const Text('Low stock নেই। ✅'),
              for (final item in data.lowStock)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.inventory_2,
                      color: item.stock <= 0
                          ? Colors.red.shade700
                          : _orange),
                  title: Text(item.name,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(item.branchName.isEmpty
                      ? 'Stock ${fmtQty(item.stock)} ${item.unitWord}'
                      : '${item.branchName} • Stock ${fmtQty(item.stock)} ${item.unitWord}'),
                ),
            ]),
            const SizedBox(height: 14),
            _sectionCard('সাম্প্রতিক বিল', [
              if (data.recentBills.isEmpty) const Text('এখনো কোনো বিল নেই।'),
              for (final bill in data.recentBills)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.receipt_long, color: _green),
                  title: Text(
                      'Receipt No ${bill.receiptNo} — ${aed(bill.total)}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(
                      '${bill.branchName} • ${fmtQty(bill.itemCount)} পণ্য • ${bill.createdAt}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _showRecentBill(bill),
                ),
            ]),
            const SizedBox(height: 16),
            SizedBox(
              height: 56,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: _orange),
                onPressed: () => _showReport(data),
                icon: const Icon(Icons.summarize, size: 26),
                label: const Text('দিন শেষের report',
                    style:
                        TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ],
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
      appBar: AppBar(
          title: Text('Receipt No ${sale.receiptNo} • ${sale.branchName}')),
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
                final settings =
                    await PrinterSettings.load(sale.branchId);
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
  final int branchId;

  /// Admin only: add/edit buttons. Branch users can only view.
  final bool canEdit;
  final List<Product> products;
  final double Function(int id) qtyOf;
  final void Function(Product p, double qty) setQty;
  final bool loading;
  final String? offlineMessage;
  final Future<void> Function() onRefresh;
  const ProductsPage({
    super.key,
    required this.api,
    required this.branchId,
    this.canEdit = true,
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
          branchId: widget.branchId,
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
      floatingActionButton: widget.canEdit
          ? FloatingActionButton.extended(
              backgroundColor: _orange,
              foregroundColor: Colors.white,
              onPressed: () => _openForm(),
              icon: const Icon(Icons.add),
              label:
                  const Text('নতুন product', style: TextStyle(fontSize: 17)),
            )
          : null,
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
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                  'Branch: ${branchNameFor(widget.branchId)} — product ও stock সব দোকানে একই',
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: _greenDark)),
            ),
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
                                trailing: widget.canEdit
                                    ? IconButton(
                                        icon:
                                            const Icon(Icons.edit, size: 28),
                                        tooltip: 'সম্পাদনা',
                                        onPressed: () =>
                                            _openForm(product: p),
                                      )
                                    : const Icon(Icons.lock_outline,
                                        size: 24, color: Colors.grey),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => ProductDetailsPage(
                                      product: p,
                                      branchId: widget.branchId,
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
  final int branchId;
  final List<Product> products;
  final Product? product;
  final String? initialBarcode;
  const ProductFormPage({
    super.key,
    required this.api,
    required this.branchId,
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

  Future<Uint8List?> _pickBytes({bool preserveOriginal = false}) async {
    final source = await _chooseSource();
    if (source == null) return null;
    // The main product photo may already have a white background made
    // by the user, so keep its bytes exactly as picked: no resizing
    // and no re-compression. Label photos keep the smaller size.
    final file = preserveOriginal
        ? await _picker.pickImage(source: source)
        : await _picker.pickImage(
            source: source,
            maxWidth: 1600,
            maxHeight: 1600,
            imageQuality: 85,
          );
    if (file == null) return null;
    return file.readAsBytes();
  }

  Future<void> _pickMain() async {
    final bytes = await _pickBytes(preserveOriginal: true);
    if (bytes == null || !mounted) return;
    setState(() => _busy = true);
    Uint8List white;
    try {
      white = await compute(whitenBackground, bytes);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    // Let the user choose. The original photo is the default: the
    // user prepares the white background himself before uploading,
    // so his image must be saved unchanged unless he taps the
    // whitened option.
    final useWhite = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('কোন ছবিটা রাখবেন?'),
        content: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: InkWell(
                onTap: () => Navigator.pop(context, false),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.memory(bytes, height: 140, fit: BoxFit.contain),
                    const SizedBox(height: 6),
                    const Text('আসল ছবি (কোনো বদল নয়)',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: InkWell(
                onTap: () => Navigator.pop(context, true),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.memory(white, height: 140, fit: BoxFit.contain),
                    const SizedBox(height: 6),
                    const Text('সাদা background',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('সাদা background'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('আসল ছবি (কোনো বদল নয়)'),
          ),
        ],
      ),
    );
    if (useWhite == null || !mounted) return;
    setState(() {
      _mainBytes = useWhite ? white : bytes;
      _mainUrl = null;
    });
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
        // No main photo: use the front photo unchanged as main.
        // The user prepares the white background himself, so the
        // app must not alter his image on its own.
        mainUrl = await widget.api.uploadPhoto(_frontBytes!, 'main.jpg');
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
        branchId: widget.branchId,
      );
      if (!mounted) return;
      showMsg(context, 'Product save হয়েছে — সব দোকানে একই stock দেখাবে।');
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
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: _green.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
                'Product ও stock সব দোকানে (Main, Branch 1, Foodstuff) একই যাবে',
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: _greenDark)),
          ),
          const SizedBox(height: 14),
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
                      labelText: 'Stock — সব দোকানে একই '
                          '(${_unitType == 'kg' ? 'কেজি' : 'পিস'})'),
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
  final int branchId;
  final List<Product> products;
  final double Function(int id) qtyOf;
  final void Function(Product p, double qty) setQty;
  final Future<void> Function() onRefresh;
  const ExpiryPage({
    super.key,
    required this.branchId,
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
                          product: p,
                          branchId: branchId,
                          qtyOf: qtyOf,
                          setQty: setQty),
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
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Text('Branch: ${branchNameFor(branchId)} — মেয়াদ ও stock',
                style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: _greenDark)),
          ),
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
  final int branchId;
  final List<Sale> sales;
  final bool loading;
  final String? message;
  final Future<void> Function() onRefresh;
  const SalesPage({
    super.key,
    required this.branchId,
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
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Text('বিক্রি — Branch: ${branchNameFor(branchId)}',
                style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: _greenDark)),
          ),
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
                      '${s.branchName} • ${s.createdAt} • ${fmtQty(s.itemCount)} পণ্য'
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

  /// Branch selected in the app; its printer is shown first.
  final int branchId;

  /// Who logged in (v4): admin manages all 4 PINs and every
  /// branch's printer; a branch user only its own PIN/printer.
  final String role;
  final int? authBranchId;
  final String displayName;
  final VoidCallback onLogout;
  const SettingsPage(
      {super.key,
      required this.api,
      required this.branchId,
      this.role = 'admin',
      this.authBranchId,
      this.displayName = 'Admin',
      required this.onLogout});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _busy = false;
  Map<String, bool> _pinStatus = {};
  PrinterSettings _printer = const PrinterSettings();
  late int _printerBranch = widget.branchId;
  List<dynamic> _devices = [];
  bool _loadingDevices = false;
  bool _printingTest = false;

  bool get _isAdmin => widget.role == 'admin';

  /// PIN rows this user may manage.
  List<PinTarget> get _pinTargets => _isAdmin
      ? kPinTargets
      : kPinTargets
          .where((t) => t.branchId == widget.authBranchId)
          .toList();

  @override
  void initState() {
    super.initState();
    _loadPrinter();
    _loadPinStatus();
  }

  Future<void> _loadPinStatus() async {
    try {
      final status = await widget.api.fetchPinStatus();
      if (mounted) setState(() => _pinStatus = status);
    } catch (_) {
      // Status is a hint only; setting a PIN still works.
    }
  }

  Future<void> _loadPrinter() async {
    final settings = await PrinterSettings.load(_printerBranch);
    if (mounted) setState(() => _printer = settings);
  }

  Future<void> _savePrinter(PrinterSettings settings) async {
    setState(() => _printer = settings);
    await settings.save(_printerBranch);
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

  /// Set/change one PIN. The caller proves who they are with
  /// their own current PIN (Admin PIN for admin, own PIN for a
  /// branch user); the server enforces the same rule.
  Future<void> _setPin(PinTarget target) async {
    final current = TextEditingController();
    final newPin = TextEditingController();
    final isSet = _pinStatus[target.key] == true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${target.label}-এর PIN ${isSet ? 'বদলান' : 'বসান'}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _isAdmin
                  ? 'আপনার Admin PIN দিয়ে নিশ্চিত করুন।'
                  : 'আপনার বর্তমান PIN দিয়ে নিশ্চিত করুন।',
              style: const TextStyle(fontSize: 15),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: current,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                  labelText: _isAdmin ? 'Admin PIN' : 'বর্তমান PIN'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: newPin,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                  labelText:
                      '${target.label}-এর নতুন PIN (কমপক্ষে 4 সংখ্যা)'),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('বাতিল')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('PIN বসান')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (current.text.trim().isEmpty || newPin.text.trim().length < 4) {
      showMsg(context, 'বর্তমান PIN ও কমপক্ষে 4 সংখ্যার নতুন PIN দিন।');
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.api.changePin(current.text.trim(), newPin.text.trim(),
          target: target.key);
      if (!mounted) return;
      setState(() => _pinStatus = {..._pinStatus, target.key: true});
      showMsg(context,
          '${target.label}-এর PIN বসে গেছে। ওই PIN দিয়ে শুধু ${target.label}-এই ঢোকা যাবে।');
      _loadPinStatus();
    } on ApiException catch (e) {
      if (mounted) showMsg(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _pinRow(PinTarget target) {
    final isSet = _pinStatus[target.key] == true;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 5),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor:
              target.key == 'admin' ? _orange : _green,
          child: Icon(
              target.key == 'admin'
                  ? Icons.admin_panel_settings
                  : Icons.storefront,
              color: Colors.white),
        ),
        title: Text('${target.label} PIN',
            style: const TextStyle(
                fontSize: 18, fontWeight: FontWeight.bold)),
        subtitle: Text(isSet
            ? 'PIN বসানো আছে'
            : 'PIN বসানো হয়নি — এই জায়গায় এখনো ঢোকা যাবে না'),
        trailing: FilledButton(
          onPressed: _busy ? null : () => _setPin(target),
          child: Text(isSet ? 'বদলান' : 'বসান'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            margin: EdgeInsets.zero,
            color: _green,
            child: ListTile(
              leading: const Icon(Icons.person, color: Colors.white, size: 32),
              title: Text(widget.displayName,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold)),
              subtitle: Text(
                  _isAdmin
                      ? 'Admin — সব branch দেখা যাবে'
                      : '${widget.displayName} branch — শুধু এই branch',
                  style: const TextStyle(color: Colors.white70)),
            ),
          ),
          const SizedBox(height: 20),
          Text(_isAdmin ? 'PIN ব্যবস্থা (৪টা জায়গা)' : 'আমার PIN',
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(
              _isAdmin
                  ? 'প্রতিটা জায়গার আলাদা PIN। যার PIN, সে শুধু ওই '
                      'জায়গাতেই যাবে।'
                  : 'নিজের branch-এর PIN বদলাতে পারবেন।',
              style: const TextStyle(fontSize: 15)),
          const SizedBox(height: 8),
          for (final target in _pinTargets) _pinRow(target),
          const Divider(height: 48),
          Text(
              'Printer — Branch: ${branchNameFor(_printerBranch)} '
              '(Bluetooth thermal)',
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (_isAdmin) ...[
            const Text(
                'প্রতিটা branch-এর printer আলাদা save হয়। কোন branch-এর '
                'printer বসাবেন বেছে নিন:'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final b in kBranches)
                  ChoiceChip(
                    label: Text(b.name,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                    selected: _printerBranch == b.id,
                    selectedColor: _green,
                    labelStyle: TextStyle(
                        color:
                            _printerBranch == b.id ? Colors.white : _greenDark),
                    backgroundColor: Colors.white,
                    showCheckmark: false,
                    onSelected: (_) {
                      setState(() => _printerBranch = b.id);
                      _loadPrinter();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          Text(_printer.mac == null
              ? '${branchNameFor(_printerBranch)} branch-এর কোনো printer বাছাই করা নেই। Printer আগে ফোনের Bluetooth settings থেকে pair করুন, তারপর এখানে বেছে নিন।'
              : '${branchNameFor(_printerBranch)} branch-এর printer: ${_printer.name ?? ''} (${_printer.mac})'),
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
              'Tariq Hussan POS v2.1.0\nServer: grocery.droplomart.com/pos'),
        ],
      ),
    );
  }
}
