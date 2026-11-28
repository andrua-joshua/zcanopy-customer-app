import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import 'package:zcanopy/pages/itemDetails.dart';
import 'package:zcanopy/services/gateway_api.dart';
import 'package:zcanopy/utils/auth_gate.dart';
import 'package:zcanopy/utils/currency.dart';

/// Full-screen vertical property reels, styled after zcanopy.com/reels.
class TikTokVideoReel extends StatefulWidget {
  final List<Map<String, dynamic>> videos;
  final int initialIndex;
  final ValueListenable<bool>? playbackEnabled;

  const TikTokVideoReel({
    super.key,
    required this.videos,
    this.initialIndex = 0,
    this.playbackEnabled,
  });

  @override
  State<TikTokVideoReel> createState() => _TikTokVideoReelState();
}

class _TikTokVideoReelState extends State<TikTokVideoReel> {
  late final PageController _pageController;
  final Map<String, VideoPlayerController> _controllers = {};
  final Set<String> _saved = {};
  final Set<String> _busySave = {};
  final Map<String, int> _clipIndex = {};
  final Map<String, ({Duration pos, Duration dur})> _progress = {};
  Timer? _progressTimer;
  int _currentIndex = 0;
  bool _muted = true;
  String? _shareFeedbackId;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex.clamp(0, widget.videos.isEmpty ? 0 : widget.videos.length - 1);
    _pageController = PageController(initialPage: _currentIndex);
    _loadSaved();
    _initForIndex(_currentIndex);
    _progressTimer = Timer.periodic(const Duration(milliseconds: 200), (_) => _tickProgress());
    widget.playbackEnabled?.addListener(_onPlaybackChanged);
  }

  void _onPlaybackChanged() {
    final enabled = widget.playbackEnabled?.value ?? true;
    if (!enabled) {
      for (final controller in _controllers.values) {
        if (controller.value.isInitialized && controller.value.isPlaying) {
          controller.pause();
        }
      }
      return;
    }
    final id = _idAt(_currentIndex);
    if (id == null) return;
    final controller = _controllers[_controllerKey(id, _clipIndex[id] ?? 0)];
    if (controller != null && controller.value.isInitialized && !controller.value.isPlaying) {
      controller.play();
    }
  }

  void _loadSaved() {
    try {
      if (!Hive.isBoxOpen('myStore')) return;
      final stored = Hive.box('myStore').get('savedProperties');
      if (stored is List) _saved.addAll(stored.map((e) => e.toString()));
    } catch (_) {}
  }

  String _id(Map<String, dynamic> v) => (v['id'] ?? v['videoUrl'] ?? '').toString();

  List<String> _clips(Map<String, dynamic> v) {
    final urls = v['videoUrls'];
    final list = <String>[];
    if (urls is List) {
      for (final u in urls) {
        final s = u?.toString() ?? '';
        if (s.isNotEmpty) list.add(s);
      }
    }
    final single = v['videoUrl']?.toString() ?? '';
    if (list.isEmpty && single.isNotEmpty) list.add(single);
    return list;
  }

  String _controllerKey(String id, int clip) => '$id::$clip';

  void _initForIndex(int index) {
    if (index < 0 || index >= widget.videos.length) return;
    final v = widget.videos[index];
    final id = _id(v);
    final clips = _clips(v);
    if (clips.isEmpty) return;
    final clip = (_clipIndex[id] ?? 0).clamp(0, clips.length - 1);
    _clipIndex[id] = clip;
    _ensureController(id, clip, clips[clip], autoplay: index == _currentIndex);
    // preload next clip in same reel
    if (clip + 1 < clips.length) {
      _ensureController(id, clip + 1, clips[clip + 1], autoplay: false);
    }
    // preload adjacent reels
    for (final adj in [index - 1, index + 1]) {
      if (adj < 0 || adj >= widget.videos.length) continue;
      final av = widget.videos[adj];
      final aid = _id(av);
      final aclips = _clips(av);
      if (aclips.isEmpty) continue;
      final ac = (_clipIndex[aid] ?? 0).clamp(0, aclips.length - 1);
      _ensureController(aid, ac, aclips[ac], autoplay: false);
    }
  }

  void _ensureController(String id, int clip, String url, {required bool autoplay}) {
    final key = _controllerKey(id, clip);
    if (_controllers.containsKey(key)) {
      final c = _controllers[key]!;
      c.setVolume(_muted ? 0 : 1);
      if (autoplay && _playbackAllowed && c.value.isInitialized && !c.value.isPlaying) c.play();
      return;
    }
    final c = VideoPlayerController.networkUrl(Uri.parse(url));
    c.setLooping(_clipsForId(id).length <= 1);
    c.setVolume(_muted ? 0 : 1);
    _controllers[key] = c;
    c.initialize().then((_) {
      if (!mounted) return;
      c.addListener(() {
        if (!mounted) return;
        if (c.value.isInitialized &&
            c.value.position >= c.value.duration &&
            c.value.duration > Duration.zero &&
            !_isLoopingSingle(id)) {
          _advanceClip(id);
        }
      });
      if (autoplay && _playbackAllowed && _idAt(_currentIndex) == id && (_clipIndex[id] ?? 0) == clip) {
        c.play();
      }
      setState(() {});
    }).catchError((_) {});
  }

  List<String> _clipsForId(String id) {
    for (final v in widget.videos) {
      if (_id(v) == id) return _clips(v);
    }
    return const [];
  }

  bool get _playbackAllowed => widget.playbackEnabled?.value ?? true;

  String? _idAt(int index) => (index >= 0 && index < widget.videos.length) ? _id(widget.videos[index]) : null;
  bool _isLoopingSingle(String id) => _clipsForId(id).length <= 1;

  void _advanceClip(String id) {
    final clips = _clipsForId(id);
    if (clips.length <= 1) return;
    final cur = _clipIndex[id] ?? 0;
    final next = (cur + 1) % clips.length;
    final curC = _controllers[_controllerKey(id, cur)];
    curC?.pause();
    curC?.seekTo(Duration.zero);
    _clipIndex[id] = next;
    _ensureController(id, next, clips[next], autoplay: _idAt(_currentIndex) == id);
    final nextC = _controllers[_controllerKey(id, next)];
    nextC?.setVolume(_muted ? 0 : 1);
    nextC?.seekTo(Duration.zero);
    if (_playbackAllowed) nextC?.play();
    if (mounted) setState(() {});
  }

  void _tickProgress() {
    if (!mounted) return;
    final id = _idAt(_currentIndex);
    if (id == null) return;
    final clip = _clipIndex[id] ?? 0;
    final c = _controllers[_controllerKey(id, clip)];
    if (c == null || !c.value.isInitialized) return;
    final pos = c.value.position;
    final dur = c.value.duration;
    final prev = _progress[id];
    if (prev != null && prev.pos == pos && prev.dur == dur) return;
    setState(() => _progress[id] = (pos: pos, dur: dur));
  }

  void _onPageChanged(int index) {
    final prevId = _idAt(_currentIndex);
    _currentIndex = index;
    if (prevId != null) {
      final pc = _controllers[_controllerKey(prevId, _clipIndex[prevId] ?? 0)];
      pc?.pause();
    }
    _initForIndex(index);
    final id = _idAt(index);
    if (id != null) {
      final c = _controllers[_controllerKey(id, _clipIndex[id] ?? 0)];
      c?.setVolume(_muted ? 0 : 1);
      if (_playbackAllowed) c?.play();
    }
    setState(() {});
  }

  void _togglePlay(Map<String, dynamic> v) {
    if (!_playbackAllowed) return;
    final id = _id(v);
    final c = _controllers[_controllerKey(id, _clipIndex[id] ?? 0)];
    if (c == null || !c.value.isInitialized) return;
    setState(() {
      c.value.isPlaying ? c.pause() : c.play();
    });
  }

  void _toggleMute() {
    _muted = !_muted;
    for (final c in _controllers.values) {
      c.setVolume(_muted ? 0 : 1);
    }
    setState(() {});
  }

  Future<void> _toggleSave(Map<String, dynamic> v) async {
    if (!await ensureSignedIn(context)) return;
    if (!mounted) return;
    final id = _id(v);
    if (id.isEmpty || _busySave.contains(id)) return;
    final wasSaved = _saved.contains(id);
    setState(() {
      wasSaved ? _saved.remove(id) : _saved.add(id);
      _busySave.add(id);
    });
    try {
      if (Hive.isBoxOpen('myStore')) {
        Hive.box('myStore').put('savedProperties', _saved.toList());
      }
    } catch (_) {}
    try {
      await GatewayApi().toggleFavorite(
        propertyId: id,
        propertyTitle: v['title']?.toString(),
        propertyLocation: v['location']?.toString(),
        brokerCode: v['brokerCode']?.toString(),
        imageUrl: (v['imageUrl'] is List && (v['imageUrl'] as List).isNotEmpty) ? (v['imageUrl'] as List).first.toString() : null,
        price: v['price'] is num ? v['price'] as num : num.tryParse('${v['price']}'),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        wasSaved ? _saved.add(id) : _saved.remove(id);
      });
    } finally {
      if (mounted) setState(() => _busySave.remove(id));
    }
  }

  Future<void> _share(Map<String, dynamic> v) async {
    final id = _id(v);
    final url = 'https://zcanopy.com/properties/$id';
    final title = v['title']?.toString() ?? 'Property';
    try {
      await SharePlus.instance.share(ShareParams(text: '$title\n$url', subject: title));
    } catch (_) {
      setState(() => _shareFeedbackId = id);
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted && _shareFeedbackId == id) setState(() => _shareFeedbackId = null);
      });
    }
  }

  void _openDetails(Map<String, dynamic> v) {
    final prop = v['property'];
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PropertyDetailsPage(
          property: prop is Map<String, dynamic> ? prop : (prop is Map ? Map<String, dynamic>.from(prop) : null),
          itemID: _id(v),
        ),
      ),
    );
  }

  @override
  void dispose() {
    widget.playbackEnabled?.removeListener(_onPlaybackChanged);
    _progressTimer?.cancel();
    for (final c in _controllers.values) {
      c.dispose();
    }
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.videos.isEmpty) {
      return const ColoredBox(
        color: Color(0xFF14110E),
        child: Center(child: Text('No video tours yet', style: TextStyle(color: Colors.white70))),
      );
    }
    return Scaffold(
      backgroundColor: const Color(0xFF14110E),
      body: Stack(
        children: [
          PageView.builder(
            controller: _pageController,
            scrollDirection: Axis.vertical,
            onPageChanged: _onPageChanged,
            itemCount: widget.videos.length,
            itemBuilder: (context, index) {
              final v = widget.videos[index];
              final id = _id(v);
              final clips = _clips(v);
              final clip = (_clipIndex[id] ?? 0).clamp(0, clips.isEmpty ? 0 : clips.length - 1);
              final c = clips.isEmpty ? null : _controllers[_controllerKey(id, clip)];
              return _ReelTile(
                video: v,
                controller: c,
                isActive: index == _currentIndex,
                muted: _muted,
                saved: _saved.contains(id),
                shareFeedback: _shareFeedbackId == id,
                clipIndex: clip,
                clipCount: clips.length,
                progress: _progress[id],
                onToggleMute: _toggleMute,
                onTogglePlay: () => _togglePlay(v),
                onToggleSave: () => _toggleSave(v),
                onShare: () => _share(v),
                onView: () => _openDetails(v),
              );
            },
          ),

        ],
      ),
    );
  }
}

class _ReelTile extends StatelessWidget {
  static const _gold = Color(0xFFA9710E);
  static const _goldInk = Color(0xFF3A2300);
  static const _savedGold = Color(0xFFD4AF37);

  final Map<String, dynamic> video;
  final VideoPlayerController? controller;
  final bool isActive;
  final bool muted;
  final bool saved;
  final bool shareFeedback;
  final int clipIndex;
  final int clipCount;
  final ({Duration pos, Duration dur})? progress;
  final VoidCallback onToggleMute;
  final VoidCallback onTogglePlay;
  final VoidCallback onToggleSave;
  final VoidCallback onShare;
  final VoidCallback onView;

  const _ReelTile({
    required this.video,
    required this.controller,
    required this.isActive,
    required this.muted,
    required this.saved,
    required this.shareFeedback,
    required this.clipIndex,
    required this.clipCount,
    required this.progress,
    required this.onToggleMute,
    required this.onTogglePlay,
    required this.onToggleSave,
    required this.onShare,
    required this.onView,
  });

  @override
  Widget build(BuildContext context) {
    final title = video['title']?.toString() ?? 'Property tour';
    final location = [video['propertyType'], video['location'] ?? video['subCounty']]
        .where((e) => (e ?? '').toString().trim().isNotEmpty)
        .map((e) => e.toString())
        .join(' · ');
    final desc = video['description']?.toString().trim() ?? '';
    final price = video['price'];
    final priceText = price == null ? null : formatUgx(price);
    final poster = (video['imageUrl'] is List && (video['imageUrl'] as List).isNotEmpty)
        ? (video['imageUrl'] as List).first.toString()
        : null;
    final initialized = controller?.value.isInitialized ?? false;
    final playing = controller?.value.isPlaying ?? false;
    final dur = progress?.dur ?? Duration.zero;
    final pos = progress?.pos ?? Duration.zero;
    final prog = dur.inMilliseconds > 0 ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0) : 0.0;

    return GestureDetector(
      onTap: onTogglePlay,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Colors.black),
          if (poster != null && !initialized)
            Positioned.fill(child: Image.network(poster, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox())),
          if (initialized)
            Center(
              child: AspectRatio(
                aspectRatio: controller!.value.aspectRatio == 0 ? 9 / 16 : controller!.value.aspectRatio,
                child: VideoPlayer(controller!),
              ),
            )
          else
            const Center(child: CircularProgressIndicator(color: Colors.white54)),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter, end: Alignment.bottomCenter,
                colors: [Color(0xAA14110E), Colors.transparent, Colors.transparent, Color(0xCC14110E)],
                stops: [0.0, 0.25, 0.55, 1.0],
              ),
            ),
          ),
          if (clipCount > 1)
            Positioned(
              top: 76, left: 12, right: 80,
              child: Row(
                children: List.generate(clipCount, (i) {
                  final done = i < clipIndex;
                  final active = i == clipIndex;
                  return Expanded(
                    child: Container(
                      margin: EdgeInsets.only(right: i == clipCount - 1 ? 0 : 4),
                      height: 3,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: done ? 1 : (active ? prog : 0),
                        child: Container(color: Colors.white.withValues(alpha: 0.85)),
                      ),
                    ),
                  );
                }),
              ),
            ),
          if (!playing && initialized)
            Center(
              child: Container(
                width: 64, height: 64,
                decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(32)),
                child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 40),
              ),
            ),
          Positioned(
            right: 12, bottom: 120,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ActionBtn(
                  icon: saved ? Icons.favorite : Icons.favorite_border,
                  label: saved ? 'Saved' : 'Save',
                  iconColor: saved ? _savedGold : Colors.white,
                  onTap: onToggleSave,
                ),
                const SizedBox(height: 16),
                _ActionBtn(icon: Icons.share_outlined, label: shareFeedback ? 'Copied' : 'Share', onTap: onShare),
                const SizedBox(height: 16),
                _ActionBtn(icon: muted ? Icons.volume_off : Icons.volume_up, label: muted ? 'Sound' : 'Muted', onTap: onToggleMute),
                const SizedBox(height: 16),
                _ActionBtn(icon: Icons.info_outline, label: 'Details', onTap: onView),
              ],
            ),
          ),
          Positioned(
            left: 12, right: 72, bottom: 24,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (priceText != null)
                  Text(priceText, style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w700, height: 1.1)),
                const SizedBox(height: 4),
                Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600, height: 1.2)),
                if (location.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(location, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                  ),
                if (desc.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(desc, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.35)),
                  ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: onView,
                    style: FilledButton.styleFrom(
                      backgroundColor: _gold, foregroundColor: _goldInk,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                    ),
                    child: const Text('View property', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color iconColor;
  final VoidCallback onTap;
  const _ActionBtn({required this.icon, required this.label, required this.onTap, this.iconColor = Colors.white});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44, height: 44,
            decoration: BoxDecoration(color: const Color(0x9914110E), borderRadius: BorderRadius.circular(22)),
            child: Icon(icon, color: iconColor, size: 22),
          ),
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

