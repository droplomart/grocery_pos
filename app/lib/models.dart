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
      );
}
