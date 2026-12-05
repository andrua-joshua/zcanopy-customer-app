import 'package:hive/hive.dart';
import 'package:zcanopy/utils/property_normalizer.dart';

class NotificationInbox {
  static const String boxName = 'notifications';
  static const String itemsKey = 'items';

  static List<Map<String, dynamic>> read() {
    try {
      return normalizeNotifications(Hive.box(boxName).get(itemsKey));
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  static Future<void> append({
    required String title,
    required String message,
    String? id,
    String? type,
    String? time,
    String? propertyId,
    String? imageUrl,
    String? deepLink,
    String? dataJson,
  }) async {
    try {
      final box = Hive.box(boxName);
      final items = List<Map<String, dynamic>>.from(read());
      final entryId = (id ?? '').isNotEmpty
          ? id!
          : DateTime.now().microsecondsSinceEpoch.toString();
      items.removeWhere((item) => item['id']?.toString() == entryId);
      items.insert(
        0,
        normalizeNotification({
          'id': entryId,
          'title': title,
          'message': message,
          'body': message,
          'time': time ?? DateTime.now().toIso8601String(),
          'type': type ?? 'notification',
          'read': false,
          if (propertyId != null && propertyId.isNotEmpty) 'propertyId': propertyId,
          if (imageUrl != null && imageUrl.isNotEmpty) 'imageUrl': imageUrl,
          if (deepLink != null && deepLink.isNotEmpty) 'deepLink': deepLink,
          if (dataJson != null && dataJson.isNotEmpty) 'dataJson': dataJson,
        }),
      );
      await box.put(itemsKey, items.take(100).toList());
    } catch (_) {}
  }

  static Future<void> clear() async {
    try {
      await Hive.box(boxName).delete(itemsKey);
    } catch (_) {}
  }
}
