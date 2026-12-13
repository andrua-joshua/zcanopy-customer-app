import 'dart:async';

import 'package:flutter/widgets.dart';

/// Stages the server cannot observe on its own. `search` and `details_view` are
/// already recorded server side by the search and property-detail endpoints, so
/// they are deliberately not sent from here — that would double count them.
class FunnelStage {
  static const resultClick = 'result_click';
  static const favorite = 'favorite';
  static const contact = 'contact';
  static const bookingStarted = 'booking_started';
  static const bookingCompleted = 'booking_completed';
}

/// Buffers funnel events and posts them in one batch.
///
/// A session is a handful of taps, not a handful of requests: the buffer flushes
/// on a timer, when it fills, or when the app is backgrounded. Sends are
/// fire-and-forget — tracking never surfaces an error to the user and never adds
/// latency to a tap.
class FunnelTracker {
  FunnelTracker._();

  static final FunnelTracker instance = FunnelTracker._();

  static const int _batchLimit = 12;
  static const int _bufferCap = 60;
  static const Duration _flushInterval = Duration(seconds: 20);

  final List<Map<String, dynamic>> _buffer = <Map<String, dynamic>>[];
  Timer? _timer;
  AppLifecycleListener? _lifecycle;
  bool _flushing = false;
  Map<String, dynamic>? _intent;

  /// Flushes whatever is buffered when the app is backgrounded, so a session
  /// that ends in the app switcher still records where the user stopped.
  void attach() {
    _lifecycle ??= AppLifecycleListener(
      onPause: () => flush(),
      onDetach: () => flush(),
    );
  }

  void track(
    String stage, {
    String? propertyId,
    num? score,
    int? rank,
    Map<String, dynamic>? metadata,
  }) {
    _buffer.add(<String, dynamic>{
      'stage': stage,
      if (propertyId != null && propertyId.isNotEmpty) 'propertyId': propertyId,
      if (score != null) 'score': score,
      if (rank != null) 'rank': rank,
      if (metadata != null && metadata.isNotEmpty) 'metadata': metadata,
    });

    if (_buffer.length >= _batchLimit) {
      flush();
      return;
    }
    _timer ??= Timer(_flushInterval, () => flush());
  }

  /// The filter set a search ran with, sent with the next batch so the session
  /// carries the demand intent the match alerts are built from.
  void setIntent(Map<String, dynamic>? intent) {
    if (intent == null || intent.isEmpty) return;
    _intent = <String, dynamic>{
      for (final entry in intent.entries)
        if (entry.value != null && entry.value.toString().isNotEmpty) entry.key: entry.value,
    };
  }

  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    if (_flushing || _buffer.isEmpty) return;

    final batch = _buffer.take(_batchLimit).toList(growable: false);
    final intent = _intent;
    _flushing = true;

    try {
      final recorded = await FunnelTransport.instance.record(batch, intent: intent);
      if (recorded) {
        if (_buffer.length >= batch.length) _buffer.removeRange(0, batch.length);
        _intent = null;
      }
    } catch (e) {
      debugPrint('FunnelTracker flush failed: $e');
    } finally {
      _flushing = false;
      if (_buffer.length > _bufferCap) {
        _buffer.removeRange(0, _buffer.length - _bufferCap);
      }
      if (_buffer.isNotEmpty) _timer ??= Timer(_flushInterval, () => flush());
    }
  }
}

/// Indirection so `gateway_api.dart` can stay the only place that knows the
/// transport, without this service importing back into it (circular import).
class FunnelTransport {
  FunnelTransport._();

  static final FunnelTransport instance = FunnelTransport._();

  Future<bool> Function(
    List<Map<String, dynamic>> events, {
    Map<String, dynamic>? intent,
  })? handler;

  Future<bool> record(List<Map<String, dynamic>> events, {Map<String, dynamic>? intent}) async {
    final handler = this.handler;
    if (handler == null) return false;
    return handler(events, intent: intent);
  }
}
