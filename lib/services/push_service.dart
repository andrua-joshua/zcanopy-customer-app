import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_app_badger/flutter_app_badger.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:zcanopy/services/notification_display.dart';
import 'package:hive/hive.dart';
import 'package:zcanopy/pages/bookings.dart';
import 'package:zcanopy/pages/itemDetails.dart';
import 'package:zcanopy/pages/notifications.dart';
import 'package:zcanopy/pages/payments.dart';
import 'package:zcanopy/services/gateway_api.dart';
import 'package:zcanopy/services/notification_inbox.dart';

/// Push + in-app notification plumbing for the customer app.
///
/// Before this, the FCM token was fetched and only printed, and every tap landed
/// on the notification list: no customer push was ever delivered (the backend
/// emitted onto a channel nothing subscribed to) and no alert could open the
/// property it was about. This owns token registration, foreground display with
/// the property thumbnail, and tap routing to the property details page.
class PushService {
  PushService._();

  static final PushService instance = PushService._();

  static String get channelId => NotificationDisplay.channelId;
  static String get channelName => NotificationDisplay.channelName;

  FlutterLocalNotificationsPlugin? _local;
  GlobalKey<NavigatorState>? _navigatorKey;
  final GatewayApi _api = GatewayApi();

  /// Set by the app so a forced-logout push can clear the session and route.
  Future<void> Function()? onForcedLogout;
  StreamSubscription<RemoteMessage>? _onMessage;
  StreamSubscription<RemoteMessage>? _onOpened;
  StreamSubscription<String>? _onTokenRefresh;
  Timer? _badgeTimer;

  Box get _store => Hive.box('myStore');

  /// Called by main.dart after Firebase and Hive are up.
  Future<void> init(FlutterLocalNotificationsPlugin plugin, GlobalKey<NavigatorState> navigatorKey) async {
    _local = plugin;
    _navigatorKey = navigatorKey;

    await _registerToken();
    FirebaseMessaging.instance.onTokenRefresh.listen((token) => _registerToken(force: true));

    _onMessage = FirebaseMessaging.onMessage.listen(_handleForegroundMessage);
    _onOpened = FirebaseMessaging.onMessageOpenedApp.listen((message) => _route(message.data, navigatorKey));

    // Cold start: the app was launched from a terminated state by a notification
    // tap. Without this the alert is opened and then dropped.
    final initial = await FirebaseMessaging.instance.getInitialMessage();
    if (initial != null) {
      _route(initial.data, navigatorKey);
    }

    _startBadgePolling(navigatorKey);
  }

  Future<void> _registerToken({bool force = false}) async {
    try {
      final settings = await FirebaseMessaging.instance.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;

      final token = await FirebaseMessaging.instance.getToken();
      if (token == null || token.isEmpty) return;

      final stored = _store.get('fcmToken')?.toString();
      if (!force && stored == token && _store.get('fcmTokenUploaded') == true) return;

      final platform = defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
      await _api.uploadPushToken(token: token, platform: platform);
      await _store.put('fcmToken', token);
      await _store.put('fcmTokenUploaded', true);
    } catch (e) {
      debugPrint('Push token registration failed: $e');
    }
  }

  /// Re-run after sign-in so the token moves from device scope to the account.
  Future<void> syncAfterLogin() => _registerToken(force: true);

  Future<void> unregister() async {
    final token = _store.get('fcmToken')?.toString() ?? '';
    if (token.isEmpty) return;
    try {
      await _api.releasePushToken(token);
    } catch (e) {
      debugPrint('Push token release failed: $e');
    }
    await _store.delete('fcmTokenUploaded');
  }

  /// Cache, heads-up display and badge are independent: an unreadable payload or
  /// a failed image fetch must not stop the alert being listed in the inbox.
  Future<void> _handleForegroundMessage(RemoteMessage message) async {
    final data = message.data;
    if (data['action']?.toString() == 'LOGOUT') {
      final handler = onForcedLogout;
      if (handler != null) {
        await _guard('forced logout', () => handler());
        return;
      }
    }

    await _guard('inbox cache', () => NotificationInbox.append(
      id: message.messageId,
      title: message.notification?.title ?? 'ZCanopy Update',
      message: message.notification?.body ?? '',
      type: data['type']?.toString(),
      propertyId: data['propertyId']?.toString(),
      imageUrl: data['imageUrl']?.toString(),
      deepLink: data['deepLink']?.toString(),
    ));

    await _showLocal(message);
    refreshBadge();
  }

  Future<void> _guard(String label, Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      debugPrint('Push $label step failed: $e');
    }
  }

  Future<void> _showLocal(RemoteMessage message) async {
    final plugin = _local;
    if (plugin == null) return;
    // Displaying is optional polish — the inbox row already exists, so a display
    // failure (offline image, OEM channel restrictions) is logged and dropped.
    await _guard('display', () => NotificationDisplay.show(plugin, message));
  }

  /// Called from the local-notification tap callback (Android heads-up taps
  /// handled by flutter_local_notifications rather than FCM's own).
  void handleLocalTap(String? payload) {
    final nav = _navigatorKey?.currentState;
    if (nav == null) return;
    final propertyId = (payload ?? '').trim();
    if (propertyId.isNotEmpty) {
      nav.push(
        MaterialPageRoute(
          builder: (_) => PropertyDetailsPage(itemID: propertyId, revealContact: false),
        ),
      );
      return;
    }
    nav.push(MaterialPageRoute(builder: (_) => const NotificationsPage()));
  }

  /// Tap routing: a property alert opens the listing, everything else opens the
  /// matching section of the app.
  void _route(Map<String, dynamic> data, GlobalKey<NavigatorState> navigatorKey) {
    final nav = navigatorKey.currentState;
    if (nav == null) return;

    final propertyId = data['propertyId']?.toString() ?? '';
    if (propertyId.isNotEmpty) {
      nav.push(
        MaterialPageRoute(
          builder: (_) => PropertyDetailsPage(itemID: propertyId, revealContact: false),
        ),
      );
      return;
    }

    switch (data['type']?.toString()) {
      case 'booking':
        nav.push(MaterialPageRoute(builder: (_) => BookingsPage()));
        break;
      case 'payment':
      case 'transaction':
        nav.push(MaterialPageRoute(builder: (_) => PaymentsPage()));
        break;
      default:
        nav.push(MaterialPageRoute(builder: (_) => const NotificationsPage()));
    }
  }

  void refreshBadge() {
    try {
      final items = NotificationInbox.read();
      FlutterAppBadger.updateBadgeCount(NotificationsPage.countUnreadNotifications(items));
    } catch (_) {}
  }

  /// FCM is the realtime channel; this light poll only keeps the bell badge
  /// honest while the app is open, and the endpoint is cached server side.
  void _startBadgePolling(GlobalKey<NavigatorState> navigatorKey) {
    _badgeTimer?.cancel();
    _badgeTimer = Timer.periodic(const Duration(seconds: 45), (_) async {
      try {
        final data = await _api.getUnreadNotificationCount();
        final count = (data['unreadCount'] is num) ? (data['unreadCount'] as num).toInt() : 0;
        UnreadBadge.instance.setValue(count);
        try {
          FlutterAppBadger.updateBadgeCount(count);
        } catch (_) {}
      } catch (_) {}
    });
  }

  void dispose() {
    _onMessage?.cancel();
    _onOpened?.cancel();
    _onTokenRefresh?.cancel();
    _badgeTimer?.cancel();
  }
}

/// Small listenable so the bell icon can show the server unread count without
/// the whole home screen rebuilding.
class UnreadBadge extends ChangeNotifier {
  UnreadBadge._();

  static final UnreadBadge instance = UnreadBadge._();

  int _count = 0;
  int get count => _count;

  void setValue(int next) {
    if (next == _count) return;
    _count = next;
    notifyListeners();
  }
}
