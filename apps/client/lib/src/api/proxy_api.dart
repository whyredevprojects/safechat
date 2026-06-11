import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../config.dart';

class ProxyApiException implements Exception {
  final int status;
  final String message;
  ProxyApiException(this.status, this.message);

  static const _friendly = {
    'resend_too_soon': 'Please wait a minute before requesting another code.',
    'sms_send_failed': "Couldn't send the SMS — double-check the number.",
    'wrong_code': 'Wrong code, try again.',
    'otp_expired': 'That code expired — request a new one.',
    'too_many_attempts': 'Too many attempts — request a new code.',
    'invalid_phone': "That doesn't look like a valid phone number.",
    'subscription_required':
        'SafeChat needs an active subscription (or a coupon code — menu → '
            'Enter coupon code).',
    'invalid_coupon': "That coupon code isn't valid.",
    'rate_limited': 'Daily contact-lookup limit reached — try again tomorrow.',
  };

  @override
  String toString() => _friendly[message] ?? 'Error ($status): $message';
}

/// Client for the SafeChat auth/discovery/calls proxy (Cloudflare Worker).
class ProxyApi {
  final String baseUrl;
  String? _token;

  ProxyApi({String? baseUrl}) : baseUrl = baseUrl ?? AppConfig.proxyUrl;

  set token(String t) => _token = t;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (_token != null) 'Authorization': 'Bearer $_token',
      };

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
    final res = await http.post(Uri.parse('$baseUrl$path'),
        headers: _headers, body: jsonEncode(body));
    final json = jsonDecode(res.body.isEmpty ? '{}' : res.body);
    if (res.statusCode >= 400) {
      throw ProxyApiException(
          res.statusCode, (json is Map ? json['error'] : null)?.toString() ?? res.body);
    }
    return json as Map<String, dynamic>;
  }

  /// Returns dev_code in local dev mode (no SMS sender wired).
  Future<String?> requestOtp(String phone) async {
    final j = await _post('/auth/request-otp', {'phone': phone});
    return j['dev_code'] as String?;
  }

  Future<Map<String, dynamic>> verifyOtp(
      String phone, String code, String displayName) async {
    return _post('/auth/verify-otp',
        {'phone': phone, 'code': code, 'displayName': displayName});
  }

  static String normalizePhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^\d]'), '');
    return '+$digits';
  }

  static String hashPhone(String e164) =>
      sha256.convert(utf8.encode(e164)).toString();

  /// WhatsApp-style discovery: send hashed phone numbers, get back matches.
  Future<List<Map<String, dynamic>>> discoverContacts(List<String> phones) async {
    final hashByPhone = {
      for (final p in phones) hashPhone(normalizePhone(p)): normalizePhone(p)
    };
    final j = await _post('/discovery/contacts', {'hashes': hashByPhone.keys.toList()});
    final matches = (j['matches'] as List).cast<Map<String, dynamic>>();
    for (final m in matches) {
      m['phone'] = hashByPhone[m['hash']];
    }
    return matches;
  }

  Future<Map<String, dynamic>> callToken(String roomId) =>
      _post('/calls/token', {'roomId': roomId});

  Future<Map<String, dynamic>> redeemCoupon(String code) =>
      _post('/billing/redeem', {'code': code});
}
