import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:hive/hive.dart';
import 'package:zcanopy/config/api_config.dart';
import 'package:zcanopy/services/broker_session.dart';
import 'package:zcanopy/services/device_identity.dart';
import 'package:zcanopy/services/endpoints.dart';
import 'package:zcanopy/services/funnel_tracker.dart';
import 'package:zcanopy/utils/property_normalizer.dart';

class ApiException implements Exception {
  ApiException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => 'ApiException($statusCode): $message';
}

class GatewayApi {
  GatewayApi._() {
    FunnelTransport.instance.handler =
        (events, {intent}) => recordFunnelEvents(events, intent: intent);
  }

  static final GatewayApi instance = GatewayApi._();

  factory GatewayApi() => instance;

  Box get _store => Hive.box('myStore');

  String? get sessionToken => ApiConfig.sessionToken;

  bool get hasCustomerAccount => _store.get('isCustomerLoggedIn') == true;

  Future<void> _clearCustomerAccount() async {
    await _store.put('isCustomerLoggedIn', false);
    await _store.delete('customerId');
    await _store.delete('customerEmail');
    await _store.delete('customerFirstName');
    await _store.delete('customerLastName');
    await _store.delete('customerPhone');
    await _store.delete('savedProperties');
  }

  // ==================== TRANSPORT ====================

  bool _isBrokerPath(String path) {
    return path.startsWith('/properties') ||
        path.startsWith('/brokers') ||
        path.startsWith('/web/broker') ||
        path.startsWith('/broker/');
  }

  Future<bool>? _brokerRefreshInFlight;

  Future<bool> _refreshBrokerAccessToken() {
    final inFlight = _brokerRefreshInFlight;
    if (inFlight != null) return inFlight;

    final future = _performBrokerRefresh();
    _brokerRefreshInFlight = future;
    return future.whenComplete(() {
      if (identical(_brokerRefreshInFlight, future)) {
        _brokerRefreshInFlight = null;
      }
    });
  }

  Future<bool> _performBrokerRefresh() async {
    final refresh = BrokerSession.instance.refreshToken;
    if (refresh == null || refresh.isEmpty) return false;
    try {
      final data = await refreshBrokerToken(refresh);
      await BrokerSession.instance.applyLogin(
        data,
        email: BrokerSession.instance.email,
        phoneNumber: BrokerSession.instance.phoneNumber,
        brokerBrandName: BrokerSession.instance.brandName,
      );
      return BrokerSession.instance.isSignedIn;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, String>> _headers([Uri? uri]) async {
    final headers = Map<String, String>.from(ApiConfig.headers);
    headers['x-device-id'] = await DeviceIdentity.value();
    if (uri != null && _isBrokerPath(uri.path)) {
      final broker = BrokerSession.instance;
      if (!broker.isSignedIn && broker.hasBrokerAccount) {
        await _refreshBrokerAccessToken();
      }
      if (broker.isSignedIn) {
        headers.addAll(broker.headers);
      }
    }
    return headers;
  }

  Future<Map<String, dynamic>> _send(
    String method,
    Uri uri, {
    Object? body,
    bool retryOnUnauthorized = true,
    Duration? timeout,
  }) async {
    final headers = await _headers(uri);
    http.Response response;

    try {
      if (method == 'GET') {
        response = await http
            .get(uri, headers: headers)
            .timeout(timeout ?? const Duration(seconds: 30));
      } else {
        response = await http
            .post(
              uri,
              headers: headers,
              body: body == null ? null : jsonEncode(body),
            )
            .timeout(timeout ?? const Duration(seconds: 45));
      }
    } catch (e) {
      throw ApiException(0, 'Network error: $e');
    }

    if (response.statusCode == 401 && retryOnUnauthorized) {
      if (_isBrokerPath(uri.path)) {
        // Proactive refresh relies on the JWT carrying a parsable `exp`; when it
        // does not, an expired broker token used to fail the request outright.
        final refreshed = await _refreshBrokerAccessToken();
        if (refreshed) {
          return _send(
            method,
            uri,
            body: body,
            retryOnUnauthorized: false,
            timeout: timeout,
          );
        }
      } else if (hasCustomerAccount) {
        await _clearCustomerAccount();
        final fresh = await ensureCustomerSession(force: true);
        if (fresh != null) {
          return _send(
            method,
            uri,
            body: body,
            retryOnUnauthorized: false,
            timeout: timeout,
          );
        }
      }
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, _messageOf(response.body));
    }

    return _shape(uri, method, decode(response.body));
  }

  Future<Map<String, dynamic>> _put(Uri uri, {Object? body}) async {
    final response = await http
        .put(
          uri,
          headers: await _headers(uri),
          body: body == null ? null : jsonEncode(body),
        )
        .timeout(const Duration(seconds: 45));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, _messageOf(response.body));
    }
    return decode(response.body);
  }

  static Map<String, dynamic> decode(String raw) {
    if (raw.trim().isEmpty) return {'success': true};
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      decoded.putIfAbsent('success', () => true);
      return decoded;
    }
    if (decoded is List) return {'items': decoded, 'success': true};
    return {'data': decoded, 'success': true};
  }

  static const List<String> _listKeys = [
    'properties',
    'items',
    'data',
    'results',
    'bookings',
    'transactions',
    'notifications',
    'favorites',
    'comments',
  ];

  Map<String, dynamic> _withProperties(Map<String, dynamic> data) {
    if (data['properties'] is List) {
      data['properties'] = normalizeProperties(data['properties']);
      return data;
    }
    for (final key in _listKeys) {
      if (data[key] is List) {
        data['properties'] = normalizeProperties(data[key]);
        return data;
      }
    }
    return data;
  }

  Map<String, dynamic> _withList(Map<String, dynamic> data, String key) {
    if (data[key] is List) return data;
    for (final candidate in _listKeys) {
      if (data[candidate] is List) {
        data[key] = data[candidate];
        return data;
      }
    }
    data[key] = data[key] is List ? data[key] : <dynamic>[];
    return data;
  }

  Map<String, dynamic> _withDetails(Map<String, dynamic> data) {
    final nested = data['property'];
    if (nested is Map) {
      return normalizeProperty(Map<String, dynamic>.from(nested));
    }
    if (data.containsKey('properties') && data['properties'] is List) {
      final list = normalizeProperties(data['properties']);
      if (list.isNotEmpty) return list.first;
    }
    return normalizeProperty(data);
  }

  Map<String, dynamic> _shape(
    Uri uri,
    String method,
    Map<String, dynamic> data,
  ) {
    final path = uri.path;
    final isRetrieve = method == 'POST' && path.contains('retrieve');
    if (method != 'GET' && !isRetrieve) return data;

    bool has(String segment) => path.contains(segment);

    if (has('/properties/details')) return _withDetails(data);
    if (has('/searches')) return _withList(data, 'searches');
    if (has('/favorites')) {
      final out = _withProperties(data);
      out['properties'] ??= <dynamic>[];
      out['favorites'] = out['properties'];
      return out;
    }
    if (has('/comments')) return _withList(data, 'comments');
    if (has('/notifications')) return _withList(data, 'notifications');
    if (has('transaction')) return _withList(data, 'transactions');
    if (has('/bookings') || path.endsWith('/bookings')) {
      return _withList(data, 'bookings');
    }
    if (has('/search') ||
        has('/nearby') ||
        has('/featured') ||
        has('/customer/properties') ||
        has('get_properties') ||
        has('broker-properties')) {
      return _withProperties(data);
    }
    return data;
  }

  String _messageOf(String body) {
    try {
      final data = jsonDecode(body);
      if (data is Map && data['message'] != null) {
        final message = data['message'];
        if (message is List) return message.join(', ');
        return message.toString();
      }
    } catch (_) {}
    return body.isEmpty ? 'Request failed' : body;
  }

  // ==================== SESSION ====================

  Future<String?> ensureCustomerSession({
    String deviceId = '',
    bool force = false,
  }) async {
    if (!force) {
      final existing = sessionToken;
      if (existing != null && existing.isNotEmpty) return existing;
    }

    final data = await _send(
      'POST',
      Endpoints.uri(Endpoints.customerSession),
      body: {
        'deviceId': deviceId.isEmpty ? await DeviceIdentity.value() : deviceId,
        'ttlSeconds': 604800,
      },
      retryOnUnauthorized: false,
    );

    final token = (data['sessionToken'] ?? data['sessionId'])?.toString();
    if (token != null && token.isNotEmpty) {
      await _store.put('sessionID', token);
      final sessionId = data['sessionId']?.toString();
      if (sessionId != null && sessionId.isNotEmpty) {
        await _store.put('sessionUuid', sessionId);
      }
      return token;
    }
    return null;
  }

  Future<bool> validateSession() async {
    final token = sessionToken;
    if (token == null || token.isEmpty) {
      final fresh = await ensureCustomerSession();
      return fresh != null && fresh.isNotEmpty;
    }

    final expiry = _jwtExpiry(token);
    if (expiry == null) return true;

    if (expiry.isAfter(DateTime.now().add(const Duration(seconds: 60)))) {
      return true;
    }

    if (hasCustomerAccount) await _clearCustomerAccount();
    final fresh = await ensureCustomerSession(force: true);
    return fresh != null && fresh.isNotEmpty;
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

  Future<void> logoutSession() async {
    final token = sessionToken;
    if (token == null || token.isEmpty) return;
    try {
      await _send(
        'POST',
        Endpoints.uri(Endpoints.logoutUser),
        body: {'userID': token},
        retryOnUnauthorized: false,
      );
    } catch (_) {}
    await _store.delete('sessionID');
    await _store.delete('sessionUuid');
  }

  // ==================== BROKER AUTH ====================

  Future<Map<String, dynamic>> registerBroker({
    required String fullName,
    required String email,
    required String phoneNumber,
    String? idFrontUrl,
    String? idBackUrl,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.brokerRegister),
      body: {
        'fullName': fullName.trim(),
        'email': email.trim(),
        'phoneNumber': phoneNumber.trim(),
        if (idFrontUrl != null && idFrontUrl.isNotEmpty)
          'idFrontUrl': idFrontUrl,
        if (idBackUrl != null && idBackUrl.isNotEmpty) 'idBackUrl': idBackUrl,
      },
      retryOnUnauthorized: false,
    );
  }

  Future<Map<String, dynamic>> sendBrokerOtp({
    required String email,
    required String phoneNumber,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.brokerOtpSend),
      body: {'email': email.trim(), 'phoneNumber': phoneNumber.trim()},
      retryOnUnauthorized: false,
    );
  }

  Future<Map<String, dynamic>> verifyBrokerOtp({
    required String email,
    required String phoneNumber,
    required String emailCode,
    required String phoneCode,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.brokerOtpVerify),
      body: {
        'email': email.trim(),
        'phoneNumber': phoneNumber.trim(),
        'emailCode': emailCode.trim(),
        'phoneCode': phoneCode.trim(),
      },
      retryOnUnauthorized: false,
    );
  }

  Future<Map<String, dynamic>> setupBroker({
    required String brokerCode,
    required String password,
    required String brokerBrandName,
    String? deviceId,
  }) async {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.brokerSetup),
      body: {
        'brokerCode': brokerCode.trim(),
        'password': password,
        'deviceId': deviceId ?? await DeviceIdentity.value(),
        'brokerBrandName': brokerBrandName.trim(),
      },
      retryOnUnauthorized: false,
    );
  }

  Future<Map<String, dynamic>> loginBroker({
    required String email,
    required String password,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.brokerLogin),
      body: {'email': email.trim(), 'password': password, 'type': 'broker'},
      retryOnUnauthorized: false,
    );
  }

  Future<Map<String, dynamic>> refreshBrokerToken(String refreshToken) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.authRefresh),
      body: {'token': refreshToken},
      retryOnUnauthorized: false,
    );
  }

  Future<Map<String, dynamic>> getBrokerMe() {
    return _send('GET', Endpoints.uri(Endpoints.brokerMe));
  }

  // ==================== CUSTOMER AUTH ====================

  Future<Map<String, dynamic>> loginCustomer({
    required String email,
    required String password,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.customerLogin),
      body: {'email': email.trim(), 'password': password},
      retryOnUnauthorized: false,
    );
  }

  Future<Map<String, dynamic>> loginCustomerGoogle({
    required String googleId,
    String? email,
    String? firstName,
    String? lastName,
  }) async {
    final uri = Endpoints.uri(Endpoints.customerLoginGoogle);
    final body = {
      'googleId': googleId,
      if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
      if (firstName != null && firstName.trim().isNotEmpty)
        'firstName': firstName.trim(),
      if (lastName != null && lastName.trim().isNotEmpty)
        'lastName': lastName.trim(),
    };
    if (kDebugMode) {
      debugPrint('[GoogleAuth] HTTP -> POST $uri');
      debugPrint('[GoogleAuth] HTTP -> body: $body');
    }
    try {
      final data = await _send(
        'POST',
        uri,
        body: body,
        retryOnUnauthorized: false,
      );
      if (kDebugMode) {
        debugPrint('[GoogleAuth] HTTP <- 200 OK, keys: ${data.keys.toList()}');
      }
      return data;
    } on ApiException catch (e) {
      if (kDebugMode) {
        debugPrint('[GoogleAuth] HTTP <- FAILED status=${e.statusCode}: ${e.message}');
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> registerCustomer({
    required String email,
    required String password,
    String? firstName,
    String? lastName,
    String? phoneNumber,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.customerRegister),
      body: {
        'email': email.trim(),
        'password': password,
        if (firstName != null && firstName.isNotEmpty) 'firstName': firstName,
        if (lastName != null && lastName.isNotEmpty) 'lastName': lastName,
        if (phoneNumber != null && phoneNumber.isNotEmpty)
          'phoneNumber': phoneNumber,
      },
      retryOnUnauthorized: false,
    );
  }

  Future<Map<String, dynamic>> confirmCustomerOtp({
    required String email,
    required String otpCode,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.customerConfirmOtp),
      body: {'email': email.trim(), 'otpCode': otpCode.trim()},
      retryOnUnauthorized: false,
    );
  }

  Future<Map<String, dynamic>> getCustomerProfile() {
    return _send('GET', Endpoints.uri(Endpoints.customerProfile));
  }

  Future<Map<String, dynamic>> upgradeCustomerToBroker({
    required String fullName,
    required String email,
    required String phoneNumber,
    String? brokerBrandName,
    String? idFrontUrl,
    String? idBackUrl,
    String? legalName,
    String? idNumber,
    String? otp,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.customerBrokerUpgrade),
      body: {
        'fullName': fullName,
        'email': email,
        'phoneNumber': phoneNumber,
        if (brokerBrandName != null && brokerBrandName.isNotEmpty)
          'brokerBrandName': brokerBrandName,
        if (idFrontUrl != null && idFrontUrl.isNotEmpty)
          'idFrontUrl': idFrontUrl,
        if (idBackUrl != null && idBackUrl.isNotEmpty) 'idBackUrl': idBackUrl,
        if (legalName != null && legalName.isNotEmpty) 'legalName': legalName,
        if (idNumber != null && idNumber.isNotEmpty) 'idNumber': idNumber,
        if (otp != null && otp.isNotEmpty) 'otp': otp,
      },
    );
  }

  Future<Map<String, dynamic>> sendBrokerUpgradeOtp({
    required String email,
    required String phoneNumber,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.customerBrokerUpgradeOtpSend),
      body: {'email': email.trim(), 'phoneNumber': phoneNumber.trim()},
    );
  }

  Future<Map<String, dynamic>> verifyBrokerUpgradeOtp({
    required String email,
    required String phoneNumber,
    required String otp,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.customerBrokerUpgradeOtpVerify),
      body: {
        'email': email.trim(),
        'phoneNumber': phoneNumber.trim(),
        'otp': otp.trim(),
      },
    );
  }

  Future<Map<String, dynamic>> fetchCustomerBrokerSession() async {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.customerBrokerSession),
      body: {'deviceId': await DeviceIdentity.value()},
    );
  }

  Future<Map<String, dynamic>> updateCustomerPhone(String phoneNumber) {
    return _put(
      Endpoints.uri(Endpoints.customerPhone),
      body: {'phoneNumber': phoneNumber},
    );
  }

  Future<Map<String, dynamic>> logoutCustomer() {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.customerLogout),
      retryOnUnauthorized: false,
    );
  }

  Future<Map<String, dynamic>> sendForgotPasswordOtp(String email) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.forgotPasswordSend),
      body: {'email': email.trim()},
      retryOnUnauthorized: false,
    );
  }

  Future<Map<String, dynamic>> verifyForgotPasswordOtp({
    required String email,
    required String otp,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.forgotPasswordVerify),
      body: {'email': email.trim(), 'otp': otp.trim()},
      retryOnUnauthorized: false,
    );
  }

  Future<Map<String, dynamic>> resetCustomerPassword({
    required String email,
    required String password,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.forgotPasswordReset),
      body: {'email': email.trim(), 'password': password},
      retryOnUnauthorized: false,
    );
  }

  // ==================== PROPERTIES ====================

  Future<Map<String, dynamic>> getCustomerProperties({
    int page = 1,
    int limit = 12,
    double? lat,
    double? lng,
    double radiusKm = 25,
    String? propertyType,
    String? listingKind,
    bool? hasVideoTour,
  }) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.customerProperties, {
        'page': page,
        'limit': limit,
        'lat': lat,
        'lng': lng,
        'radiusKm': radiusKm,
        'propertyType': propertyType,
        'listingKind': listingKind,
        'hasVideoTour': hasVideoTour == true ? 'true' : null,
      }),
    );
  }

  Future<Map<String, dynamic>> getCustomerAllProperties({
    int page = 1,
    int limit = 12,
    double? lat,
    double? lng,
    double radiusKm = 25,
    String? propertyType,
    String? listingKind,
    bool? hasVideoTour,
  }) async {
    final data = await _send(
      'GET',
      Endpoints.uri(Endpoints.customerAllProperties, {
        'page': page,
        'limit': limit,
        'lat': lat,
        'lng': lng,
        'radiusKm': radiusKm,
        'propertyType': propertyType,
        'listingKind': listingKind,
        'hasVideoTour': hasVideoTour == true ? 'true' : null,
      }),
    );
    return _withProperties(data);
  }

  Future<Map<String, dynamic>> getExplorerProperties({
    int page = 1,
    int limit = 12,
    String? location,
    String? propertyType,
    String? listingKind,
    bool? hasVideoTour,
    String? brokerCode,
    String? brokerBrandName,
    String? subCounty,
    String? district,
    num? minPrice,
    num? maxPrice,
  }) async {
    final data = await _send(
      'GET',
      Endpoints.uri(Endpoints.customerExplorer, {
        'page': page,
        'limit': limit,
        'location': location,
        'propertyType': propertyType,
        'listingKind': listingKind,
        'hasVideoTour': hasVideoTour == true ? 'true' : null,
        'brokerCode': brokerCode,
        'brokerBrandName': brokerBrandName,
        'subCounty': subCounty,
        'district': district,
        'minPrice': minPrice,
        'maxPrice': maxPrice,
      }),
    );
    return _withProperties(data);
  }

  Future<Map<String, dynamic>> getVideoTours({
    int page = 1,
    int limit = 12,
    String? propertyType,
    String? listingKind,
  }) async {
    final data = await _send(
      'GET',
      Endpoints.uri(Endpoints.customerVideoTours, {
        'page': page,
        'limit': limit,
        'propertyType': propertyType,
        'listingKind': listingKind,
        'hasVideoTour': 'true',
      }),
    );
    return _withProperties(data);
  }

  Future<Map<String, dynamic>> getPropertyDetails({
    required String propertyId,
  }) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.customerPropertyDetails, {
        'propertyId': propertyId,
      }),
    );
  }

  Future<Map<String, dynamic>> searchProperties({
    String? query,
    String? location,
    String? propertyType,
    String? listingKind,
    bool? hasVideoTour,
    String? subCounty,
    String? district,
    num? minPrice,
    num? maxPrice,
    double? lat,
    double? lng,
    double? radiusKm,
    int page = 1,
    int limit = 12,
  }) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.listingsSearch, {
        'query': query,
        'location': location,
        'propertyType': propertyType,
        'listingKind': listingKind,
        'hasVideoTour': hasVideoTour == true ? 'true' : null,
        'subCounty': subCounty,
        'district': district,
        'minPrice': minPrice,
        'maxPrice': maxPrice,
        'lat': lat,
        'lng': lng,
        'radiusKm': radiusKm,
        'page': page,
        'limit': limit,
        'sessionToken': sessionToken,
      }),
    );
  }

  Future<Map<String, dynamic>> getNearbyProperties({
    required double lat,
    required double long,
    double radiusKm = 25,
    String? propertyType,
    String? listingKind,
    bool? hasVideoTour,
    int page = 1,
    int limit = 20,
  }) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.listingsNearby, {
        'lat': lat,
        'long': long,
        'radiusKm': radiusKm,
        'propertyType': propertyType,
        'listingKind': listingKind,
        'hasVideoTour': hasVideoTour == true ? 'true' : null,
        'page': page,
        'limit': limit,
        'sessionToken': sessionToken,
      }),
    );
  }

  Future<Map<String, dynamic>> getFeaturedProperties({int limit = 6}) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.featuredProperties, {'limit': limit}),
    );
  }

  Future<Map<String, dynamic>> getBrokerPropertiesForCustomer({
    required String brokerCode,
    int page = 1,
    int limit = 12,
  }) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.customerBrokerProperties, {
        'brokerCode': brokerCode,
        'page': page,
        'limit': limit,
        'sessionToken': sessionToken,
      }),
    );
  }

  Future<Map<String, dynamic>> getOwnerProperties({
    required String brokerCode,
    int page = 1,
    int limit = 50,
    String? location,
    String? propertyType,
  }) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.listingsProperties, {
        'user_id': brokerCode,
        'page': page,
        'limit': limit,
        'location': location,
        'propertyType': propertyType,
        'sessionToken': sessionToken,
      }),
    );
  }

  Future<Map<String, dynamic>> resolveLocationName({
    required double lat,
    required double long,
  }) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.resolveLocationName, {'lat': lat, 'long': long}),
    );
  }

  Future<Map<String, dynamic>> getCurrentLocation({
    required double lat,
    required double long,
  }) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.currentLocation, {'lat': lat, 'long': long}),
    );
  }

  // ==================== FAVORITES ====================

  Future<Map<String, dynamic>> toggleFavorite({
    required String propertyId,
    String? propertyTitle,
    String? propertyLocation,
    String? brokerCode,
    String? imageUrl,
    num? price,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.favoritesToggle),
      body: {
        'propertyId': propertyId,
        if (propertyTitle != null) 'propertyTitle': propertyTitle,
        if (propertyLocation != null) 'propertyLocation': propertyLocation,
        if (brokerCode != null) 'brokerCode': brokerCode,
        if (imageUrl != null) 'imageUrl': imageUrl,
        if (price != null) 'price': price,
      },
    );
  }

  Future<Map<String, dynamic>> getFavorites({int page = 1, int limit = 50}) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.favorites, {'page': page, 'limit': limit}),
    );
  }

  // ==================== COMMENTS ====================

  Future<Map<String, dynamic>> addComment({
    required String propertyId,
    required String customerName,
    required String customerPhone,
    String? customerEmail,
    required String comment,
    num? rating,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.comments),
      body: {
        'propertyId': propertyId,
        'customerName': customerName,
        'customerPhone': customerPhone,
        if (customerEmail != null && customerEmail.isNotEmpty)
          'customerEmail': customerEmail,
        'comment': comment,
        if (rating != null) 'rating': rating,
      },
    );
  }

  Future<Map<String, dynamic>> getPropertyComments({
    required String propertyId,
    int page = 1,
    int limit = 10,
  }) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.propertyComments(propertyId), {
        'page': page,
        'limit': limit,
      }),
    );
  }

  // ==================== SEARCH HISTORY ====================

  Future<Map<String, dynamic>> recordSearch({
    String? query,
    String? location,
    num? radius,
    String? propertyType,
    String? listingKind,
    bool? hasVideoTour,
    String? customerId,
    Map<String, dynamic>? filters,
    List<String>? resultPropertyIds,
    int? resultCount,
    num? minPrice,
    num? maxPrice,
    String? subCounty,
    String? district,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.searchRecord),
      body: {
        if (query != null) 'query': query,
        if (location != null) 'location': location,
        if (radius != null) 'radius': radius,
        if (propertyType != null) 'propertyType': propertyType,
        if (listingKind != null) 'listingKind': listingKind,
        if (hasVideoTour != null) 'hasVideoTour': hasVideoTour,
        if (customerId != null) 'customerId': customerId,
        if (filters != null) 'filters': filters,
        if (resultPropertyIds != null) 'resultPropertyIds': resultPropertyIds,
        if (resultCount != null) 'resultCount': resultCount,
        if (minPrice != null) 'minPrice': minPrice,
        if (maxPrice != null) 'maxPrice': maxPrice,
        if (subCounty != null) 'subCounty': subCounty,
        if (district != null) 'district': district,
        'sessionToken': sessionToken,
      },
    );
  }

  Future<Map<String, dynamic>> retrieveSearches({
    int page = 1,
    int limit = 10,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.searchesRetrieve),
      body: {'sessionToken': sessionToken, 'page': page, 'limit': limit},
    );
  }

  Future<Map<String, dynamic>> getSearches({int page = 1, int limit = 10}) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.searches, {'page': page, 'limit': limit}),
    );
  }

  // ==================== BOOKINGS ====================

  Future<Map<String, dynamic>> getCustomerBookings({
    int page = 1,
    int limit = 10,
  }) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.customerBookings, {'page': page, 'limit': limit}),
    );
  }

  Future<Map<String, dynamic>> getBookingsBySession() {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.bookingsBySession, {
        'sessionToken': sessionToken,
      }),
    );
  }

  Future<Map<String, dynamic>> getBookingsByPhone({
    required String customerPhone,
    int page = 1,
    int limit = 10,
  }) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.customerBookingsPhone, {
        'customerPhone': customerPhone,
        'page': page,
        'limit': limit,
      }),
    );
  }

  Future<Map<String, dynamic>> getLegacyBookings({
    required String brokerCode,
    int page = 1,
    int limit = 10,
  }) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.legacyBookings, {
        'user_id': brokerCode,
        'page': page,
        'limit': limit,
      }),
    );
  }

  Future<Map<String, dynamic>> retrieveBooking({
    required String code,
    required String phoneNumber,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.bookingsRetrieve),
      body: {'code': code, 'phoneNumber': phoneNumber},
    );
  }

  Future<Map<String, dynamic>> retrieveBookingByCode({
    required String bookingCode,
    required String customerPhone,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.bookingsRetrieveByCode),
      body: {'bookingCode': bookingCode, 'customerPhone': customerPhone},
    );
  }

  Future<Map<String, dynamic>> createBooking({
    required String propertyId,
    required String customerName,
    required String customerPhone,
    String? customerEmail,
    String? date,
    num amount = 0,
    String reason = 'property_access',
    String status = 'pending',
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.customerBookings),
      // Booking runs a synchronous mobile-money collect that can wait up to
      // ~120s for the customer to approve the prompt on their handset.
      timeout: const Duration(seconds: 150),
      body: {
        'propertyId': propertyId,
        'customerName': customerName,
        'customerPhone': customerPhone,
        if (customerEmail != null && customerEmail.isNotEmpty)
          'customerEmail': customerEmail,
        if (date != null && date.isNotEmpty) 'date': date,
        'amount': amount,
        'reason': reason,
        'status': status,
      },
    );
  }

  Future<Map<String, dynamic>> declineBooking({
    required String transactionCode,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.declineBooking),
      body: {'bookingId': transactionCode},
    );
  }

  // ==================== PAYMENTS ====================

  Future<Map<String, dynamic>> getTransactions({int page = 1, int limit = 20}) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.customerTransactions, {
        'page': page,
        'limit': limit,
      }),
    );
  }

  Future<Map<String, dynamic>> getTransactionRecords({
    required String userId,
    int page = 1,
    int limit = 20,
  }) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.transactionRecords, {
        'user_id': userId,
        'page': page,
        'limit': limit,
      }),
    );
  }

  Future<Map<String, dynamic>> initiatePayment({
    required String phoneNumber,
    required num amount,
    required String userId,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.initiatePayment),
      body: {'phoneNumber': phoneNumber, 'amount': amount, 'userId': userId},
    );
  }

  Future<Map<String, dynamic>> initiatePropertyAccessPayment({
    required String propertyId,
    required num amount,
    String? customerName,
    String? customerPhone,
    String? customerEmail,
    String? date,
    String reason = 'property_access',
    String status = 'pending',
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.accessPayment),
      body: {
        'propertyId': propertyId,
        'amount': amount,
        if (customerName != null && customerName.isNotEmpty)
          'customerName': customerName,
        if (customerPhone != null && customerPhone.isNotEmpty)
          'customerPhone': customerPhone,
        if (customerEmail != null && customerEmail.isNotEmpty)
          'customerEmail': customerEmail,
        if (date != null) 'date': date,
        'reason': reason,
        'status': status,
      },
    );
  }

  Future<Map<String, dynamic>> retrievePayment({
    required String code,
    String? phoneNumber,
  }) {
    return _send(
      'GET',
      Endpoints.uri('${Endpoints.bookingsByCode}/${Uri.encodeComponent(code)}'),
    );
  }

  // ==================== WALLETS AND ESCROW ====================

  Future<Map<String, dynamic>> getCustomerWallet() {
    return _send('GET', Endpoints.uri(Endpoints.customerWallet));
  }

  Future<Map<String, dynamic>> getWebCustomerBookings({
    int page = 1,
    int limit = 20,
  }) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.webCustomerBookings, {
        'page': page,
        'limit': limit,
      }),
    );
  }

  Future<Map<String, dynamic>> setBookingEscrow({
    required String bookingCode,
    int escrowDays = 1,
    int escrowMinutes = 0,
    bool escrowEnabled = true,
    String? customerPhone,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.bookingEscrow(bookingCode)),
      body: {
        'escrowDays': escrowDays,
        'escrowMinutes': escrowMinutes,
        'escrowEnabled': escrowEnabled,
        if (customerPhone != null && customerPhone.isNotEmpty)
          'customerPhone': customerPhone,
      },
    );
  }

  Future<Map<String, dynamic>> releaseBookingFunds({
    required String bookingCode,
    String? customerPhone,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.bookingRelease(bookingCode)),
      body: {
        if (customerPhone != null && customerPhone.isNotEmpty)
          'customerPhone': customerPhone,
      },
    );
  }

  Future<Map<String, dynamic>> getBrokerBookings({
    int page = 1,
    int limit = 50,
  }) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.brokerBookings, {'page': page, 'limit': limit}),
    );
  }

  Future<Map<String, dynamic>> getBrokerWallet() {
    return _send('GET', Endpoints.uri(Endpoints.brokerWallet));
  }

  Future<Map<String, dynamic>> getBrokerWalletTransactions({
    int page = 1,
    int limit = 20,
  }) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.brokerWalletTransactions, {
        'page': page,
        'limit': limit,
      }),
    );
  }

  Future<Map<String, dynamic>> requestBrokerWithdrawalOtp({
    String? verificationId,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.brokerWithdrawOtp),
      body: {
        if (verificationId != null && verificationId.isNotEmpty)
          'verificationId': verificationId,
      },
    );
  }

  Future<Map<String, dynamic>> withdrawBrokerFunds({
    required num amount,
    required String phoneNumber,
    required String provider,
    String? payeeName,
    String? otp,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.brokerWithdraw),
      body: {
        'amount': amount,
        'phoneNumber': phoneNumber.trim(),
        'provider': provider,
        if (payeeName != null && payeeName.isNotEmpty) 'payeeName': payeeName,
        if (otp != null && otp.isNotEmpty) 'otp': otp,
      },
    );
  }

  // ==================== NOTIFICATIONS ====================

  /// The inbox is keyed by customer id and, for guests, by device id. Both are
  /// sent explicitly: the gateway can also read them from the bearer token and the
  /// x-device-id header, but rows are written against the customer id, so a request
  /// that resolves only the device shows an empty inbox.
  Map<String, dynamic> _inboxIdentity() {
    final customerId = _store.get('customerId')?.toString() ?? '';
    return {if (customerId.isNotEmpty) 'customerId': customerId};
  }

  Future<Map<String, dynamic>> getNotifications({
    int page = 1,
    int limit = 50,
  }) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.customerNotifications, {
        'page': page,
        'limit': limit,
        ..._inboxIdentity(),
      }),
    );
  }

  Future<Map<String, dynamic>> getUnreadNotificationCount() {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.notificationsUnreadCount, _inboxIdentity()),
    );
  }

  /// [all] marks the whole inbox; otherwise only the ids passed in.
  Future<Map<String, dynamic>> markNotificationsRead({
    List<String> ids = const [],
    bool all = false,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.notificationsRead),
      body: {'ids': ids, 'all': all, ..._inboxIdentity()},
    );
  }

  Future<Map<String, dynamic>> uploadPushToken({
    required String token,
    String platform = 'android',
  }) {
    final customerId = _store.get('customerId')?.toString() ?? '';
    return _send(
      'POST',
      Endpoints.uri(Endpoints.pushToken),
      body: {
        'token': token,
        'platform': platform,
        if (customerId.isNotEmpty) 'customerId': customerId,
      },
    );
  }

  Future<Map<String, dynamic>> releasePushToken(String token) {
    return _send(
      'POST',
      Endpoints.uri('${Endpoints.pushToken}/remove'),
      body: {'token': token},
    );
  }

  // ==================== FUNNEL TRACKING ====================

  Future<bool> recordFunnelEvents(
    List<Map<String, dynamic>> events, {
    Map<String, dynamic>? intent,
  }) async {
    if (events.isEmpty) return true;
    try {
      final customerId = _store.get('customerId')?.toString() ?? '';
      await _send(
        'POST',
        Endpoints.uri(Endpoints.activitySessionEvents),
        body: {
          'events': events,
          if (customerId.isNotEmpty) 'customerId': customerId,
          if (intent != null) 'intent': intent,
        },
      );
      return true;
    } catch (_) {
      // Tracking is best effort: a dropped batch is preferable to a retry storm.
      return false;
    }
  }

  // ==================== SUBSCRIPTIONS ====================

  Future<Map<String, dynamic>> getSubscriptionPackages() {
    return _send('GET', Endpoints.uri(Endpoints.subscriptionPackages));
  }

  Future<Map<String, dynamic>> getSubscriptionDetails({
    required String brokerCode,
  }) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.subscriptionDetails, {'brokerCode': brokerCode}),
    );
  }

  Future<Map<String, dynamic>> getBrokerDashboard() {
    return _send('GET', Endpoints.uri(Endpoints.brokerDashboard));
  }

  Future<Map<String, dynamic>> subscribeBroker({
    required String brokerId,
    required String tier,
    String? phoneNumber,
    String? paymentMethod,
  }) {
    return _send(
      'POST',
      Endpoints.uri('/brokers/$brokerId${Endpoints.brokerSubscribeSuffix}'),
      body: {
        'tier': tier,
        if (phoneNumber != null) 'phoneNumber': phoneNumber,
        if (paymentMethod != null) 'paymentMethod': paymentMethod,
      },
    );
  }

  Future<Map<String, dynamic>> cancelSubscription({
    required String brokerCode,
    String? password,
    String? emailOtp,
    String? sessionId,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.subscriptionCancel),
      body: {
        'brokerCode': brokerCode,
        if (password != null) 'password': password,
        if (emailOtp != null) 'emailOtp': emailOtp,
        if (sessionId != null) 'sessionId': sessionId,
      },
    );
  }

  Future<Map<String, dynamic>> getBroker(String brokerId) {
    return _send('GET', Endpoints.uri('/brokers/$brokerId'));
  }

  Future<Map<String, dynamic>> getCustomerBrokerSummary(String brokerCode) {
    return _send(
      'GET',
      Endpoints.uri(Endpoints.customerBrokerSummary(brokerCode)),
    );
  }

  // ==================== FEEDBACK / ACCOUNT ====================

  Future<Map<String, dynamic>> submitFeedback({
    String? brokerCode,
    required String email,
    required String phone,
    required String content,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.feedbackSubmit),
      body: {
        if (brokerCode != null && brokerCode.isNotEmpty)
          'brokerCode': brokerCode,
        'email': email,
        'phone': phone,
        'content': content,
      },
    );
  }

  Future<Map<String, dynamic>> requestAccountDeletionOtp({
    required String userId,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.accountDeletionOtp),
      body: {'userId': userId},
    );
  }

  Future<Map<String, dynamic>> deleteUserAccount({required String userId}) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.deleteUserAccount),
      body: {'userID': userId},
    );
  }

  Future<Map<String, dynamic>> changePasswordOtp({
    String? email,
    String? phoneNumber,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.changePasswordOtp),
      body: {
        if (email != null) 'email': email,
        if (phoneNumber != null) 'phoneNumber': phoneNumber,
      },
    );
  }

  Future<Map<String, dynamic>> updateUserField({
    required String id,
    required Map<String, dynamic> fields,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.updateUserField),
      body: {'id': id, 'fields': fields},
    );
  }

  Future<Map<String, dynamic>> saveUserInfo({
    required String userId,
    String? username,
    String? email,
    String? phoneNumber,
    String? location,
    String? photoURL,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.saveUserInfo),
      body: {
        'userId': userId,
        if (username != null) 'username': username,
        if (email != null) 'email': email,
        if (phoneNumber != null) 'phoneNumber': phoneNumber,
        if (location != null) 'location': location,
        if (photoURL != null) 'photoURL': photoURL,
      },
    );
  }

  // ==================== PROPERTIES (OWNER) ====================

  Future<Map<String, dynamic>> createProperty({
    required String brokerCode,
    required String title,
    required String description,
    required String propertyType,
    String? listingKind,
    int? bedrooms,
    int? bathrooms,
    String? measurement,
    double? areaSqm,
    required String location,
    required num price,
    num? brokerBookingFee,
    List<String> imageUrl = const [],
    List<String> videoUrl = const [],
    double? lat,
    double? lng,
    String? subCounty,
    String? district,
    int? maxProperties,
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.properties),
      body: {
        'brokersUniqueCode': brokerCode,
        if (maxProperties != null) 'maxProperties': maxProperties,
        'title': title,
        'description': description,
        'propertyType': propertyType,
        'listingKind': listingKind ?? 'rent',
        if (bedrooms != null) 'bedrooms': bedrooms,
        if (bathrooms != null) 'bathrooms': bathrooms,
        if (measurement != null && measurement.isNotEmpty)
          'measurement': measurement,
        if (areaSqm != null) 'areaSqm': areaSqm,
        'location': location,
        'price': price,
        if (brokerBookingFee != null) 'brokerBookingFee': brokerBookingFee,
        'imageUrl': imageUrl,
        'videoUrl': videoUrl,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
        if (subCounty != null) 'subCounty': subCounty,
        if (district != null) 'district': district,
      },
    );
  }

  Future<Map<String, dynamic>> updateProperty({
    required String propertyId,
    required Map<String, dynamic> updates,
  }) async {
    final response = await _send(
      'POST',
      Endpoints.uri('${Endpoints.properties}/$propertyId'),
      body: updates,
    );
    return response;
  }

  Future<Map<String, dynamic>> deleteProperty({required String propertyId}) {
    return _send(
      'POST',
      Endpoints.uri('${Endpoints.properties}/$propertyId/delete'),
    );
  }

  Future<Map<String, dynamic>> updatePropertyAvailability({
    required String propertyId,
    required bool isAvailable,
  }) {
    return _put(
      Endpoints.uri('${Endpoints.properties}/$propertyId/availability'),
      body: {'isAvailable': isAvailable},
    );
  }

  // ==================== UPLOAD ====================

  Future<Map<String, dynamic>> presignUpload({
    required String filename,
    required String contentType,
    String folder = 'properties',
  }) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.uploadPresign),
      body: {
        'filename': filename,
        'contentType': contentType,
        'folder': folder,
      },
    );
  }

  Future<Map<String, dynamic>> makeUploadPublic({required String key}) {
    return _send(
      'POST',
      Endpoints.uri(Endpoints.uploadPublic),
      body: {'key': key},
    );
  }

  // ==================== RECOMMENDATIONS / ACTIVITY ====================

  static Map<String, dynamic> _recommendationLocation(
    Map<String, dynamic> location,
  ) {
    final lat = location['lat'] is num
        ? location['lat'] as num
        : num.tryParse(location['lat']?.toString() ?? '');
    final lonRaw = location['lon'] ?? location['lng'];
    final lon = lonRaw is num ? lonRaw : num.tryParse(lonRaw?.toString() ?? '');
    final radiusRaw = location['radiusKm'] ?? location['radius'];
    final radiusKm = radiusRaw is num
        ? radiusRaw
        : num.tryParse(radiusRaw?.toString() ?? '');

    final boxRaw = location['box'];
    final box = boxRaw is Map ? Map<String, dynamic>.from(boxRaw) : location;
    final latMin = box['latMin'] is num
        ? box['latMin'] as num
        : num.tryParse(box['latMin']?.toString() ?? '');
    final latMax = box['latMax'] is num
        ? box['latMax'] as num
        : num.tryParse(box['latMax']?.toString() ?? '');
    final lonMin = box['lonMin'] is num
        ? box['lonMin'] as num
        : num.tryParse(box['lonMin']?.toString() ?? '');
    final lonMax = box['lonMax'] is num
        ? box['lonMax'] as num
        : num.tryParse(box['lonMax']?.toString() ?? '');
    final hasBox =
        latMin != null && latMax != null && lonMin != null && lonMax != null;

    final areas = location['areas'];
    return {
      if (lat != null && lon != null) 'lat': lat.toDouble(),
      if (lat != null && lon != null) 'lon': lon.toDouble(),
      'hasPoint': location['hasPoint'] == true || (lat != null && lon != null),
      if (radiusKm != null) 'radiusKm': radiusKm.toDouble(),
      'hasRadius': location['hasRadius'] == true || radiusKm != null,
      if (areas is List)
        'areas': areas
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList(),
      if (location['district']?.toString().isNotEmpty ?? false)
        'district': location['district'].toString(),
      if (location['city']?.toString().isNotEmpty ?? false)
        'city': location['city'].toString(),
      'hasBox': hasBox,
      if (hasBox) 'latMin': latMin.toDouble(),
      if (hasBox) 'latMax': latMax.toDouble(),
      if (hasBox) 'lonMin': lonMin.toDouble(),
      if (hasBox) 'lonMax': lonMax.toDouble(),
    };
  }

  Future<Map<String, dynamic>> getRecommendations({
    String? listingType,
    String? templateKey,
    String currency = 'UGX',
    List<String>? propertyTypes,
    num? budgetMin,
    num? budgetMax,
    int? bedrooms,
    int? bathrooms,
    num? minSizeSqm,
    Map<String, dynamic>? location,
    List<String>? amenities,
    List<String>? mustHaveAmenities,
    Map<String, double>? weights,
    int? minScore,
    int limit = 10,
    int offset = 0,
    String? query,
    bool personalize = true,
    bool strictPropertyType = true,
    bool strictMinPrice = true,
  }) {
    final customerId = _store.get('customerId')?.toString();
    final cleanLocation = location == null || location.isEmpty
        ? null
        : _recommendationLocation(location);
    return _send(
      'POST',
      Endpoints.uri(Endpoints.recommendations),
      body: {
        if (listingType != null && listingType.isNotEmpty)
          'listingType': listingType,
        if (templateKey != null && templateKey.isNotEmpty)
          'templateKey': templateKey,
        'currency': currency,
        'limit': limit,
        'hasLimit': limit > 0,
        'offset': offset,
        'hasOffset': offset != 0,
        'personalize': personalize,
        'strictPropertyType': strictPropertyType,
        'strictMinPrice': strictMinPrice,
        if (customerId != null && customerId.isNotEmpty)
          'customerId': customerId,
        if (propertyTypes != null && propertyTypes.isNotEmpty)
          'propertyTypes': propertyTypes,
        if (budgetMin != null) 'budgetMin': budgetMin.toDouble(),
        if (budgetMin != null) 'hasBudgetMin': true,
        if (budgetMax != null) 'budgetMax': budgetMax.toDouble(),
        if (budgetMax != null) 'hasBudgetMax': true,
        if (bedrooms != null) 'bedrooms': bedrooms,
        if (bedrooms != null) 'hasBedrooms': true,
        if (bathrooms != null) 'bathrooms': bathrooms,
        if (bathrooms != null) 'hasBathrooms': true,
        if (minSizeSqm != null) 'minSizeSqm': minSizeSqm.toDouble(),
        if (minSizeSqm != null) 'hasMinSizeSqm': true,
        if (cleanLocation != null) 'location': cleanLocation,
        if (amenities != null && amenities.isNotEmpty) 'amenities': amenities,
        if (mustHaveAmenities != null && mustHaveAmenities.isNotEmpty)
          'mustHaveAmenities': mustHaveAmenities,
        if (weights != null && weights.isNotEmpty) 'weights': weights,
        if (minScore != null) 'minScore': minScore,
        if (minScore != null) 'hasMinScore': true,
        if (query != null && query.isNotEmpty) 'query': query,
      },
    );
  }

  Future<List<Map<String, dynamic>>> getRecommendationProperties({
    String? listingType,
    String? templateKey,
    String currency = 'UGX',
    List<String>? propertyTypes,
    num? budgetMin,
    num? budgetMax,
    int? bedrooms,
    int? bathrooms,
    num? minSizeSqm,
    Map<String, dynamic>? location,
    List<String>? amenities,
    // Null by design: the minimum score is an admin-controlled setting, and this
    // client-side default was overriding it on every home and explore request.
    int? minScore,
    int limit = 12,
    int offset = 0,
    String? query,
    bool personalize = true,
  }) async {
    final data = await getRecommendations(
      listingType: listingType,
      templateKey: templateKey,
      currency: currency,
      propertyTypes: propertyTypes,
      budgetMin: budgetMin,
      budgetMax: budgetMax,
      bedrooms: bedrooms,
      bathrooms: bathrooms,
      minSizeSqm: minSizeSqm,
      location: location,
      amenities: amenities,
      minScore: minScore,
      limit: limit,
      offset: offset,
      query: query,
      personalize: personalize,
    );
    final raw = data['items'];
    if (raw is! List) return const <Map<String, dynamic>>[];
    return raw.whereType<Map>().map((e) {
      final match = Map<String, dynamic>.from(e);
      final listing = match['listing'];
      final normalized = listing is Map
          ? normalizeProperty(Map<String, dynamic>.from(listing))
          : <String, dynamic>{};
      normalized['score'] = match['score'];
      normalized['breakdown'] = match['breakdown'];
      normalized['reasons'] = match['reasons'];
      return normalized;
    }).toList();
  }

  Future<Map<String, dynamic>> getSimilarProperties({
    required String propertyId,
    int limit = 6,
    int? minScore,
    String? listingKind,
    String? propertyType,
  }) async {
    final customerId = _store.get('customerId')?.toString();
    try {
      final data = await _send(
        'GET',
        Endpoints.uri(Endpoints.similarListings(propertyId), {
          'limit': limit,
          // omitted unless the caller chose one, so the admin minimum applies
          'minScore': minScore,
          if (customerId != null && customerId.isNotEmpty)
            'customerId': customerId,
        }),
      );
      final props = _withProperties(data)['properties'];
      if (props is List && props.isNotEmpty) return _withProperties(data);
    } catch (_) {}

    final fallback = await searchProperties(
      query: '',
      propertyType: propertyType,
      listingKind: listingKind,
      limit: 12,
      page: 1,
    );
    final normalized = _withProperties(fallback);
    final props = normalized['properties'];
    if (props is List) {
      normalized['properties'] = props
          .whereType<Map<String, dynamic>>()
          .where((p) => p['id']?.toString() != propertyId)
          .take(limit)
          .toList();
    }
    return normalized;
  }

  Future<void> recordPropertyView({
    required String propertyId,
    String source = 'mobile_details',
  }) async {
    if (propertyId.trim().isEmpty) return;
    final customerId = _store.get('customerId')?.toString();
    await _send(
      'POST',
      Endpoints.uri(Endpoints.activityViewed),
      body: {
        'propertyId': propertyId,
        'source': source,
        if (customerId != null && customerId.isNotEmpty)
          'customerId': customerId,
      },
    );
  }

  Future<void> linkCurrentDeviceToAccount({String? customerId}) async {
    final id = (customerId ?? _store.get('customerId')?.toString() ?? '')
        .trim();
    if (id.isEmpty) return;
    await _send(
      'POST',
      Endpoints.uri(Endpoints.activityLinkDevice),
      body: {'customerId': id},
    );
  }

  Future<List<Map<String, dynamic>>> getRecommendationTemplates() async {
    final data = await _send(
      'GET',
      Endpoints.uri(Endpoints.recommendationTemplates),
    );
    final raw = data['templates'];
    if (raw is! List) return const <Map<String, dynamic>>[];
    return raw.whereType<Map>().map(Map<String, dynamic>.from).toList();
  }

  Future<Map<String, dynamic>> setSelectedRecommendationTemplate(
    String templateKey,
  ) {
    final customerId = _store.get('customerId')?.toString();
    return _send(
      'POST',
      Endpoints.uri(Endpoints.recommendationTemplateSelect),
      body: {
        'templateKey': templateKey,
        'source': 'onboarding',
        if (customerId != null && customerId.isNotEmpty)
          'customerId': customerId,
      },
    );
  }

  Future<Map<String, dynamic>> getRecommendationProfile() {
    final customerId = _store.get('customerId')?.toString();
    return _send(
      'GET',
      Endpoints.uri(Endpoints.recommendationProfile, {
        if (customerId != null && customerId.isNotEmpty)
          'customerId': customerId,
      }),
    );
  }

  Future<Map<String, dynamic>> getActivityHistory({int limit = 12}) {
    final customerId = _store.get('customerId')?.toString();
    return _send(
      'GET',
      Endpoints.uri(Endpoints.activityHistory, {
        'limit': limit,
        if (customerId != null && customerId.isNotEmpty)
          'customerId': customerId,
      }),
    );
  }
}
