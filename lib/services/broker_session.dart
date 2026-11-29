import 'dart:convert';

import 'package:hive/hive.dart';

class BrokerSession {
  BrokerSession._();

  static final BrokerSession instance = BrokerSession._();

  factory BrokerSession() => instance;

  Box get _store => Hive.box('myStore');

  String? get code => _store.get('brokerCode')?.toString();

  String? get customerId => _store.get('customerId')?.toString();

  String? get accessToken => _store.get('brokerAccessToken')?.toString();

  String? get sessionToken => _store.get('brokerSessionToken')?.toString();

  String? get email => _store.get('brokerEmail')?.toString();

  String? get phoneNumber => _store.get('brokerPhone')?.toString();

  String? get brandName => _store.get('brokerBrandName')?.toString();

  String get displayName {
    final brand = brandName?.trim() ?? '';
    if (brand.isNotEmpty) return brand;
    final emailName = email?.split('@').first.trim() ?? '';
    return emailName.isNotEmpty ? emailName : 'Broker';
  }

  bool get isSignedIn {
    final token = accessToken;
    if (token == null || token.isEmpty) return false;
    final expiry = _jwtExpiry(token);
    if (expiry == null) return true;
    return expiry.isAfter(DateTime.now());
  }

  Map<String, String> get headers {
    final token = accessToken ?? '';
    final session = sessionToken ?? '';
    return {
      if (token.isNotEmpty) 'Authorization': 'Bearer $token',
      if (session.isNotEmpty) 'x-session-id': session,
    };
  }

  Future<void> applyLogin(Map<String, dynamic> data, {String? email, String? phoneNumber, String? brokerBrandName}) async {
    final token = (data['accessToken'] ?? data['token'])?.toString();
    final code = (data['brokerCode'] ?? data['broker_code'])?.toString();
    final mail = email ?? data['email']?.toString();
    final username = data['username']?.toString();
    final customerId = data['customerId']?.toString();
    final phone =
        phoneNumber ?? data['phoneNumber']?.toString() ?? data['phone']?.toString();

    if (token != null && token.isNotEmpty) {
      await _store.put('brokerAccessToken', token);
    }
    final session = (data['sessionToken'] ?? data['session_token'])?.toString();
    if (session != null && session.isNotEmpty) {
      await _store.put('brokerSessionToken', session);
    }
    if (code != null && code.isNotEmpty) {
      await _store.put('brokerCode', code);
      await _store.put('userID', code);
    }
    if (customerId != null && customerId.isNotEmpty) {
      await _store.put('customerId', customerId);
    }
    if (mail != null && mail.isNotEmpty) {
      await _store.put('brokerEmail', mail);
    }
    if (phone != null && phone.isNotEmpty) {
      await _store.put('brokerPhone', phone);
    }
    final broker = data['broker'];
    final brand = brokerBrandName ??
        data['brokerBrandName']?.toString() ??
        (broker is Map ? broker['brokerBrandName']?.toString() : null);
    if (brand != null && brand.isNotEmpty) {
      await _store.put('brokerBrandName', brand);
    }
    if (username != null && username.isNotEmpty) {
      await _store.put('brokerUsername', username);
    }
    await _store.put('isBrokerLoggedIn', true);
  }

  Future<void> applySetup(Map<String, dynamic> data, {String? phoneNumber}) async {
    final session = data['sessionToken']?.toString();
    final sessionId = data['sessionId']?.toString();
    if (session != null && session.isNotEmpty) {
      await _store.put('brokerSessionToken', session);
    }
    if (sessionId != null && sessionId.isNotEmpty) {
      await _store.put('brokerSessionId', sessionId);
    }
    final code = data['brokerCode']?.toString();
    final customerId = data['customerId']?.toString();
    if (code != null && code.isNotEmpty) {
      await _store.put('brokerCode', code);
      await _store.put('userID', code);
    }
    if (customerId != null && customerId.isNotEmpty) {
      await _store.put('customerId', customerId);
    }
    final brand = data['brokerBrandName']?.toString();
    if (brand != null && brand.isNotEmpty) {
      await _store.put('brokerBrandName', brand);
    }
    final phone =
        phoneNumber ?? data['phoneNumber']?.toString() ?? data['phone']?.toString();
    if (phone != null && phone.isNotEmpty) {
      await _store.put('brokerPhone', phone);
    }
  }

  Future<void> signOut() async {
    await _store.delete('brokerAccessToken');
    await _store.delete('brokerSessionToken');
    await _store.delete('brokerSessionId');
    await _store.delete('isBrokerLoggedIn');
  }

  DateTime? _jwtExpiry(String token) {
    try {
      final parts = token.split('.');
      if (parts.length < 3) return null;
      final payload = utf8.decode(base64Url.decode(base64Url.normalize(parts[1])));
      final decoded = jsonDecode(payload) as Map<String, dynamic>;
      final exp = decoded['exp'];
      if (exp is int) return DateTime.fromMillisecondsSinceEpoch(exp * 1000);
      if (exp is String) {
        return DateTime.fromMillisecondsSinceEpoch(int.parse(exp) * 1000);
      }
    } catch (_) {}
    return null;
  }
}
