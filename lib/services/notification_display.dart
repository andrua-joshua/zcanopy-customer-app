import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

/// Renders an FCM payload as a local notification so the tray can show the
/// property photo. Android has no way to load a remote image into a heads-up
/// notification without a service extension, so the bytes are fetched here and
/// handed to `flutter_local_notifications`; if the fetch fails the alert still
/// shows as a plain notification.
class NotificationDisplay {
  NotificationDisplay._();

  static const String channelId = 'zcanopy_channel';
  static const String channelName = 'ZCanopy Alerts';

  static Future<void> show(
    FlutterLocalNotificationsPlugin plugin,
    RemoteMessage message, {
    int? id,
  }) async {
    final data = message.data;
    final title = message.notification?.title ?? 'ZCanopy Update';
    final body = message.notification?.body ?? 'You have a new update!';
    final imageUrl =
        data['imageUrl']?.toString() ??
        message.notification?.android?.imageUrl?.toString() ??
        '';

    final bitmap = imageUrl.isEmpty ? null : await _fetchBitmap(imageUrl);

    await plugin.show(
      id ?? DateTime.now().millisecondsSinceEpoch.remainder(100000),
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          channelName,
          importance: Importance.max,
          priority: Priority.high,
          icon: 'ic_notification',
          styleInformation: bitmap == null
              ? null
              : BigPictureStyleInformation(
                  bitmap,
                  contentTitle: title,
                  summaryText: 'ZCanopy',
                ),
        ),
        iOS: const DarwinNotificationDetails(),
      ),
      // Tapping opens that listing; empty payload falls back to the inbox.
      payload: data['propertyId']?.toString(),
    );
  }

  static Future<AndroidBitmap<Object>?> _fetchBitmap(String url) async {
    try {
      final uri = Uri.tryParse(url);
      if (uri == null || !uri.hasScheme) return null;
      final response = await http.get(uri).timeout(const Duration(seconds: 8));
      if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
        return ByteArrayAndroidBitmap(response.bodyBytes);
      }
    } catch (_) {
      /* plain notification instead */
    }
    return null;
  }
}
