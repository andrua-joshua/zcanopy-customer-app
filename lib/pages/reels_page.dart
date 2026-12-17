import 'dart:async';

import 'package:flutter/material.dart';
import 'package:zcanopy/pages/filter_wizard.dart';
import 'package:zcanopy/services/gateway_api.dart';
import 'package:zcanopy/services/search_recents.dart';
import 'package:zcanopy/widgets/tiktok_video_reel.dart';

class ReelsPage extends StatefulWidget {
  const ReelsPage({super.key, this.active = true});

  final bool active;

  @override
  State<ReelsPage> createState() => _ReelsPageState();
}

class _ReelsPageState extends State<ReelsPage> {
  final _api = GatewayApi();
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  final ValueNotifier<bool> _playbackEnabled;
  Timer? _debounce;
  List<Map<String, dynamic>> _tours = [];
  List<String> _recents = const <String>[];
  String _query = '';
  String _type = 'All';
  String _listingKind = 'All';
  String _location = 'All';
  String _minPrice = '';
  String _maxPrice = '';
  bool _showRecents = false;
  bool _loading = true;
  bool _searching = false;
  int _loadGeneration = 0;
  String? _error;

  _ReelsPageState() : _playbackEnabled = ValueNotifier<bool>(true);

  @override
  void initState() {
    super.initState();
    _playbackEnabled.value = widget.active;
    _recents = SearchRecents.read(SearchRecents.videoKey);
    _searchFocus.addListener(() {
      if (!mounted) return;
      setState(() => _showRecents = _searchFocus.hasFocus && _query.isEmpty);
    });
    _loadVideoTours();
  }

  @override
  void didUpdateWidget(covariant ReelsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) {
      _playbackEnabled.value = widget.active;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    _playbackEnabled.dispose();
    super.dispose();
  }

  Future<void> _loadVideoTours({bool background = false}) async {
    final generation = ++_loadGeneration;
    if (background) {
      setState(() => _searching = true);
    } else {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final hasFilters = _query.isNotEmpty ||
          _type != 'All' ||
          _listingKind != 'All' ||
          _location != 'All' ||
          _parsePrice(_minPrice) != null ||
          _parsePrice(_maxPrice) != null;
      final response = hasFilters
          ? await _api.searchProperties(
              query: _query.isEmpty ? null : _query,
              propertyType: _type == 'All' ? null : _type,
              listingKind: _listingKind == 'All' ? null : _listingKind,
              hasVideoTour: true,
              location: _location == 'All' ? null : _location,
              subCounty: _location == 'All' ? null : _location,
              minPrice: _parsePrice(_minPrice),
              maxPrice: _parsePrice(_maxPrice),
              page: 1,
              limit: 20,
            )
          : await _api.getVideoTours(page: 1, limit: 20);
      final raw = response['properties'] ?? response['data'];
      final list = (raw is List ? raw : <dynamic>[])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where(_hasVideo)
          .toList();
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _tours = list;
        _loading = false;
        _searching = false;
      });
    } catch (_) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        _searching = false;
        if (!background) _error = 'Could not load video tours.';
      });
    }
  }

  bool _hasVideo(Map<String, dynamic> property) {
    final raw = property['videoUrl'] ?? property['video'] ?? property['videoUrls'];
    if (raw is List) return raw.any((item) => item.toString().trim().isNotEmpty);
    return raw?.toString().trim().isNotEmpty ?? false;
  }

  Future<void> _refreshFeed() async {
    await _loadVideoTours(background: true);
  }

  List<String> _videoUrls(Map<String, dynamic> property) {
    final urls = <String>[];
    final raw = property['videoUrl'] ?? property['video'] ?? property['videoUrls'];
    if (raw is List) {
      for (final item in raw) {
        final value = item.toString().trim();
        if (value.isNotEmpty) urls.add(value);
      }
    } else {
      final value = raw?.toString().trim() ?? '';
      if (value.isNotEmpty) urls.add(value);
    }
    return urls;
  }

  double? _parsePrice(String value) {
    final text = value.trim().replaceAll(',', '');
    if (text.isEmpty) return null;
    return double.tryParse(text);
  }

  void _onSearch(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 320), () {
      if (!mounted) return;
      setState(() {
        _query = value.trim();
        _showRecents = _query.isEmpty && _searchFocus.hasFocus;
      });
      _loadVideoTours(background: true);
    });
  }

  Future<void> _commitSearch(String value) async {
    final term = value.trim();
    _debounce?.cancel();
    _searchCtrl.text = term;
    setState(() {
      _query = term;
      _showRecents = false;
    });
    await SearchRecents.add(SearchRecents.videoKey, term);
    _recents = SearchRecents.read(SearchRecents.videoKey);
    if (!mounted) return;
    setState(() {});
    _loadVideoTours(background: true);
  }

  Future<void> _removeRecent(String term) async {
    await SearchRecents.remove(SearchRecents.videoKey, term);
    _recents = SearchRecents.read(SearchRecents.videoKey);
    if (!mounted) return;
    setState(() {});
  }

  void _clearFilters() {
    _debounce?.cancel();
    _searchCtrl.clear();
    setState(() {
      _query = '';
      _type = 'All';
      _location = 'All';
      _minPrice = '';
      _maxPrice = '';
      _showRecents = _searchFocus.hasFocus;
    });
    _loadVideoTours(background: true);
  }

  bool _matchesLocation(Map<String, dynamic> property) {
    if (_location == 'All') return true;
    final needle = _location.toLowerCase();
    return [
      property['location'],
      property['subCounty'],
      property['district'],
    ].any((value) => value.toString().toLowerCase().contains(needle));
  }

  List<Map<String, dynamic>> get _filteredTours {
    final query = _query.toLowerCase();
    final min = _parsePrice(_minPrice);
    final max = _parsePrice(_maxPrice);
    return _tours.where((p) {
      final type = (p['type'] ?? p['propertyType'] ?? '').toString();
      if (_type != 'All' && type != _type) return false;
      if (!_matchesLocation(p)) return false;
      final price = double.tryParse((p['price'] ?? '').toString().replaceAll(',', ''));
      if (min != null && (price == null || price < min)) return false;
      if (max != null && (price == null || price > max)) return false;
      if (query.isEmpty) return true;
      final haystack = [
        p['name'],
        p['title'],
        p['description'],
        p['type'],
        p['propertyType'],
        p['location'],
        p['subCounty'],
        p['district'],
        p['brokerName'],
      ].join(' ').toLowerCase();
      return haystack.contains(query);
    }).toList();
  }

  List<Map<String, dynamic>> get _videos => _filteredTours.map((p) {
        final urls = _videoUrls(p);
        final images = p['imageUrl'] is List
            ? p['imageUrl']
            : [
                p['image'],
                p['imageUrl'],
              ].where((e) => (e ?? '').toString().isNotEmpty).toList();
        return {
          'id': p['id']?.toString() ?? '',
          'videoUrl': urls.isNotEmpty ? urls.first : '',
          'videoUrls': urls,
          'imageUrl': images,
          'title': (p['name'] ?? p['title'] ?? 'Property tour').toString(),
          'description': p['description']?.toString() ?? '',
          'propertyType': p['type']?.toString() ?? p['propertyType']?.toString() ?? '',
          'location': p['location']?.toString() ?? '',
          'subCounty': p['subCounty']?.toString() ?? '',
          'district': p['district']?.toString() ?? '',
          'brokerCode': p['brokerCode']?.toString() ?? '',
          'brokerName': p['brokerName']?.toString() ?? 'Broker',
          'brokerPhone': p['brokerPhone']?.toString() ?? '',
          'price': p['price'],
          'isAvailable': p['isAvailable'] ?? p['status']?.toString() != 'Booked',
          'property': p,
        };
      }).toList();

  void _openGuidedFilters() {
    _searchFocus.unfocus();
    showDialog(
      context: context,
      builder: (_) => FilterWizard(
        initialFilters: {
          'type': _type,
          'listingKind': _listingKind,
          'hasVideoTour': true,
          'location': _location,
          'minPrice': _minPrice,
          'maxPrice': _maxPrice,
        },
        onComplete: (filters) {
          setState(() {
            _type = (filters['type'] ?? 'All').toString();
            _listingKind = (filters['listingKind'] ?? 'All').toString();
            _location = (filters['location'] ?? 'All').toString();
            _minPrice = (filters['minPrice'] ?? '').toString();
            _maxPrice = (filters['maxPrice'] ?? '').toString();
          });
          _loadVideoTours(background: true);
        },
      ),
    );
  }

  Widget _buildRecents() {
    if (!_showRecents || _query.isNotEmpty || _recents.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.history, color: Colors.white70, size: 14),
              const SizedBox(width: 6),
              const Text('Recent searches', style: TextStyle(color: Colors.white70, fontSize: 11)),
              const SizedBox(width: 8),
              InkWell(
                onTap: () async {
                  for (final term in _recents) {
                    await SearchRecents.remove(SearchRecents.videoKey, term);
                  }
                  _recents = SearchRecents.read(SearchRecents.videoKey);
                  if (!mounted) return;
                  setState(() {});
                },
                child: const Text('Clear', style: TextStyle(color: Colors.white, fontSize: 11, decoration: TextDecoration.underline)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _recents
                .map(
                  (term) => Chip(
                    label: Text(term, style: const TextStyle(color: Colors.white, fontSize: 11)),
                    backgroundColor: const Color(0x9914110E),
                    side: const BorderSide(color: Colors.white24),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onDeleted: () => _removeRecent(term),
                    deleteIcon: const Icon(Icons.close, size: 14, color: Colors.white70),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveFilters() {
    final chips = <Widget>[];
    void addChip(String label, VoidCallback onDeleted) {
      chips.add(
        Chip(
          label: Text(label),
          onDeleted: onDeleted,
          deleteIcon: const Icon(Icons.close, size: 15),
          backgroundColor: const Color(0xD914110E),
          labelStyle: const TextStyle(color: Colors.white, fontSize: 11),
          deleteIconColor: Colors.white70,
          side: const BorderSide(color: Colors.white24),
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      );
    }

    if (_query.isNotEmpty) {
      addChip('“$_query”', () => _commitSearch(''));
    }
    if (_type != 'All') {
      addChip(_type, () {
        setState(() => _type = 'All');
        _loadVideoTours(background: true);
      });
    }
    if (_location != 'All') {
      addChip(_location, () {
        setState(() => _location = 'All');
        _loadVideoTours(background: true);
      });
    }
    if (_minPrice.isNotEmpty) {
      addChip('Min $_minPrice', () {
        setState(() => _minPrice = '');
        _loadVideoTours(background: true);
      });
    }
    if (_maxPrice.isNotEmpty) {
      addChip('Max $_maxPrice', () {
        setState(() => _maxPrice = '');
        _loadVideoTours(background: true);
      });
    }

    if (chips.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          ...chips.map((chip) => Padding(padding: const EdgeInsets.only(right: 6), child: chip)),
          GestureDetector(
            onTap: _clearFilters,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Text('Clear all', style: TextStyle(color: Colors.white, fontSize: 11, decoration: TextDecoration.underline)),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _buildSearchOverlay() {
    const shadow = <Shadow>[Shadow(color: Colors.black87, blurRadius: 5)];
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: const Color(0x9914110E),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.search, color: Colors.white, size: 21, shadows: shadow),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _searchCtrl,
                        focusNode: _searchFocus,
                        onChanged: _onSearch,
                        onSubmitted: _commitSearch,
                        textInputAction: TextInputAction.search,
                        style: const TextStyle(color: Colors.white, fontSize: 15, shadows: shadow),
                        cursorColor: Colors.white,
                        decoration: const InputDecoration(
                          hintText: 'Search video tours',
                          hintStyle: TextStyle(color: Colors.white70, fontSize: 15, shadows: shadow),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                    if (_query.isNotEmpty)
                      IconButton(
                        onPressed: () => _commitSearch(''),
                        icon: const Icon(Icons.close, color: Colors.white, size: 19, shadows: shadow),
                        visualDensity: VisualDensity.compact,
                      ),
                    if (_searching)
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white70,
                        ),
                      ),
                    if (_searching) const SizedBox(width: 6),
                    IconButton(
                      onPressed: _searching ? null : _refreshFeed,
                      tooltip: 'Refresh feed',
                      icon: Icon(
                        Icons.refresh_rounded,
                        color: _searching ? Colors.white38 : Colors.white,
                        size: 21,
                        shadows: shadow,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                    IconButton(
                      onPressed: _openGuidedFilters,
                      tooltip: 'Guided search',
                      icon: const Icon(Icons.auto_awesome_outlined, color: Colors.white, size: 20, shadows: shadow),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),
              _buildRecents(),
              _buildActiveFilters(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyFilters() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.search_off, color: Colors.white54, size: 54),
            const SizedBox(height: 12),
            const Text(
              'No matching video tours',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70, fontSize: 16),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _clearFilters,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFC9A24A),
                foregroundColor: const Color(0xFF1E1B16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
              ),
              child: const Text('Clear filters', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: CircularProgressIndicator(color: Colors.white70)),
      );
    }

    if (_error != null) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off, color: Colors.white54, size: 56),
                const SizedBox(height: 12),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 16),
                ),
                const SizedBox(height: 16),
                TextButton(onPressed: _loadVideoTours, child: const Text('Retry')),
              ],
            ),
          ),
        ),
      );
    }

    final videos = _videos;
    final filterKey = '$_query|$_type|$_location|$_minPrice|$_maxPrice';

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          if (videos.isEmpty)
            _buildEmptyFilters()
          else
            RefreshIndicator(
              onRefresh: _refreshFeed,
              color: const Color(0xFFC9A24A),
              backgroundColor: const Color(0xFF14110E),
              edgeOffset: 60,
              child: TikTokVideoReel(
                key: ValueKey(filterKey),
                videos: videos,
                playbackEnabled: _playbackEnabled,
              ),
            ),
          _buildSearchOverlay(),
        ],
      ),
    );
  }
}
