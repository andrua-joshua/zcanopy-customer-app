import 'dart:math';

import 'package:hive/hive.dart';

class DeviceIdentity {
  DeviceIdentity._();

  static const String _boxName = 'myStore';
  static const String _key = 'deviceId';

  static String? _cached;

  static String? peek() {
    if (_cached != null && _cached!.isNotEmpty) return _cached;
    try {
      final stored = Hive.box(_boxName).get(_key)?.toString();
      if (stored != null && stored.isNotEmpty) {
        _cached = stored;
        return stored;
      }
    } catch (_) {}
    return null;
  }

  static Future<String> value() async {
    final existing = peek();
    if (existing != null) return existing;

    final generated = _generate();
    _cached = generated;
    try {
      await Hive.box(_boxName).put(_key, generated);
    } catch (_) {}
    return generated;
  }

  static Future<void> initialize() async {
    await value();
  }

  static String _generate() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20, 32)}';
  }
}
