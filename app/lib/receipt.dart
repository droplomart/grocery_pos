import 'models.dart';

String _money(double v) => v.toStringAsFixed(2);

String _line(String left, String right, [int width = 32]) {
  final gap = width - left.length - right.length;
  if (gap < 1) return '$left $right';
  return left + ' ' * gap + right;
}

String _center(String s, [int width = 32]) {
  if (s.length >= width) return s;
  final left = (width - s.length) ~/ 2;
  return ' ' * left + s;
}

/// Plain-text receipt in the shop's tax-invoice format.
/// Selling prices already include 5% VAT.
String buildReceiptText(Sale sale, {int width = 32}) {
  final b = StringBuffer();
  b.writeln(_center('TAX INVOICE', width));
  b.writeln(_center('TARIQ HUSSAN GROCERY', width));
  b.writeln(_center('SAJJA, SHARJAH, U.A.E', width));
  b.writeln(_center('MOB: 055 2918560', width));
  b.writeln(_center('TRN:100054762800003', width));
  b.writeln(_center('Branch: ${sale.branchName}', width));
  b.writeln(_line('RECEIPT NO', '${sale.receiptNo}', width));
  b.writeln(_line('Clerk: Clerk01', 'MachNo:0001', width));
  b.writeln('Description Qty Price Amount');
  b.writeln('-' * width);
  for (final item in sale.items) {
    b.writeln(item.name.toUpperCase());
    b.writeln(_line(
        '  ${fmtQty(item.qty)} ${item.unitLabel} x ${_money(item.price)}',
        _money(item.amount), width));
  }
  b.writeln(_line('Subtotal', _money(sale.subtotal), width));
  if (sale.discountAmount > 0) {
    b.writeln(_line('Discount', '-${_money(sale.discountAmount)}', width));
  }
  b.writeln('-' * width);
  b.writeln(_line('VAT Net sales', _money(sale.vatNet), width));
  b.writeln(_line('VAT        5.00%', _money(sale.vatAmount), width));
  b.writeln(_line('Item', fmtQty(sale.itemCount), width));
  b.writeln(_line('TOTAL', _money(sale.total), width));
  b.writeln(_line('CASH', _money(sale.cashReceived), width));
  if (sale.changeAmount > 0) {
    b.writeln(_line('CHANGE', _money(sale.changeAmount), width));
  }
  b.writeln(_dateLine(sale.createdAt));
  b.writeln(_center('***** THANK YOU *****', width));
  return b.toString();
}

String _dateLine(String createdAt) {
  // Server sends "YYYY-MM-DD HH:MM:SS" (Asia/Dubai shop time).
  final dt = DateTime.tryParse(createdAt.replaceFirst(' ', 'T'));
  if (dt == null) return createdAt;
  const days = ['Mon.', 'Tue.', 'Wed.', 'Thu.', 'Fri.', 'Sat.', 'Sun.'];
  String two(int n) => n.toString().padLeft(2, '0');
  return '${days[dt.weekday - 1]}  ${two(dt.day)}/${two(dt.month)}/${dt.year} '
      '${two(dt.hour)}:${two(dt.minute)}';
}
