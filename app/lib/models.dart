/// Repair legacy image URLs saved when the server config had no
/// base_url: "/uploads/..." or "uploads/..." become full
/// https://grocery.droplomart.com/pos/uploads/... URLs.
String? normalizeImageUrl(String? url) {
  if (url == null) return null;
  final u = url.trim();
  if (u.isEmpty) return null;
  const host = 'https://grocery.droplomart.com';
  if (u.startsWith('//')) return 'https:$u';
  if (u.startsWith('http://') || u.startsWith('https://')) {
    final uri = Uri.tryParse(u);
    if (uri != null && uri.path.startsWith('/uploads/')) {
      return uri.replace(path: '/pos${uri.path}').toString();
    }
    return u;
  }
  final path = u.startsWith('/') ? u : '/$u';
  if (path.startsWith('/uploads/')) return '$host/pos$path';
  if (path.startsWith('/pos/')) return '$host$path';
  return '$host/pos$path';
}

/// One shop branch. Product list AND stock are shared by all
/// shops (Admin sets one stock); sales, receipt numbers and the
/// chosen printer are per branch.
class Branch {
  final int id;
  final String name;
  const Branch(this.id, this.name);
}

/// The 3 branches: 1=Main, 2=Branch 1, 3=Foodstuff.
const List<Branch> kBranches = [
  Branch(1, 'Main'),
  Branch(2, 'Branch 1'),
  Branch(3, 'Foodstuff'),
];

Branch branchById(int id) =>
    kBranches.firstWhere((b) => b.id == id, orElse: () => kBranches.first);

String branchNameFor(int id) => branchById(id).name;

/// Who is logged in, decided by which PIN was given (v4):
/// Admin PIN = every branch; a branch PIN = only that branch.
class AuthSession {
  final String token;
  final String role; // 'admin' | 'branch'
  final int? branchId; // null for admin
  final String displayName; // 'Admin' | 'Main' | 'Branch 1' | 'Foodstuff'
  const AuthSession({
    required this.token,
    required this.role,
    required this.branchId,
    required this.displayName,
  });

  bool get isAdmin => role == 'admin';

  factory AuthSession.fromJson(Map<String, dynamic> j) {
    final role = (j['role'] as String?) == 'branch' ? 'branch' : 'admin';
    final branchId = j['branch_id'] is num
        ? (j['branch_id'] as num).toInt()
        : null;
    return AuthSession(
      token: j['token'] as String,
      role: role,
      branchId: role == 'branch' ? branchId : null,
      displayName: (j['display_name'] as String?) ??
          (role == 'admin'
              ? 'Admin'
              : branchNameFor(branchId ?? 1)),
    );
  }
}

/// One PIN that can be set in Settings (Admin + 3 branches).
class PinTarget {
  final String key; // admin | branch_1 | branch_2 | branch_3
  final String label;
  final int? branchId;
  const PinTarget(this.key, this.label, this.branchId);
}

const List<PinTarget> kPinTargets = [
  PinTarget('admin', 'Admin', null),
  PinTarget('branch_1', 'Main', 1),
  PinTarget('branch_2', 'Branch 1', 2),
  PinTarget('branch_3', 'Foodstuff', 3),
];

double _asDouble(Object? v) =>
    v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0);
int _asInt(Object? v) =>
    v is num ? v.toInt() : (int.tryParse('${v ?? ''}') ?? 0);

/// Format a quantity: whole numbers without decimals, else trimmed.
String fmtQty(double v) {
  if (v == v.roundToDouble()) return v.toInt().toString();
  return v.toStringAsFixed(3).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
}

class Product {
  final int id;
  final String? barcode;
  final String name;
  final String? category;
  final String? description;
  final double purchasePrice;
  final double sellingPrice;

  /// 'piece' | 'bundle' | 'kg'
  final String unitType;
  final int? bundleQty;
  final double? bundlePrice;
  final double stock;
  final String? expiryDate;
  final String? imageUrl;
  final String? frontImageUrl;
  final String? backImageUrl;

  /// Branch the list was fetched for; stock itself is shared.
  final int branchId;
  final String branchName;

  const Product({
    required this.id,
    required this.name,
    this.barcode,
    this.category,
    this.description,
    this.purchasePrice = 0,
    this.sellingPrice = 0,
    this.unitType = 'piece',
    this.bundleQty,
    this.bundlePrice,
    this.stock = 0,
    this.expiryDate,
    this.imageUrl,
    this.frontImageUrl,
    this.backImageUrl,
    this.branchId = 1,
    this.branchName = 'Main',
  });

  bool get isKg => unitType == 'kg';
  bool get isBundle => unitType == 'bundle';

  /// Step for the +/- buttons: bundle jumps by bundle size,
  /// kg by 100 grams, piece by 1.
  double get qtyStep =>
      isKg ? 0.1 : (isBundle ? (bundleQty ?? 1).toDouble() : 1.0);

  /// Effective price per piece (bundle) or per kg / piece.
  double get unitPrice => isBundle && (bundleQty ?? 0) > 0
      ? (bundlePrice ?? 0) / bundleQty!
      : sellingPrice;

  double amountFor(double qty) =>
      (unitPrice * qty * 100).round() / 100;

  String get unitWord => isKg ? 'কেজি' : 'পিস';

  String priceLabel(String Function(double) aed) {
    if (isBundle) return '${bundleQty ?? 1} পিস ${aed(bundlePrice ?? 0)}';
    if (isKg) return '${aed(sellingPrice)} / কেজি';
    return aed(sellingPrice);
  }

  String get stockLabel => 'Stock ${fmtQty(stock)} $unitWord';

  double get profit => isBundle
      ? unitPrice - purchasePrice
      : sellingPrice - purchasePrice;

  DateTime? get expiry {
    if (expiryDate == null) return null;
    return DateTime.tryParse(expiryDate!);
  }

  /// Whole days from today (local date) until expiry; negative = expired.
  int? get daysToExpiry {
    final e = expiry;
    if (e == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(e.year, e.month, e.day);
    return day.difference(today).inDays;
  }

  factory Product.fromJson(Map<String, dynamic> j) => Product(
        id: (j['id'] as num).toInt(),
        barcode: j['barcode'] as String?,
        name: (j['name'] ?? '') as String,
        category: j['category'] as String?,
        description: j['description'] as String?,
        purchasePrice: (j['purchase_price'] as num? ?? 0).toDouble(),
        sellingPrice: (j['selling_price'] as num? ?? 0).toDouble(),
        unitType: (j['unit_type'] as String?) ?? 'piece',
        bundleQty: (j['bundle_qty'] as num?)?.toInt(),
        bundlePrice: (j['bundle_price'] as num?)?.toDouble(),
        stock: (j['stock'] as num? ?? 0).toDouble(),
        expiryDate: j['expiry_date'] as String?,
        imageUrl: normalizeImageUrl(j['image_url'] as String?),
        frontImageUrl: normalizeImageUrl(j['front_image_url'] as String?),
        backImageUrl: normalizeImageUrl(j['back_image_url'] as String?),
        branchId: _asInt(j['branch_id'] ?? 1),
        branchName: (j['branch_name'] as String?) ??
            branchNameFor(_asInt(j['branch_id'] ?? 1)),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'barcode': barcode,
        'name': name,
        'category': category,
        'description': description,
        'purchase_price': purchasePrice,
        'selling_price': sellingPrice,
        'unit_type': unitType,
        'bundle_qty': bundleQty,
        'bundle_price': bundlePrice,
        'stock': stock,
        'expiry_date': expiryDate,
        'image_url': imageUrl,
        'front_image_url': frontImageUrl,
        'back_image_url': backImageUrl,
        'branch_id': branchId,
        'branch_name': branchName,
      };
}

class SaleItem {
  final int? productId;
  final String name;
  final double qty;
  final String unitLabel;
  final double price;
  final double amount;

  const SaleItem({
    this.productId,
    required this.name,
    required this.qty,
    this.unitLabel = 'পিস',
    required this.price,
    required this.amount,
  });

  factory SaleItem.fromJson(Map<String, dynamic> j) => SaleItem(
        productId: (j['product_id'] as num?)?.toInt(),
        name: (j['name'] ?? '') as String,
        qty: (j['qty'] as num? ?? 0).toDouble(),
        unitLabel: (j['unit_label'] as String?) ?? 'পিস',
        price: (j['price'] as num? ?? 0).toDouble(),
        amount: (j['amount'] as num? ?? 0).toDouble(),
      );
}

class Sale {
  final int id;
  final int receiptNo;
  final double subtotal;
  final String discountType;
  final double discountValue;
  final double discountAmount;
  final double total;
  final double vatNet;
  final double vatAmount;
  final double cashReceived;
  final double changeAmount;
  final double itemCount;
  final String createdAt;
  final List<SaleItem> items;
  final int branchId;
  final String branchName;

  const Sale({
    required this.id,
    required this.receiptNo,
    required this.subtotal,
    required this.discountType,
    required this.discountValue,
    required this.discountAmount,
    required this.total,
    required this.vatNet,
    required this.vatAmount,
    required this.cashReceived,
    required this.changeAmount,
    required this.itemCount,
    required this.createdAt,
    required this.items,
    this.branchId = 1,
    this.branchName = 'Main',
  });

  factory Sale.fromJson(Map<String, dynamic> j) => Sale(
        id: (j['id'] as num).toInt(),
        receiptNo: (j['receipt_no'] as num? ?? 0).toInt(),
        subtotal: (j['subtotal'] as num? ?? 0).toDouble(),
        discountType: (j['discount_type'] ?? 'none') as String,
        discountValue: (j['discount_value'] as num? ?? 0).toDouble(),
        discountAmount: (j['discount_amount'] as num? ?? 0).toDouble(),
        total: (j['total'] as num? ?? 0).toDouble(),
        vatNet: (j['vat_net'] as num? ?? 0).toDouble(),
        vatAmount: (j['vat_amount'] as num? ?? 0).toDouble(),
        cashReceived: (j['cash_received'] as num? ?? 0).toDouble(),
        changeAmount: (j['change_amount'] as num? ?? 0).toDouble(),
        itemCount: (j['item_count'] as num? ?? 0).toDouble(),
        createdAt: (j['created_at'] ?? '') as String,
        items: ((j['items'] as List?) ?? [])
            .map((e) => SaleItem.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        // Old sales have no branch: they belong to Main.
        branchId: _asInt(j['branch_id'] ?? 1),
        branchName: (j['branch_name'] as String?) ??
            branchNameFor(_asInt(j['branch_id'] ?? 1)),
      );
}

// ---- Dashboard (GET dashboard.php) ----

class DashboardToday {
  final double sales;
  final int bills;
  final double profit;
  final double vat;
  final double cash;
  final double items;
  const DashboardToday({
    this.sales = 0,
    this.bills = 0,
    this.profit = 0,
    this.vat = 0,
    this.cash = 0,
    this.items = 0,
  });
  factory DashboardToday.fromJson(Map<String, dynamic> j) => DashboardToday(
        sales: _asDouble(j['sales']),
        bills: _asInt(j['bills']),
        profit: _asDouble(j['profit']),
        vat: _asDouble(j['vat']),
        cash: _asDouble(j['cash']),
        items: _asDouble(j['items']),
      );
}

class DaySales {
  final String date;
  final double sales;
  final int bills;
  const DaySales({required this.date, this.sales = 0, this.bills = 0});
  factory DaySales.fromJson(Map<String, dynamic> j) => DaySales(
        date: (j['date'] ?? '') as String,
        sales: _asDouble(j['sales']),
        bills: _asInt(j['bills']),
      );
}

class TopProduct {
  final String name;
  final double qty;
  final double amount;
  final String unitLabel;
  const TopProduct({
    required this.name,
    this.qty = 0,
    this.amount = 0,
    this.unitLabel = '',
  });
  factory TopProduct.fromJson(Map<String, dynamic> j) => TopProduct(
        name: (j['name'] ?? '') as String,
        qty: _asDouble(j['qty']),
        amount: _asDouble(j['amount']),
        unitLabel: (j['unit_label'] as String?) ?? '',
      );
}

class LowStockItem {
  final int id;
  final String name;
  final double stock;
  final String unitWord;
  final String branchName;
  const LowStockItem({
    required this.id,
    required this.name,
    this.stock = 0,
    this.unitWord = '',
    this.branchName = '',
  });
  factory LowStockItem.fromJson(Map<String, dynamic> j) => LowStockItem(
        id: _asInt(j['id']),
        name: (j['name'] ?? '') as String,
        stock: _asDouble(j['stock']),
        unitWord: (j['unit_word'] as String?) ?? '',
        branchName: (j['branch_name'] as String?) ?? '',
      );
}

class ExpiryAlert {
  final int id;
  final String name;
  final String expiryDate;
  final int daysLeft;
  final double stock;
  const ExpiryAlert({
    required this.id,
    required this.name,
    this.expiryDate = '',
    this.daysLeft = 0,
    this.stock = 0,
  });
  factory ExpiryAlert.fromJson(Map<String, dynamic> j) => ExpiryAlert(
        id: _asInt(j['id']),
        name: (j['name'] ?? '') as String,
        expiryDate: (j['expiry_date'] ?? '') as String,
        daysLeft: _asInt(j['days_left']),
        stock: _asDouble(j['stock']),
      );
}

/// A recent bill summary. It carries no items, so no receipt
/// can be rebuilt from it — show the facts only.
class RecentBill {
  final int id;
  final int receiptNo;
  final int branchId;
  final String branchName;
  final double total;
  final double itemCount;
  final String createdAt;
  const RecentBill({
    required this.id,
    this.receiptNo = 0,
    this.branchId = 1,
    this.branchName = 'Main',
    this.total = 0,
    this.itemCount = 0,
    this.createdAt = '',
  });
  factory RecentBill.fromJson(Map<String, dynamic> j) => RecentBill(
        id: _asInt(j['id']),
        receiptNo: _asInt(j['receipt_no']),
        branchId: _asInt(j['branch_id'] ?? 1),
        branchName: (j['branch_name'] as String?) ??
            branchNameFor(_asInt(j['branch_id'] ?? 1)),
        total: _asDouble(j['total']),
        itemCount: _asDouble(j['item_count']),
        createdAt: (j['created_at'] ?? '') as String,
      );
}

class DashboardData {
  /// 0 = all branches combined.
  final int branchId;
  final String branchName;
  final DashboardToday today;
  final List<DaySales> last7Days;
  final List<TopProduct> topProducts;
  final List<LowStockItem> lowStock;
  final List<ExpiryAlert> expiryAlerts;
  final List<RecentBill> recentBills;
  const DashboardData({
    this.branchId = 0,
    this.branchName = '',
    this.today = const DashboardToday(),
    this.last7Days = const [],
    this.topProducts = const [],
    this.lowStock = const [],
    this.expiryAlerts = const [],
    this.recentBills = const [],
  });

  static List<T> _list<T>(Object? v, T Function(Map<String, dynamic>) f) =>
      ((v as List?) ?? [])
          .map((e) => f(Map<String, dynamic>.from(e as Map)))
          .toList();

  factory DashboardData.fromJson(Map<String, dynamic> j) => DashboardData(
        branchId: _asInt(j['branch_id']),
        branchName: (j['branch_name'] as String?) ?? '',
        today: j['today'] is Map
            ? DashboardToday.fromJson(
                Map<String, dynamic>.from(j['today'] as Map))
            : const DashboardToday(),
        last7Days: _list(j['last_7_days'], DaySales.fromJson),
        topProducts: _list(j['top_products'], TopProduct.fromJson),
        lowStock: _list(j['low_stock'], LowStockItem.fromJson),
        expiryAlerts: _list(j['expiry_alerts'], ExpiryAlert.fromJson),
        recentBills: _list(j['recent_bills'], RecentBill.fromJson),
      );
}
