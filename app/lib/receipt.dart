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
String buildReceiptText(Sale sale) {
  final b = StringBuffer();
  b.writeln(_center('TAX INVOICE'));
  b.writeln(_center('TARIQ HUSSAN GROCERY'));
  b.writeln(_center('SAJJA, SHARJAH, U.A.E'));
  b.writeln(_center('MOB: 055 2918560'));
  b.writeln(_center('TRN:100054762800003'));
  b.writeln(_line('RECEIPT NO', '${sale.receiptNo}'));
  b.writeln(_line('Clerk: Clerk01', 'MachNo:0001'));
  b.writeln('Description Qty Price Amount');
  b.writeln('- ' * 16);
  for (final item in sale.items) {
    b.writeln(item.name.toUpperCase());
    b.writeln(_line('  x${item.qty}  ${_money(item.price)}',
        _money(item.amount)));
  }
  b.writeln(_line('Subtotal', _money(sale.subtotal)));
  if (sale.discountAmount > 0) {
    b.writeln(_line('Discount', '-${_money(sale.discountAmount)}'));
  }
  b.writeln('- ' * 16);
  b.writeln(_line('VAT Net sales', _money(sale.vatNet)));
  b.writeln(_line('VAT        5.00%', _money(sale.vatAmount)));
  b.writeln(_line('Item', '${sale.itemCount}'));
  b.writeln(_line('TOTAL', _money(sale.total)));
  b.writeln(_line('CASH', _money(sale.cashReceived)));
  if (sale.changeAmount > 0) {
    b.writeln(_line('CHANGE', _money(sale.changeAmount)));
  }
  b.writeln(_dateLine(sale.createdAt));
  b.writeln(_center('***** THANK YOU *****'));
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
