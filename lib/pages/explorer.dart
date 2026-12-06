import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:zcanopy/pages/filter_wizard.dart';
import 'package:zcanopy/pages/itemDetails.dart';
import 'package:zcanopy/services/funnel_tracker.dart';
import 'package:zcanopy/services/gateway_api.dart';
import 'package:zcanopy/services/saved_properties_controller.dart';
import 'package:zcanopy/services/search_recents.dart';
import 'package:zcanopy/utils/auth_gate.dart';
import 'package:zcanopy/utils/currency.dart';
import 'package:zcanopy/utils/property_constants.dart';
import 'package:zcanopy/widgets/tiktok_video_reel.dart';

class ExplorePage extends StatefulWidget {
  const ExplorePage({super.key});
  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage> {
  final _api = GatewayApi();
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  final _scrollCtrl = ScrollController();
  List<String> _recents = const <String>[];
  bool _showSearchRecents = false;
  String _category = 'All';
  String _listingKind = 'All';
  bool _hasVideoTour = false;
  String _query = '';
  String _location = 'All';
  String _minPrice = '';
  String _maxPrice = '';
  bool _loading = true;
  /// True while the feed is the personalised recommendation stream rather than a
  /// filtered search. Flipped per fetch so the header can say what you are
  /// looking at.
  bool _showingRecommendations = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  int _page = 1;
  final List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _tours = [];
  Timer? _debounce;

  static final _cats = ['All', ...zcanopyPropertyTypes];
  static const int _pageSize = 12;
  static const _ivoryL = Color(0xFFF7F2E9);
  static const _ivoryD = Color(0xFF12100D);
  static const _paperL = Color(0xFFFFFDF8);
  static const _paperD = Color(0xFF1C1915);
  static const _inkL = Color(0xFF1E1B16);
  static const _inkD = Color(0xFFF3ECE0);
  static const _mutedL = Color(0xFF6B6457);
  static const _mutedD = Color(0xFFA59C8C);
  static const _lineL = Color(0xFFE5DCCB);
  static const _lineD = Color(0xFF2E2922);
  static const _gold = Color(0xFFC9A24A);
  static const _night = Color(0xFF1E1B16);
  static const _snow = Color(0xFFFFFDF8);

  @override
  void initState() {
    super.initState();
    SavedPropertiesController.instance.addListener(_onSavedPropertiesChanged);
    _recents = SearchRecents.read(SearchRecents.propertyKey);
    _searchFocus.addListener(() {
      if (!mounted) return;
      setState(
        () => _showSearchRecents = _searchFocus.hasFocus && _query.isEmpty,
      );
    });
    _fetch(refresh: true);
    _loadTours();
    _scrollCtrl.addListener(() {
      if (_scrollCtrl.position.pixels >=
              _scrollCtrl.position.maxScrollExtent - 300 &&
          !_loadingMore &&
          _hasMore)
        _fetch();
    });
  }

  @override
  void dispose() {
    SavedPropertiesController.instance.removeListener(
      _onSavedPropertiesChanged,
    );
    _debounce?.cancel();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onSavedPropertiesChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _toggleSaveProperty(Map<String, dynamic> property) async {
    if (!await ensureSignedIn(context)) return;
    final id = property['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final rawImage = property['imageUrl'] ?? property['image'];
    final imageUrl = rawImage is List && rawImage.isNotEmpty
        ? rawImage.first.toString()
        : rawImage?.toString();
    try {
      await SavedPropertiesController.instance.toggle(
        propertyId: id,
        propertyTitle: (property['name'] ?? property['title'])?.toString(),
        propertyLocation: (property['location'] ?? property['subCounty'])
            ?.toString(),
        brokerCode: property['brokerCode']?.toString(),
        imageUrl: imageUrl,
        price: property['price'] is num
            ? property['price'] as num
            : num.tryParse('${property['price']}'),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not update favourites. Try again.'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _loadTours() async {
    try {
      final res = await _api.getVideoTours(page: 1, limit: 12);
      final tours = (res['properties'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where((p) {
            final raw = p['videoUrl'] ?? p['video'] ?? p['videoUrls'];
            if (raw is List)
              return raw.any((item) => item.toString().trim().isNotEmpty);
            return raw?.toString().trim().isNotEmpty ?? false;
          })
          .toList();
      if (mounted) setState(() => _tours = tours);
    } catch (_) {}
  }

  double? _parsePrice(String v) {
    final t = v.trim().replaceAll(',', '');
    if (t.isEmpty) return null;
    return double.tryParse(t);
  }

  /// Any narrowing at all — typed query, category chip, rent/buy, area, video
  /// toggle or a price band — makes the request a search rather than a feed.
  bool get _hasActiveFilters {
    return _query.trim().isNotEmpty ||
        _category != 'All' ||
        _listingKind != 'All' ||
        _location != 'All' ||
        _hasVideoTour ||
        _minPrice.trim().isNotEmpty ||
        _maxPrice.trim().isNotEmpty;
  }

  /// Same onboarding-derived location the home feed uses, so both surfaces rank
  /// against the areas the user actually chose.
  Map<String, dynamic>? _recommendationLocation() {
    final areas = Hive.box('myStore').get('onboardingAreas');
    final clean = areas is List
        ? areas.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList()
        : const <String>[];
    if (clean.isEmpty) return null;
    final city = Hive.box('myStore').get('currentLocationLabel')?.toString() ?? '';
    return {'areas': clean, if (city.isNotEmpty) 'city': city};
  }

  Future<void> _fetch({bool refresh = false}) async {
    if (_loadingMore) return;
    if (refresh) {
      _page = 1;
      _hasMore = true;
      _items.clear();
      setState(() => _loading = true);
    }
    if (!_hasMore) return;
    setState(() => _loadingMore = true);

    // Unfiltered browsing goes through the same recommendation engine as the
    // home feed; the moment a filter or search is active we switch to
    // /listings/search so results stay strictly what was asked for.
    final filtered = _hasActiveFilters;
    final minP = _parsePrice(_minPrice);
    final maxP = _parsePrice(_maxPrice);

    Future<List<Map<String, dynamic>>> viaSearch() async {
      final res = await _api.searchProperties(
        query: _query.isEmpty ? null : _query,
        propertyType: _category == 'All' ? null : _category,
        listingKind: _listingKind == 'All' ? null : _listingKind,
        hasVideoTour: _hasVideoTour,
        location: _location == 'All' ? null : _location,
        subCounty: _location == 'All' ? null : _location,
        minPrice: minP,
        maxPrice: maxP,
        page: _page,
        limit: _pageSize,
      );
      return (res['properties'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }

    Future<List<Map<String, dynamic>>> viaRecommendations() async {
      final items = await _api.getRecommendationProperties(
        templateKey: Hive.box('myStore').get('recommendationTemplateKey')?.toString(),
        location: _recommendationLocation(),
        listingType: _listingKind == 'All' ? null : _listingKind,
        limit: _pageSize,
        offset: (_page - 1) * _pageSize,
      );
      // The engine has nothing for this device yet (new install, no history, or
      // every candidate below the score floor). A normal listing feed is far
      // better than an empty screen.
      if (items.isEmpty) return viaSearch();
      return items;
    }

    try {
      final next = filtered ? await viaSearch() : await viaRecommendations();
      if (!mounted) return;
      setState(() {
        _items.addAll(next);
        _showingRecommendations = !filtered && next.isNotEmpty;
        _hasMore = next.length >= _pageSize;
        _page++;
        _loading = false;
        _loadingMore = false;
      });
    } catch (_) {
      // A failing recommendation call must not leave the screen empty when the
      // plain listing query still works.
      if (filtered) {
        if (mounted) {
          setState(() {
            _loading = false;
            _loadingMore = false;
            _hasMore = false;
          });
        }
        return;
      }
      try {
        final fallback = await viaSearch();
        if (!mounted) return;
        setState(() {
          _items.addAll(fallback);
          _showingRecommendations = false;
          _hasMore = fallback.length >= _pageSize;
          _page++;
          _loading = false;
          _loadingMore = false;
        });
      } catch (_) {
        if (mounted) {
          setState(() {
            _loading = false;
            _loadingMore = false;
            _hasMore = false;
          });
        }
      }
    }
  }

  void _onSearch(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      setState(() {
        _query = v.trim();
        _showSearchRecents = _query.isEmpty && _searchFocus.hasFocus;
      });
      _fetch(refresh: true);
    });
  }

  Future<void> _commitSearch(String value) async {
    final term = value.trim();
    _debounce?.cancel();
    _searchCtrl.text = term;
    setState(() {
      _query = term;
      _showSearchRecents = false;
    });
    await SearchRecents.add(SearchRecents.propertyKey, term);
    _recents = SearchRecents.read(SearchRecents.propertyKey);
    if (!mounted) return;
    setState(() {});
    _fetch(refresh: true);
  }

  Future<void> _removeRecent(String term) async {
    await SearchRecents.remove(SearchRecents.propertyKey, term);
    _recents = SearchRecents.read(SearchRecents.propertyKey);
    if (!mounted) return;
    setState(() {});
  }

  Widget _buildSearchRecents({
    required Color paper,
    required Color ink,
    required Color muted,
    required Color line,
  }) {
    if (!_showSearchRecents || _query.isNotEmpty || _recents.isEmpty) {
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
              Icon(Icons.history, size: 14, color: muted),
              const SizedBox(width: 6),
              Text(
                'Recent searches',
                style: TextStyle(color: muted, fontSize: 11),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: () async {
                  for (final term in _recents) {
                    await SearchRecents.remove(SearchRecents.propertyKey, term);
                  }
                  _recents = SearchRecents.read(SearchRecents.propertyKey);
                  if (!mounted) return;
                  setState(() {});
                },
                child: Text(
                  'Clear',
                  style: TextStyle(
                    color: ink,
                    fontSize: 11,
                    decoration: TextDecoration.underline,
                  ),
                ),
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
                    label: Text(
                      term,
                      style: TextStyle(fontSize: 11, color: ink),
                    ),
                    backgroundColor: paper,
                    side: BorderSide(color: line),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onDeleted: () => _removeRecent(term),
                    deleteIcon: Icon(Icons.close, size: 14, color: muted),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  void _openFilterWizard() {
    showDialog(
      context: context,
      builder: (_) => FilterWizard(
        initialFilters: {
          'type': _category,
          'listingKind': _listingKind,
          'hasVideoTour': _hasVideoTour,
          'location': _location,
          'minPrice': _minPrice,
          'maxPrice': _maxPrice,
        },
        onComplete: (filters) {
          setState(() {
            _category = (filters['type'] ?? 'All').toString();
            _listingKind = (filters['listingKind'] ?? 'All').toString();
            _hasVideoTour = filters['hasVideoTour'] == true;
            _location = (filters['location'] ?? 'All').toString();
            _minPrice = (filters['minPrice'] ?? '').toString();
            _maxPrice = (filters['maxPrice'] ?? '').toString();
          });
          _fetch(refresh: true);
        },
      ),
    );
  }

  void _open(Map<String, dynamic> p) {
    FunnelTracker.instance.track(
      FunnelStage.resultClick,
      propertyId: p['id']?.toString(),
      metadata: const {'from': 'explorer'},
    );
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PropertyDetailsPage(property: p)),
    );
  }

  List<Map<String, dynamic>> get _videoTours => _tours
      .map(
        (p) => {
          'id': p['id']?.toString() ?? '',
          'videoUrl': p['video'],
          'videoUrls': p['videoUrl'] is List ? p['videoUrl'] : [p['video']],
          'imageUrl': p['imageUrl'] is List
              ? p['imageUrl']
              : [
                  p['image'],
                ].where((e) => (e ?? '').toString().isNotEmpty).toList(),
          'title': p['name']?.toString() ?? 'Property tour',
          'description': p['description']?.toString() ?? '',
          'propertyType':
              p['type']?.toString() ?? p['propertyType']?.toString() ?? '',
          'location': p['location']?.toString() ?? '',
          'subCounty': p['subCounty']?.toString() ?? '',
          'district': p['district']?.toString() ?? '',
          'brokerCode': p['brokerCode']?.toString() ?? '',
          'brokerName': p['brokerName']?.toString() ?? 'Broker',
          'brokerPhone': p['brokerPhone']?.toString() ?? '',
          'price': p['price'],
          'isAvailable':
              p['isAvailable'] ?? p['status']?.toString() != 'Booked',
          'property': p,
        },
      )
      .toList();

  void _openTours() {
    final v = _videoTours;
    if (v.isEmpty) return;
    showDialog(
      context: context,
      barrierColor: Colors.black,
      builder: (_) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: EdgeInsets.zero,
        child: Stack(
          children: [
            SizedBox(
              height: MediaQuery.of(context).size.height,
              width: MediaQuery.of(context).size.width,
              child: TikTokVideoReel(videos: v),
            ),
            Positioned(
              top: 40,
              left: 16,
              child: IconButton(
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                onPressed: () => Navigator.pop(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = dark ? _ivoryD : _ivoryL;
    final paper = dark ? _paperD : _paperL;
    final ink = dark ? _inkD : _inkL;
    final muted = dark ? _mutedD : _mutedL;
    final line = dark ? _lineD : _lineL;

    return Scaffold(
      backgroundColor: bg,
      floatingActionButton: _videoTours.isNotEmpty
          ? GestureDetector(
              onTap: _openTours,
              child: Container(
                height: 48,
                padding: const EdgeInsets.only(left: 8, right: 20),
                decoration: BoxDecoration(
                  color: _night,
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: [
                    BoxShadow(
                      color: _night.withValues(alpha: 0.35),
                      blurRadius: 28,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: const BoxDecoration(
                        color: _gold,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        color: _night,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      'Video tours',
                      style: TextStyle(
                        color: _snow,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      body: RefreshIndicator(
        onRefresh: () => _fetch(refresh: true),
        color: _gold,
        child: CustomScrollView(
          controller: _scrollCtrl,
          slivers: [
            SliverAppBar(
              pinned: true,
              automaticallyImplyLeading: false,
              backgroundColor: bg,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              toolbarHeight: 60,
              titleSpacing: 0,
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(1),
                child: Container(height: 1, color: line),
              ),
              title: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(Icons.arrow_back, color: ink),
                    ),
                    Text(
                      'Explore',
                      style: GoogleFonts.playfairDisplay(
                        fontSize: 28,
                        fontWeight: FontWeight.w600,
                        color: ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            height: 46,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            decoration: BoxDecoration(
                              color: paper,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.search, color: muted, size: 20),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextField(
                                    controller: _searchCtrl,
                                    focusNode: _searchFocus,
                                    onChanged: _onSearch,
                                    onSubmitted: _commitSearch,
                                    textInputAction: TextInputAction.search,
                                    decoration: InputDecoration(
                                      hintText:
                                          'Search areas or property names',
                                      hintStyle: TextStyle(
                                        color: muted,
                                        fontSize: 15,
                                      ),
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      filled: false,
                                      isDense: true,
                                      contentPadding: EdgeInsets.zero,
                                    ),
                                    style: TextStyle(color: ink, fontSize: 15),
                                  ),
                                ),
                                if (_query.isNotEmpty)
                                  IconButton(
                                    onPressed: () => _commitSearch(''),
                                    icon: Icon(
                                      Icons.close,
                                      color: muted,
                                      size: 18,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: _openFilterWizard,
                          child: Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color: paper,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: line),
                            ),
                            child: Icon(Icons.tune, color: ink, size: 20),
                          ),
                        ),
                      ],
                    ),
                    _buildSearchRecents(
                      paper: paper,
                      ink: ink,
                      muted: muted,
                      line: line,
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 36,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: _cats.map((c) {
                          final sel = c == _category;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: GestureDetector(
                              onTap: () {
                                setState(() => _category = c);
                                _fetch(refresh: true);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                                decoration: BoxDecoration(
                                  color: sel ? ink : paper,
                                  borderRadius: BorderRadius.circular(999),
                                  border: sel ? null : Border.all(color: line),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  c,
                                  style: TextStyle(
                                    color: sel
                                        ? (dark ? _ivoryD : _ivoryL)
                                        : muted,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    RichText(
                      text: TextSpan(
                        style: TextStyle(
                          color: muted,
                          fontSize: 13,
                          fontFamily: GoogleFonts.manrope().fontFamily,
                        ),
                        children: [
                          TextSpan(
                            text: '${_items.length}',
                            style: TextStyle(
                              color: ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          TextSpan(
                            text: _showingRecommendations
                                ? ' picked for you'
                                : ' homes nearby',
                          ),
                        ],
                      ),
                    ),
                    Row(
                      children: [
                        Text(
                          'Newest',
                          style: TextStyle(
                            color: ink,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        Icon(Icons.keyboard_arrow_down, size: 16, color: ink),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (_loading)
              SliverPadding(
                padding: const EdgeInsets.all(20),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    childAspectRatio: 0.72,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 16,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (_, __) => Container(
                      decoration: BoxDecoration(
                        color: paper,
                        borderRadius: BorderRadius.circular(24),
                      ),
                    ),
                    childCount: 4,
                  ),
                ),
              )
            else if (_items.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Nothing here yet',
                          style: GoogleFonts.playfairDisplay(
                            fontSize: 22,
                            fontWeight: FontWeight.w500,
                            color: ink,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'No listings match. Try another type or widen your search.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: muted, fontSize: 14),
                        ),
                        const SizedBox(height: 16),
                        OutlinedButton(
                          onPressed: () {
                            setState(() => _category = 'All');
                            _fetch(refresh: true);
                          },
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: line),
                            foregroundColor: ink,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text('Show all types'),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    childAspectRatio: 0.72,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 20,
                  ),
                  delegate: SliverChildBuilderDelegate((context, i) {
                    if (i >= _items.length) return null;
                    final p = _items[i];
                    final id = p['id']?.toString() ?? '';
                    final saved = SavedPropertiesController.instance.isSaved(
                      id,
                    );
                    final img =
                        (p['imageUrl'] is List &&
                            (p['imageUrl'] as List).isNotEmpty)
                        ? (p['imageUrl'] as List).first.toString()
                        : (p['image'] ?? '').toString();
                    final title = (p['name'] ?? p['title'] ?? 'Property')
                        .toString();
                    final area = (p['location'] ?? p['subCounty'] ?? '')
                        .toString();
                    final beds = (p['beds'] ?? p['bedrooms'] ?? '2').toString();
                    final baths = (p['baths'] ?? p['bathrooms'] ?? '2')
                        .toString();
                    final agent = (p['brokerName'] ?? 'Broker').toString();
                    final booked =
                        (p['status']?.toString().toLowerCase() == 'booked') ||
                        p['isAvailable'] == false;
                    final hasVideo = (p['video'] ?? '').toString().isNotEmpty;
                    return GestureDetector(
                      onTap: () => _open(p),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Stack(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(24),
                                  child: Image.network(
                                    img,
                                    width: double.infinity,
                                    height: double.infinity,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => Container(
                                      color: const Color(0xFFEFE4CC),
                                      child: Icon(
                                        Icons.home_outlined,
                                        color: muted,
                                      ),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  top: 10,
                                  right: 10,
                                  child: GestureDetector(
                                    onTap: () => _toggleSaveProperty(p),
                                    child: Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: _snow.withValues(alpha: 0.9),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        saved
                                            ? Icons.bookmark
                                            : Icons.bookmark_border,
                                        size: 18,
                                        color: _night,
                                      ),
                                    ),
                                  ),
                                ),
                                if (booked)
                                  Positioned(
                                    top: 10,
                                    left: 10,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _night.withValues(alpha: 0.75),
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                      child: const Text(
                                        'Booked',
                                        style: TextStyle(
                                          color: _snow,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ),
                                if (hasVideo)
                                  Positioned(
                                    bottom: 10,
                                    left: 10,
                                    child: Container(
                                      width: 28,
                                      height: 28,
                                      decoration: BoxDecoration(
                                        color: _night.withValues(alpha: 0.7),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.play_arrow_rounded,
                                        color: _snow,
                                        size: 16,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                formatUgx(p['price']),
                                style: TextStyle(
                                  color: ink,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Wrap(
                            spacing: 8,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _meta(Icons.location_on_outlined, area, muted),
                              _meta(Icons.bed_outlined, '$beds bd', muted),
                              _meta(Icons.bathtub_outlined, '$baths ba', muted),
                            ],
                          ),
                          Text(
                            agent,
                            style: TextStyle(color: muted, fontSize: 12),
                          ),
                        ],
                      ),
                    );
                  }, childCount: _items.length),
                ),
              ),
            if (_loadingMore)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator(color: _gold)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _meta(IconData i, String t, Color c) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(i, size: 13, color: c),
      const SizedBox(width: 2),
      Text(t, style: TextStyle(color: c, fontSize: 12)),
    ],
  );
}
