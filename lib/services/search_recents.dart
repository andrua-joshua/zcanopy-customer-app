import 'package:hive/hive.dart';

class SearchRecents {
  static const videoKey = 'videoSearchRecents';
  static const propertyKey = 'propertySearchRecents';

  static List<String> read(String key) {
    try {
      final stored = Hive.box('myStore').get(key);
      if (stored is! List) return const <String>[];
      return stored
          .map((item) => item.toString().trim())
          .where((item) => item.isNotEmpty)
          .take(8)
          .toList();
    } catch (_) {
      return const <String>[];
    }
  }

  static Future<void> add(String key, String value) async {
    final term = value.trim();
    if (term.isEmpty) return;
    final next = <String>[term];
    for (final item in read(key)) {
      if (item.toLowerCase() != term.toLowerCase()) next.add(item);
    }
    try {
      await Hive.box('myStore').put(key, next.take(8).toList());
    } catch (_) {}
  }

  static Future<void> remove(String key, String value) async {
    final next = read(key)
        .where((item) => item.toLowerCase() != value.trim().toLowerCase())
        .toList();
    try {
      await Hive.box('myStore').put(key, next);
    } catch (_) {}
  }
}
