import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:zcanopy/services/auth_service.dart';
import 'package:zcanopy/services/gateway_api.dart';

class SavedPropertiesController extends ChangeNotifier {
  SavedPropertiesController._() {
    AuthService.instance.addListener(_onAuthChanged);
    refreshCached();
  }

  static final SavedPropertiesController instance =
      SavedPropertiesController._();

  final Set<String> _ids = <String>{};
  final Set<String> _busy = <String>{};

  UnmodifiableSetView<String> get ids => UnmodifiableSetView(_ids);

  bool isSaved(dynamic id) {
    final value = id?.toString().trim() ?? '';
    return value.isNotEmpty && _ids.contains(value);
  }

  bool isBusy(dynamic id) {
    final value = id?.toString().trim() ?? '';
    return value.isNotEmpty && _busy.contains(value);
  }

  void refreshCached() {
    if (!Hive.isBoxOpen('myStore')) return;
    final stored = Hive.box('myStore').get('savedProperties');
    if (stored is! List) return;
    _replaceIds(stored.map((e) => e.toString()));
  }

  void setFromServer(Iterable<dynamic> serverIds) {
    _replaceIds(serverIds.map((e) => e.toString()));
  }

  void mergeFromServer(Iterable<dynamic> serverIds) {
    final next = Set<String>.from(_ids);
    for (final id in serverIds) {
      final value = id?.toString().trim() ?? '';
      if (value.isNotEmpty) next.add(value);
    }
    _replaceIds(next);
  }

  void removeLocal(dynamic id) {
    final value = id?.toString().trim() ?? '';
    if (value.isEmpty || !_ids.remove(value)) return;
    _persist();
    notifyListeners();
  }

  void clearLocal() {
    if (_ids.isEmpty) return;
    _ids.clear();
    _persist();
    notifyListeners();
  }

  Future<void> toggle({
    required String propertyId,
    String? propertyTitle,
    String? propertyLocation,
    String? brokerCode,
    String? imageUrl,
    num? price,
  }) async {
    final id = propertyId.trim();
    if (id.isEmpty || _busy.contains(id)) return;
    _busy.add(id);

    final wasSaved = _ids.contains(id);
    _setOptimistic(id, !wasSaved);

    try {
      await GatewayApi().toggleFavorite(
        propertyId: id,
        propertyTitle: propertyTitle,
        propertyLocation: propertyLocation,
        brokerCode: brokerCode,
        imageUrl: imageUrl,
        price: price,
      );
    } catch (_) {
      _setOptimistic(id, wasSaved);
      rethrow;
    } finally {
      _busy.remove(id);
    }
  }

  void _setOptimistic(String id, bool saved) {
    final next = Set<String>.from(_ids);
    if (saved) {
      next.add(id);
    } else {
      next.remove(id);
    }
    _replaceIds(next);
  }

  bool _replaceIds(Iterable<String> incoming) {
    final next = incoming
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    if (_ids.length == next.length && _ids.containsAll(next)) return false;
    _ids
      ..clear()
      ..addAll(next);
    _persist();
    notifyListeners();
    return true;
  }

  void _persist() {
    if (!Hive.isBoxOpen('myStore')) return;
    Hive.box('myStore').put('savedProperties', _ids.toList());
  }

  void _onAuthChanged() {
    if (!AuthService.instance.isSignedIn) clearLocal();
  }
}
