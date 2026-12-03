import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

class BrokerSession extends ChangeNotifier {
  BrokerSession._();

  static final BrokerSession instance = BrokerSession._();

  factory BrokerSession() => instance;

  Box get _store => Hive.box('myStore');

  String? get code => _store.get('brokerCode')?.toString();

  String? get brokerId => _store.get('brokerId')?.toString();

  String? get customerId => _store.get('customerId')?.toString();

  String? get accessToken => _store.get('brokerAccessToken')?.toString();

  String? get sessionToken => _store.get('brokerSessionToken')?.toString();

  String? get refreshToken => _store.get('brokerRefreshToken')?.toString();

  String? get email => _store.get('brokerEmail')?.toString();

  String? get phoneNumber => _store.get('brokerPhone')?.toString();

  String? get brandName => _store.get('brokerBrandName')?.toString();

  /// Whether the signed-in customer owns a broker account. This is persisted
  /// independently of the short-lived broker access token so the app keeps
  /// treating existing brokers as brokers after the token expires.
  bool get hasBrokerAccount {
    final flag =
        _store.get('isBrokerAccount') ?? _store.get('isBrokerLoggedIn');
    if (flag == true) return true;
    final brokerCode = code?.trim() ?? '';
    return brokerCode.isNotEmpty;
  }

  /// Whether the broker access token is still valid for broker API calls.
  bool get isSignedIn {
    final token = accessToken;
    if (token == null || token.isEmpty) return false;
    final expiry = _jwtExpiry(token);
    if (expiry == null) return true;
    return expiry.isAfter(DateTime.now());
  }

  /// True when we know the customer is a broker but the access token has
  /// expired and needs to be refreshed from the customer session.
  bool get needsRefresh => hasBrokerAccount && !isSignedIn;

  String get displayName {
    final brand = brandName?.trim() ?? '';
    if (brand.isNotEmpty) return brand;
    final emailName = email?.split('@').first.trim() ?? '';
    return emailName.isNotEmpty ? emailName : 'Broker';
  }

  Map<String, String> get headers {
    final token = accessToken ?? '';
    final session = sessionToken ?? '';
    return {
      if (token.isNotEmpty) 'Authorization': 'Bearer $token',
      if (session.isNotEmpty) 'x-session-id': session,
    };
  }

  Future<void> applyLogin(
    Map<String, dynamic> data, {
    String? email,
    String? phoneNumber,
    String? brokerBrandName,
  }) async {
    final broker = data['broker'];
    final brokerMap = broker is Map ? broker : const <String, dynamic>{};
    final token = (data['accessToken'] ?? data['token'])?.toString();
    final code =
        (data['brokerCode'] ?? data['broker_code'] ?? brokerMap['brokerCode'])
            ?.toString();
    final id = (data['id'] ?? data['brokerId'] ?? brokerMap['id'])?.toString();
    final mail =
        email ?? data['email']?.toString() ?? brokerMap['email']?.toString();
    final username = (data['username'] ?? brokerMap['username'])?.toString();
    final customerId = (data['customerId'] ?? brokerMap['customerId'])
        ?.toString();
    final phone =
        phoneNumber ??
        data['phoneNumber']?.toString() ??
        data['phone']?.toString() ??
        brokerMap['phoneNumber']?.toString();

    if (token != null && token.isNotEmpty) {
      await _store.put('brokerAccessToken', token);
    }
    final refresh = data['refreshToken']?.toString();
    if (refresh != null && refresh.isNotEmpty) {
      await _store.put('brokerRefreshToken', refresh);
    }
    final session = (data['sessionToken'] ?? data['session_token'])?.toString();
    if (session != null && session.isNotEmpty) {
      await _store.put('brokerSessionToken', session);
    }
    final sessionId = data['sessionId']?.toString();
    if (sessionId != null && sessionId.isNotEmpty) {
      await _store.put('brokerSessionId', sessionId);
    }
    if (code != null && code.isNotEmpty) {
      await _store.put('brokerCode', code);
      await _store.put('userID', code);
    }
    if (id != null && id.isNotEmpty) {
      await _store.put('brokerId', id);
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
    final brand =
        brokerBrandName ??
        data['brokerBrandName']?.toString() ??
        brokerMap['brokerBrandName']?.toString();
    if (brand != null && brand.isNotEmpty) {
      await _store.put('brokerBrandName', brand);
    }
    if (username != null && username.isNotEmpty) {
      await _store.put('brokerUsername', username);
    }
    final tier = (data['subscriptionTier'] ?? brokerMap['subscriptionTier'])
        ?.toString();
    if (tier != null && tier.isNotEmpty) {
      await _store.put('brokerSubscriptionTier', tier);
    }
    await _store.put('isBrokerAccount', true);
    await _store.put('isBrokerLoggedIn', true);
    notifyListeners();
  }

  Future<void> applySetup(
    Map<String, dynamic> data, {
    String? phoneNumber,
  }) async {
    final broker = data['broker'];
    final brokerMap = broker is Map ? broker : const <String, dynamic>{};
    final token = (data['accessToken'] ?? data['token'])?.toString();
    final refresh = data['refreshToken']?.toString();
    final session = data['sessionToken']?.toString();
    final sessionId = data['sessionId']?.toString();

    if (token != null && token.isNotEmpty) {
      await _store.put('brokerAccessToken', token);
    }
    if (refresh != null && refresh.isNotEmpty) {
      await _store.put('brokerRefreshToken', refresh);
    }
    if (session != null && session.isNotEmpty) {
      await _store.put('brokerSessionToken', session);
    }
    if (sessionId != null && sessionId.isNotEmpty) {
      await _store.put('brokerSessionId', sessionId);
    }
    final code = (data['brokerCode'] ?? brokerMap['brokerCode'])?.toString();
    final id = (data['id'] ?? brokerMap['id'])?.toString();
    final customerId = (data['customerId'] ?? brokerMap['customerId'])
        ?.toString();
    if (code != null && code.isNotEmpty) {
      await _store.put('brokerCode', code);
      await _store.put('userID', code);
    }
    if (id != null && id.isNotEmpty) {
      await _store.put('brokerId', id);
    }
    if (customerId != null && customerId.isNotEmpty) {
      await _store.put('customerId', customerId);
    }
    final brand = (data['brokerBrandName'] ?? brokerMap['brokerBrandName'])
        ?.toString();
    if (brand != null && brand.isNotEmpty) {
      await _store.put('brokerBrandName', brand);
    }
    final mail = (data['email'] ?? brokerMap['email'])?.toString();
    if (mail != null && mail.isNotEmpty) {
      await _store.put('brokerEmail', mail);
    }
    final phone =
        (phoneNumber ??
                data['phoneNumber']?.toString() ??
                data['phone']?.toString() ??
                brokerMap['phoneNumber']?.toString())
            ?.toString();
    if (phone != null && phone.isNotEmpty) {
      await _store.put('brokerPhone', phone);
    }
    await _store.put('isBrokerAccount', true);
    await _store.put('isBrokerLoggedIn', true);
    notifyListeners();
  }

  /// Clears broker tokens but keeps the fact that the account is a broker.
  Future<void> clearSession() async {
    await _store.delete('brokerAccessToken');
    await _store.delete('brokerRefreshToken');
    await _store.delete('brokerSessionToken');
    await _store.delete('brokerSessionId');
    await _store.delete('isBrokerLoggedIn');
    notifyListeners();
  }

  /// Fully forgets the broker account, e.g. when the customer signs out.
  Future<void> clearAccount() async {
    for (final key in <String>[
      'brokerAccessToken',
      'brokerRefreshToken',
      'brokerSessionToken',
      'brokerSessionId',
      'isBrokerLoggedIn',
      'isBrokerAccount',
      'brokerCode',
      'brokerId',
      'brokerEmail',
      'brokerPhone',
      'brokerBrandName',
      'brokerUsername',
      'brokerSubscriptionTier',
    ]) {
      await _store.delete(key);
    }
    notifyListeners();
  }

  Future<void> signOut() => clearAccount();

  DateTime? _jwtExpiry(String token) {
    try {
      final parts = token.split('.');
      if (parts.length < 3) return null;
      final payload = utf8.decode(
        base64Url.decode(base64Url.normalize(parts[1])),
      );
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
