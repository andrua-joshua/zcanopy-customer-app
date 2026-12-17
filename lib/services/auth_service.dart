import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:zcanopy/config/api_config.dart';
import 'package:zcanopy/services/broker_session.dart';
import 'package:zcanopy/services/endpoints.dart';
import 'package:zcanopy/services/gateway_api.dart';
import 'package:zcanopy/services/google_auth_service.dart';
import 'package:zcanopy/services/push_service.dart';

class AuthService extends ChangeNotifier {
  AuthService._();

  static final AuthService instance = AuthService._();

  factory AuthService() => instance;

  final GatewayApi _api = GatewayApi();

  Box get _store => Hive.box('myStore');

  String? get customerId => _store.get('customerId')?.toString();

  String? get email => _store.get('customerEmail')?.toString();

  String? get firstName => _store.get('customerFirstName')?.toString();

  String? get lastName => _store.get('customerLastName')?.toString();

  String? get phoneNumber => _store.get('customerPhone')?.toString();

  String get displayName {
    final first = firstName?.trim() ?? '';
    final last = lastName?.trim() ?? '';
    final full = '$first $last'.trim();
    if (full.isNotEmpty) return full;
    final mail = email?.trim() ?? '';
    if (mail.isNotEmpty) return mail.split('@').first;
    return 'Guest User';
  }

  bool get _flagSet => _store.get('isCustomerLoggedIn') == true;

  bool get isSignedIn {
    if (!_flagSet) return false;
    final token = _store.get('sessionID')?.toString();
    if (token == null || token.isEmpty) return false;
    final expiry = _jwtExpiry(token);
    if (expiry != null && expiry.isBefore(DateTime.now())) return false;
    return true;
  }

  Future<Map<String, dynamic>> signIn({
    required String email,
    required String password,
  }) async {
    final data = await _api.loginCustomer(email: email, password: password);
    if (data['success'] != true) {
      throw ApiException(401, _message(data, 'Unable to sign in'));
    }
    await _applySession(data, data['customer']);
    await _store.put('loginType', 'email');
    return data;
  }

  /// Signs in (or auto-registers) via Google using the backend's
  /// `POST /web/customer/login/google` contract: `{ googleId, email, firstName,
  /// lastName }` → `{ success, customer, session: { sessionToken } }`. The
  /// backend marks Google accounts as verified, so no OTP step is needed.
  /// Throws [GoogleAuthCanceledException] when the user backs out of the picker.
  Future<Map<String, dynamic>> signInWithGoogle() async {
    if (kDebugMode) {
      debugPrint('[GoogleAuth] === signInWithGoogle() started ===');
    }
    final GoogleAccount account;
    try {
      account = await GoogleAuthService.instance.signIn();
      if (kDebugMode) {
        debugPrint(
          '[GoogleAuth] Google sign-in OK -> googleId=${account.id}, '
          'email=${account.email}',
        );
      }
    } on GoogleAuthCanceledException {
      if (kDebugMode) debugPrint('[GoogleAuth] aborted: user canceled picker');
      rethrow;
    } catch (e) {
      if (kDebugMode) debugPrint('[GoogleAuth] aborted: Google sign-in failed: $e');
      rethrow;
    }

    if (kDebugMode) {
      debugPrint(
        '[GoogleAuth] -> POST ${ApiConfig.baseUrl}${Endpoints.customerLoginGoogle} '
        'body={googleId: ${account.id}, email: ${account.email}, '
        'firstName: ${account.firstName}, lastName: ${account.lastName}}',
      );
    }
    final Map<String, dynamic> data;
    try {
      data = await _api.loginCustomerGoogle(
        googleId: account.id,
        email: account.email,
        firstName: account.firstName,
        lastName: account.lastName,
      );
    } on ApiException catch (e) {
      if (kDebugMode) {
        debugPrint(
          '[GoogleAuth] <- server REJECTED: status=${e.statusCode} message=${e.message}',
        );
      }
      rethrow;
    } catch (e) {
      if (kDebugMode) debugPrint('[GoogleAuth] <- server call failed: $e');
      rethrow;
    }

    if (kDebugMode) {
      debugPrint('[GoogleAuth] <- server responded: success=${data['success']}');
    }
    if (data['success'] != true) {
      if (kDebugMode) {
        debugPrint('[GoogleAuth] aborted: ${_message(data, 'Google sign in failed')}');
      }
      throw ApiException(401, _message(data, 'Google sign in failed'));
    }

    await _applySession(data, data['customer']);
    if (kDebugMode) {
      final session = data['session'];
      final token = session is Map ? session['sessionToken']?.toString() : null;
      debugPrint(
        '[GoogleAuth] session applied: customerId=${(data['customer'] as Map?)?['id']}, '
        'sessionToken=${token == null ? '<none>' : '${token.length > 16 ? token.substring(0, 16) : token}... (${token.length} chars)'}',
      );
    }
    if (account.email.trim().isNotEmpty) {
      await _store.put('customerEmail', account.email.trim());
      await _store.put('email', account.email.trim());
    }
    await _store.put('loginType', 'google');
    if (kDebugMode) {
      debugPrint('[GoogleAuth] === signInWithGoogle() SUCCESS ===');
    }
    notifyListeners();
    return data;
  }

  Future<Map<String, dynamic>> register({
    required String email,
    required String password,
    String? firstName,
    String? lastName,
    String? phoneNumber,
  }) async {
    final data = await _api.registerCustomer(
      email: email,
      password: password,
      firstName: firstName,
      lastName: lastName,
      phoneNumber: phoneNumber,
    );
    if (data['success'] != true) {
      throw ApiException(400, _message(data, 'Registration failed'));
    }
    return data;
  }

  Future<Map<String, dynamic>> confirmOtp({
    required String email,
    required String otpCode,
  }) async {
    final data = await _api.confirmCustomerOtp(email: email, otpCode: otpCode);
    if (data['success'] != true) {
      throw ApiException(400, _message(data, 'Invalid verification code'));
    }
    await _applySession(data, data['customer']);
    if (email.trim().isNotEmpty) {
      await _store.put('customerEmail', email.trim());
      await _store.put('email', email.trim());
    }
    await _store.put('loginType', 'email');
    await refreshProfile();
    return data;
  }

  Future<Map<String, dynamic>> upgradeToBroker({
    required String fullName,
    required String email,
    required String phoneNumber,
    String? brokerBrandName,
    String? idFrontUrl,
    String? idBackUrl,
    String? legalName,
    String? idNumber,
    String? otp,
  }) async {
    if (!isSignedIn) {
      throw ApiException(401, 'Sign in before upgrading to a broker account');
    }
    final data = await _api.upgradeCustomerToBroker(
      fullName: fullName,
      email: email,
      phoneNumber: phoneNumber,
      brokerBrandName: brokerBrandName,
      idFrontUrl: idFrontUrl,
      idBackUrl: idBackUrl,
      legalName: legalName,
      idNumber: idNumber,
      otp: otp,
    );
    if (data['success'] != true) {
      throw ApiException(400, _message(data, 'Broker upgrade failed'));
    }
    await BrokerSession.instance.applyLogin(
      data,
      email: data['email']?.toString() ?? email,
      phoneNumber: data['broker'] is Map
          ? (data['broker']['phoneNumber'] ?? phoneNumber).toString()
          : phoneNumber,
      brokerBrandName: brokerBrandName,
    );
    notifyListeners();
    return data;
  }

  Future<void> refreshProfile() async {
    if (!_flagSet) return;
    try {
      final profile = await _api.getCustomerProfile();
      await _storeProfile(profile);
      notifyListeners();
    } catch (_) {}
  }

  /// Re-establishes the broker identity/tokens for an upgraded customer whose
  /// short-lived broker access token has expired.
  Future<bool> refreshBrokerSession() async {
    if (!isSignedIn) return BrokerSession.instance.hasBrokerAccount;
    try {
      final data = await _api.fetchCustomerBrokerSession();
      if (data['isBroker'] == true) {
        final broker = data['broker'];
        await BrokerSession.instance.applyLogin(
          data,
          email: broker is Map
              ? broker['email']?.toString()
              : data['email']?.toString(),
          phoneNumber: broker is Map
              ? broker['phoneNumber']?.toString()
              : data['phoneNumber']?.toString(),
          brokerBrandName: broker is Map
              ? broker['brokerBrandName']?.toString()
              : data['brokerBrandName']?.toString(),
        );
        return true;
      }
      if (data['isBroker'] == false) {
        await BrokerSession.instance.clearAccount();
        return false;
      }
    } catch (_) {
      // Keep the previous broker state on transient failures.
    }
    return BrokerSession.instance.hasBrokerAccount;
  }

  Future<void> signOut() async {
    if (_flagSet) {
      try {
        await _api.logoutCustomer();
      } catch (_) {}
      try {
        await PushService.instance.unregister();
      } catch (_) {}
    }
    try {
      await GoogleAuthService.instance.signOut();
    } catch (_) {}
    await _store.delete('isCustomerLoggedIn');
    await _store.delete('customerId');
    await _store.delete('customerEmail');
    await _store.delete('customerFirstName');
    await _store.delete('customerLastName');
    await _store.delete('customerPhone');
    await _store.delete('userID');
    await _store.delete('username');
    await _store.delete('email');
    await _store.delete('phoneNumber');
    await _store.delete('loginType');
    await _store.delete('sessionID');
    await _store.delete('sessionUuid');
    await _store.delete('savedProperties');
    try {
      await Hive.box('notifications').delete('items');
    } catch (_) {}
    await BrokerSession.instance.clearAccount();
    try {
      await _api.ensureCustomerSession(force: true);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _applySession(
    Map<String, dynamic> data,
    Object? customer,
  ) async {
    final session = data['session'];
    final token = session is Map
        ? (session['sessionToken'] ?? session['token'])?.toString()
        : (data['sessionToken'] ?? data['token'])?.toString();
    if (token == null || token.isEmpty) {
      throw ApiException(401, _message(data, 'Sign in failed'));
    }
    await _store.put('sessionID', token);
    await _store.put('isCustomerLoggedIn', true);
    if (customer is Map) {
      await _storeProfile(Map<String, dynamic>.from(customer));
    }
    await refreshBrokerSession();
    notifyListeners();
  }

  Future<void> _storeProfile(Map<String, dynamic> profile) async {
    final id = (profile['id'] ?? profile['customerId'])?.toString() ?? '';
    final mail = profile['email']?.toString() ?? '';
    final first = profile['firstName']?.toString() ?? '';
    final last = profile['lastName']?.toString() ?? '';
    final phone =
        (profile['phoneNumber'] ?? profile['phone'])?.toString() ?? '';

    if (id.isNotEmpty) {
      await _store.put('customerId', id);
      await _store.put('userID', id);
    }
    if (mail.isNotEmpty) {
      await _store.put('customerEmail', mail);
      await _store.put('email', mail);
    }
    if (first.isNotEmpty) await _store.put('customerFirstName', first);
    if (last.isNotEmpty) await _store.put('customerLastName', last);
    if (phone.isNotEmpty) {
      await _store.put('customerPhone', phone);
      await _store.put('phoneNumber', phone);
    }
    final name = '$first $last'.trim();
    if (name.isNotEmpty) await _store.put('username', name);
    if (id.isNotEmpty) {
      try {
        await _api.linkCurrentDeviceToAccount(customerId: id);
      } catch (_) {}
      // Promote the push registration from device scope to the account, so
      // alerts queued while browsing anonymously now reach this login.
      try {
        await PushService.instance.syncAfterLogin();
      } catch (_) {}
    }
  }

  String _message(Map<String, dynamic> data, String fallback) {
    final value = data['message'];
    if (value == null) return fallback;
    if (value is List) return value.join(', ');
    return value.toString();
  }

  DateTime? _jwtExpiry(String token) {
    try {
      final parts = token.split('.');
      if (parts.length < 3) return null;
      final payload = base64Url.normalize(parts[1]);
      final data = jsonDecode(utf8.decode(base64Url.decode(payload)));
      final exp = data['exp'];
      if (exp is int) return DateTime.fromMillisecondsSinceEpoch(exp * 1000);
      if (exp is String) {
        return DateTime.fromMillisecondsSinceEpoch(
          (int.tryParse(exp) ?? 0) * 1000,
        );
      }
    } catch (_) {}
    return null;
  }
}
