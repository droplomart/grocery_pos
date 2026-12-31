import 'package:flutter_test/flutter_test.dart';
import 'package:grocery_pos/models.dart';
import 'package:grocery_pos/receipt.dart';

void main() {
  unitTests();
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
