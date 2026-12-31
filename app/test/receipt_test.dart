import 'package:flutter_test/flutter_test.dart';
import 'package:grocery_pos/models.dart';
import 'package:grocery_pos/receipt.dart';

void main() {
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
