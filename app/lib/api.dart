import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'models.dart';

class ApiException implements Exception {
  final String message;
  final String? error;
  final int? statusCode;
  const ApiException(this.message, {this.error, this.statusCode});
  @override
  String toString() => message;
}

class Api {
  static const String baseUrl = 'https://grocery.droplomart.com/pos/api';
  String? token;
  void Function()? onUnauthorized;

  Api({this.token});

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (token != null && token!.isNotEmpty)
          'Authorization': 'Bearer $token',
      };

  Map<String, dynamic> _decode(http.Response r) {
    Map<String, dynamic> body;
    try {
      final decoded = jsonDecode(utf8.decode(r.bodyBytes));
      if (decoded is! Map) throw const FormatException('not a map');
      body = Map<String, dynamic>.from(decoded);
    } catch (_) {
      throw ApiException(
        'সার্ভার থেকে ঠিক উত্তর আসেনি। একটু পরে আবার চেষ্টা করুন।',
        statusCode: r.statusCode,
      );
    }
    if (body['ok'] != true) {
      final error = body['error'] as String?;
      if (r.statusCode == 401 && error == 'unauthorized') {
        onUnauthorized?.call();
      }
      final code = body['error_code'] as String?;
      throw ApiException(
        ((body['message'] as String?) ?? 'কিছু একটা সমস্যা হয়েছে।') +
            (code != null && code.isNotEmpty ? ' (ত্রুটি কোড: $code)' : ''),
        error: error,
        statusCode: r.statusCode,
      );
    }
    return body;
  }

  Future<Map<String, dynamic>> _send(Future<http.Response> Function() run) async {
    http.Response r;
    try {
      r = await run().timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw const ApiException(
          'ইন্টারনেট ধীর বা সার্ভার উত্তর দিচ্ছে না। আবার চেষ্টা করুন।');
    } catch (e) {
      if (e is ApiException) rethrow;
      throw const ApiException(
          'ইন্টারনেট সংযোগ পাওয়া যাচ্ছে না। সংযোগ দেখে আবার চেষ্টা করুন।');
    }
    return _decode(r);
  }

  /// PIN decides the place: Admin, Main, Branch 1 or Foodstuff.
  Future<AuthSession> login(String pin) async {
    final body = await _send(() => http.post(
          Uri.parse('$baseUrl/login.php'),
          headers: _headers,
          body: jsonEncode({'pin': pin}),
        ));
    return AuthSession.fromJson(body);
  }

  /// End the session on the server too (best effort by caller).
  Future<void> logout() async {
    await _send(() => http.post(
          Uri.parse('$baseUrl/logout.php'),
          headers: _headers,
          body: jsonEncode({}),
        ));
  }

  /// Which PINs are set: target key -> bool (never the PINs).
  Future<Map<String, bool>> fetchPinStatus() async {
    final body = await _send(() => http.get(
          Uri.parse('$baseUrl/settings.php'),
          headers: _headers,
        ));
    final raw = body['pin_status'];
    if (raw is! Map) return {};
    return raw.map((k, v) => MapEntry('$k', v == true));
  }

  /// Products with stock for [branchId] only.
  Future<List<Product>> fetchProducts(int branchId) async {
    final body = await _send(() => http.get(
          Uri.parse('$baseUrl/products.php?branch_id=$branchId'),
          headers: _headers,
        ));
    return ((body['products'] as List?) ?? [])
        .map((e) => Product.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  /// Save a product; [branchId] says whose stock [data]'s
  /// stock value belongs to.
  Future<Product> saveProduct(Map<String, dynamic> data,
      {int? id, required int branchId}) async {
    final isUpdate = id != null;
    final body = await _send(() => http.post(
          Uri.parse(
              '$baseUrl/products.php${isUpdate ? '?action=update' : ''}'),
          headers: _headers,
          body: jsonEncode(
              {...data, 'branch_id': branchId, if (isUpdate) 'id': id}),
        ));
    return Product.fromJson(Map<String, dynamic>.from(body['product'] as Map));
  }

  Future<void> deleteProduct(int id) async {
    await _send(() => http.post(
          Uri.parse('$baseUrl/products.php?action=delete'),
          headers: _headers,
          body: jsonEncode({'id': id}),
        ));
  }

  Future<String> uploadPhoto(Uint8List bytes, String filename) async {
    final body = await _send(() async {
      final req = http.MultipartRequest(
          'POST', Uri.parse('$baseUrl/upload.php'));
      if (token != null) req.headers['Authorization'] = 'Bearer $token';
      req.files.add(http.MultipartFile.fromBytes('photo', bytes,
          filename: filename));
      final streamed = await req.send();
      return http.Response.fromStream(streamed);
    });
    return normalizeImageUrl(body['url'] as String?) ?? (body['url'] as String);
  }

  /// Returns details map with name/category/description/expiry_date
  /// (any may be null). Throws ApiException with an honest Bangla
  /// message when the AI is not configured or fails.
  Future<Map<String, dynamic>> photoDetails({
    Uint8List? front,
    Uint8List? back,
  }) async {
    final body = await _send(() async {
      final req = http.MultipartRequest(
          'POST', Uri.parse('$baseUrl/photo_details.php'));
      if (token != null) req.headers['Authorization'] = 'Bearer $token';
      if (front != null) {
        req.files.add(http.MultipartFile.fromBytes('front', front,
            filename: 'front.jpg'));
      }
      if (back != null) {
        req.files.add(http.MultipartFile.fromBytes('back', back,
            filename: 'back.jpg'));
      }
      final streamed = await req.send();
      return http.Response.fromStream(streamed);
    });
    return Map<String, dynamic>.from(body['details'] as Map);
  }

  Future<Sale> createSale({
    required int branchId,
    required List<Map<String, dynamic>> items,
    required String discountType,
    required double discountValue,
    required double cashReceived,
  }) async {
    final body = await _send(() => http.post(
          Uri.parse('$baseUrl/sales.php'),
          headers: _headers,
          body: jsonEncode({
            'branch_id': branchId,
            'items': items,
            'discount_type': discountType,
            'discount_value': discountValue,
            'cash_received': cashReceived,
          }),
        ));
    return Sale.fromJson(Map<String, dynamic>.from(body['sale'] as Map));
  }

  /// Sales for [branchId]; omit (or 0) for all branches.
  Future<List<Sale>> fetchSales([int? branchId]) async {
    final query =
        (branchId != null && branchId > 0) ? '?branch_id=$branchId' : '';
    final body = await _send(() => http.get(
          Uri.parse('$baseUrl/sales.php$query'),
          headers: _headers,
        ));
    return ((body['sales'] as List?) ?? [])
        .map((e) => Sale.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  /// Dashboard for [branchId]; omit (or 0) for all branches.
  Future<DashboardData> fetchDashboard([int? branchId]) async {
    final query =
        (branchId != null && branchId > 0) ? '?branch_id=$branchId' : '';
    final body = await _send(() => http.get(
          Uri.parse('$baseUrl/dashboard.php$query'),
          headers: _headers,
        ));
    return DashboardData.fromJson(body);
  }

  /// Set/change one PIN. [target] is 'admin' | 'branch_1' |
  /// 'branch_2' | 'branch_3'; omit for the caller's own PIN.
  /// Admin may set any; a branch user only its own (server checks).
  Future<void> changePin(String currentPin, String newPin,
      {String? target}) async {
    await _send(() => http.post(
          Uri.parse('$baseUrl/settings.php'),
          headers: _headers,
          body: jsonEncode({
            'action': 'change_pin',
            if (target != null) 'target': target,
            'current_pin': currentPin,
            'new_pin': newPin,
          }),
        ));
  }
}
