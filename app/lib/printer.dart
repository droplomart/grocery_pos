import 'dart:convert';

import 'package:permission_handler/permission_handler.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'receipt.dart';

/// Bluetooth thermal (ESC/POS) receipt printer settings + printing.
/// Printer must already be paired in the phone's Bluetooth settings.
class PrinterSettings {
  final String? mac;
  final String? name;
  final int paperMm; // 58 or 80
  final bool autoPrint;

  const PrinterSettings({
    this.mac,
    this.name,
    this.paperMm = 58,
    this.autoPrint = true,
  });

  int get charsPerLine => paperMm == 80 ? 48 : 32;

  PrinterSettings copyWith({
    String? mac,
    String? name,
    int? paperMm,
    bool? autoPrint,
  }) =>
      PrinterSettings(
        mac: mac ?? this.mac,
        name: name ?? this.name,
        paperMm: paperMm ?? this.paperMm,
        autoPrint: autoPrint ?? this.autoPrint,
      );

  /// Settings are saved per branch (key carries the branch id),
  /// so each counter prints to its own printer. A branch with
  /// nothing saved yet falls back to the old single-printer
  /// keys from before branches existed.
  static Future<PrinterSettings> load([int branchId = 1]) async {
    final prefs = await SharedPreferences.getInstance();
    final prefix = 'pos_printer_${branchId}_';
    final hasOwn = prefs.containsKey('${prefix}paper') ||
        prefs.containsKey('${prefix}mac');
    if (!hasOwn) {
      return PrinterSettings(
        mac: prefs.getString('pos_printer_mac'),
        name: prefs.getString('pos_printer_name'),
        paperMm: prefs.getInt('pos_printer_paper') ?? 58,
        autoPrint: prefs.getBool('pos_printer_auto') ?? true,
      );
    }
    return PrinterSettings(
      mac: prefs.getString('${prefix}mac'),
      name: prefs.getString('${prefix}name'),
      paperMm: prefs.getInt('${prefix}paper') ?? 58,
      autoPrint: prefs.getBool('${prefix}auto') ?? true,
    );
  }

  Future<void> save([int branchId = 1]) async {
    final prefs = await SharedPreferences.getInstance();
    final prefix = 'pos_printer_${branchId}_';
    if (mac == null) {
      await prefs.remove('${prefix}mac');
      await prefs.remove('${prefix}name');
    } else {
      await prefs.setString('${prefix}mac', mac!);
      await prefs.setString('${prefix}name', name ?? '');
    }
    await prefs.setInt('${prefix}paper', paperMm);
    await prefs.setBool('${prefix}auto', autoPrint);
  }
}

class PrinterService {
  /// Ask for Bluetooth runtime permissions (Android 12+).
  static Future<bool> requestPermissions() async {
    final statuses = await [
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
    ].request();
    return statuses.values.every((s) => s.isGranted || s.isLimited);
  }

  static Future<List<BluetoothInfo>> pairedDevices() async {
    await requestPermissions();
    return PrintBluetoothThermal.pairedBluetooths;
  }

  /// ESC/POS bytes for a receipt: init, text, feed, partial cut.
  static List<int> receiptBytes(Sale sale, int paperMm) {
    final width = paperMm == 80 ? 48 : 32;
    final text = buildReceiptText(sale, width: width);
    return <int>[
      0x1B, 0x40, // ESC @ initialize
      ...utf8.encode(text),
      0x0A, 0x0A, 0x0A, // feed
      0x1D, 0x56, 0x42, 0x00, // GS V B 0 partial cut
    ];
  }

  static List<int> testBytes(int paperMm) {
    final width = paperMm == 80 ? 48 : 32;
    final line = '-' * width;
    final text = 'TARIQ HUSSAN POS\nPrinter test OK\n$line\n\n';
    return <int>[
      0x1B, 0x40,
      ...utf8.encode(text),
      0x0A, 0x0A,
      0x1D, 0x56, 0x42, 0x00,
    ];
  }

  /// Connect (if needed) and send bytes. Returns a Bangla error
  /// message, or null on success. Never throws.
  static Future<String?> _send(String mac, List<int> bytes) async {
    try {
      final granted = await requestPermissions();
      if (!granted) {
        return 'Bluetooth permission দেওয়া হয়নি। ফোনের Settings থেকে app-কে Bluetooth permission দিন।';
      }
      final enabled = await PrintBluetoothThermal.bluetoothEnabled;
      if (!enabled) return 'ফোনের Bluetooth বন্ধ আছে, চালু করুন।';
      var connected = await PrintBluetoothThermal.connectionStatus;
      if (!connected) {
        connected =
            await PrintBluetoothThermal.connect(macPrinterAddress: mac);
      }
      if (!connected) {
        return 'Printer-এ connect হয়নি। Printer চালু ও ফোনের Bluetooth-এ paired আছে কিনা দেখুন।';
      }
      final ok = await PrintBluetoothThermal.writeBytes(bytes);
      return ok ? null : 'Printer-এ print পাঠানো যায়নি, আবার চেষ্টা করুন।';
    } catch (_) {
      return 'Printer-এ সমস্যা হয়েছে। Printer চালু আছে কিনা দেখে আবার চেষ্টা করুন।';
    }
  }

  static Future<String?> printSale(Sale sale, PrinterSettings settings) {
    final mac = settings.mac;
    if (mac == null || mac.isEmpty) {
      return Future.value(
          'কোনো printer বাছাই করা নেই। Settings থেকে printer বেছে নিন।');
    }
    return _send(mac, receiptBytes(sale, settings.paperMm));
  }

  /// ESC/POS bytes for plain text (day-end report etc.).
  static List<int> textBytes(String text) => <int>[
        0x1B, 0x40, // ESC @ initialize
        ...utf8.encode(text.endsWith('\n') ? text : '$text\n'),
        0x0A, 0x0A, 0x0A, // feed
        0x1D, 0x56, 0x42, 0x00, // GS V B 0 partial cut
      ];

  static Future<String?> printText(
      String text, PrinterSettings settings) {
    final mac = settings.mac;
    if (mac == null || mac.isEmpty) {
      return Future.value(
          'কোনো printer বাছাই করা নেই। Settings থেকে printer বেছে নিন।');
    }
    return _send(mac, textBytes(text));
  }

  static Future<String?> printTest(PrinterSettings settings) {
    final mac = settings.mac;
    if (mac == null || mac.isEmpty) {
      return Future.value('আগে printer বেছে নিন।');
    }
    return _send(mac, testBytes(settings.paperMm));
  }

  /// Auto-print after a sale when configured. Returns a message to
  /// show the user, or null when printed / not configured. A printer
  /// problem must never block or undo the saved bill.
  static Future<String?> autoPrintSale(Sale sale) async {
    // Print on the printer chosen for the sale's own branch.
    final settings = await PrinterSettings.load(sale.branchId);
    if (!settings.autoPrint || settings.mac == null) return null;
    final error = await printSale(sale, settings);
    return error == null
        ? 'Receipt print হয়েছে।'
        : 'বিল save হয়েছে, কিন্তু print হয়নি: $error';
  }
}
