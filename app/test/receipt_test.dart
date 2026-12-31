import 'package:flutter_test/flutter_test.dart';
import 'package:grocery_pos/models.dart';
import 'package:grocery_pos/receipt.dart';

void main() {
  unitTests();
  branchTests();
  test('receipt matches tax invoice format', () {
    const sale = Sale(
      id: 1,
      receiptNo: 1000,
      subtotal: 1.00,
      discountType: 'none',
      discountValue: 0,
      discountAmount: 0,
      total: 1.00,
      vatNet: 0.95,
      vatAmount: 0.05,
      cashReceived: 1.00,
      changeAmount: 0,
      itemCount: 1,
      createdAt: '2026-12-31 18:39:00',
      items: [
        SaleItem(name: 'Food Items', qty: 1, price: 1.00, amount: 1.00),
      ],
    );
    final text = buildReceiptText(sale);
    expect(text, contains('TAX INVOICE'));
    expect(text, contains('TARIQ HUSSAN GROCERY'));
    expect(text, contains('TRN:100054762800003'));
    expect(text, contains('RECEIPT NO'));
    expect(text, contains('1000'));
    expect(text, contains('Clerk: Clerk01'));
    expect(text, contains('MachNo:0001'));
    expect(text, contains('VAT Net sales'));
    expect(text, contains('0.95'));
    expect(text, contains('***** THANK YOU *****'));
  });
}

void unitTests() {
  test('bundle pricing is pro-rata', () {
    const p = Product(
        id: 1, name: 'Candy', unitType: 'bundle', bundleQty: 2,
        bundlePrice: 1.00, stock: 10);
    expect(p.amountFor(1), 0.50);
    expect(p.amountFor(3), 1.50);
    expect(p.qtyStep, 2);
  });
  test('kg pricing and step', () {
    const p = Product(
        id: 2, name: 'Rice', unitType: 'kg', sellingPrice: 8, stock: 5);
    expect(p.amountFor(0.5), 4.00);
    expect(p.qtyStep, 0.1);
  });
  test('legacy image urls are repaired', () {
    expect(normalizeImageUrl('/uploads/products/a.jpg'),
        'https://grocery.droplomart.com/pos/uploads/products/a.jpg');
    expect(normalizeImageUrl('uploads/products/a.jpg'),
        'https://grocery.droplomart.com/pos/uploads/products/a.jpg');
  });
}

void branchTests() {
  Sale makeSale({int branchId = 1, String branchName = 'Main'}) => Sale(
        id: 2,
        receiptNo: 1001,
        subtotal: 5,
        discountType: 'none',
        discountValue: 0,
        discountAmount: 0,
        total: 5,
        vatNet: 4.76,
        vatAmount: 0.24,
        cashReceived: 5,
        changeAmount: 0,
        itemCount: 1,
        createdAt: '2026-12-31 20:00:00',
        branchId: branchId,
        branchName: branchName,
        items: const [
          SaleItem(name: 'Dove', qty: 1, price: 5, amount: 5),
        ],
      );

  test('receipt shows branch line', () {
    expect(buildReceiptText(makeSale()), contains('Branch: Main'));
    expect(
      buildReceiptText(makeSale(branchId: 2, branchName: 'Branch 1')),
      contains('Branch: Branch 1'),
    );
    expect(
      buildReceiptText(makeSale(branchId: 3, branchName: 'Foodstuff')),
      contains('Branch: Foodstuff'),
    );
  });

  test('branch constants and old sale defaults to Main', () {
    expect(kBranches.map((b) => b.id), [1, 2, 3]);
    expect(kBranches.map((b) => b.name), ['Main', 'Branch 1', 'Foodstuff']);
    final old = Sale.fromJson({
      'id': 9,
      'receipt_no': 1000,
      'total': 1,
      'created_at': '2026-12-31 10:00:00',
      'items': [],
    });
    expect(old.branchId, 1);
    expect(old.branchName, 'Main');
    final branchSale = Sale.fromJson({
      'id': 10,
      'receipt_no': 1000,
      'total': 1,
      'branch_id': 3,
      'branch_name': 'Foodstuff',
      'created_at': '2026-12-31 10:00:00',
      'items': [],
    });
    expect(branchSale.branchId, 3);
    expect(branchSale.branchName, 'Foodstuff');
  });

  test('dashboard model parses contract payload', () {
    final data = DashboardData.fromJson({
      'ok': true,
      'branch_id': 0,
      'branch_name': 'All branches',
      'today': {
        'sales': 1250.50,
        'bills': 86,
        'profit': 310,
        'vat': 59.55,
        'cash': 1250.50,
        'items': 240,
      },
      'last_7_days': [
        {'date': '2026-12-25', 'sales': 980, 'bills': 70},
        {'date': '2026-12-26', 'sales': 860.25, 'bills': 61},
        {'date': '2026-12-27', 'sales': 1020, 'bills': 72},
        {'date': '2026-12-28', 'sales': 940, 'bills': 66},
        {'date': '2026-12-29', 'sales': 1110, 'bills': 79},
        {'date': '2026-12-30', 'sales': 1180, 'bills': 82},
        {'date': '2026-12-31', 'sales': 1250.50, 'bills': 86},
      ],
      'top_products': [
        {'name': 'Milk 1L', 'qty': 32, 'amount': 216, 'unit_label': 'পিস'},
      ],
      'low_stock': [
        {
          'id': 5,
          'name': 'Soap',
          'stock': 3,
          'unit_word': 'পিস',
          'branch_name': 'Branch 1',
        },
      ],
      'expiry_alerts': [
        {
          'id': 7,
          'name': 'Yoghurt',
          'expiry_date': '2027-01-05',
          'days_left': 5,
          'stock': 12,
        },
      ],
      'recent_bills': [
        {
          'id': 99,
          'receipt_no': 1086,
          'branch_id': 2,
          'branch_name': 'Branch 1',
          'total': 84.50,
          'item_count': 6,
          'created_at': '2026-12-31 20:22:00',
        },
      ],
    });
    expect(data.branchId, 0);
    expect(data.today.sales, 1250.50);
    expect(data.today.bills, 86);
    expect(data.today.profit, 310);
    expect(data.today.vat, 59.55);
    expect(data.today.cash, 1250.50);
    expect(data.last7Days.length, 7);
    expect(data.last7Days.last.sales, 1250.50);
    expect(data.topProducts.single.name, 'Milk 1L');
    expect(data.topProducts.single.qty, 32);
    expect(data.lowStock.single.branchName, 'Branch 1');
    expect(data.lowStock.single.stock, 3);
    expect(data.expiryAlerts.single.daysLeft, 5);
    expect(data.recentBills.single.receiptNo, 1086);
    expect(data.recentBills.single.branchName, 'Branch 1');
    expect(data.recentBills.single.total, 84.50);
  });

  group('PIN login role (v4)', () {
    test('admin PIN lands as Admin with no branch', () {
      final session = AuthSession.fromJson({
        'token': 't',
        'role': 'admin',
        'branch_id': null,
        'display_name': 'Admin',
      });
      expect(session.isAdmin, isTrue);
      expect(session.branchId, isNull);
      expect(session.displayName, 'Admin');
    });

    test('branch PIN lands locked to its branch', () {
      final session = AuthSession.fromJson({
        'token': 't',
        'role': 'branch',
        'branch_id': 3,
        'display_name': 'Foodstuff',
      });
      expect(session.isAdmin, isFalse);
      expect(session.branchId, 3);
      expect(session.displayName, 'Foodstuff');
    });

    test('old server without role counts as admin', () {
      final session = AuthSession.fromJson({'token': 't'});
      expect(session.isAdmin, isTrue);
      expect(session.displayName, 'Admin');
    });

    test('four PIN targets in order', () {
      expect(kPinTargets.map((t) => t.key).toList(),
          ['admin', 'branch_1', 'branch_2', 'branch_3']);
      expect(kPinTargets.map((t) => t.label).toList(),
          ['Admin', 'Main', 'Branch 1', 'Foodstuff']);
    });
  });
}
