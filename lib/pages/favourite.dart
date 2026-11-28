import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:zcanopy/pages/itemDetails.dart';
import 'package:zcanopy/services/auth_service.dart';
import 'package:zcanopy/services/gateway_api.dart';
import 'package:zcanopy/services/saved_properties_controller.dart';
import 'package:zcanopy/utils/auth_gate.dart';
import 'package:zcanopy/utils/currency.dart';

class FavouritePage extends StatefulWidget {
  const FavouritePage({super.key});

  @override
  State<FavouritePage> createState() => _FavouritePageState();
}

class _FavouritePageState extends State<FavouritePage> {
  static const _ivoryL = Color(0xFFF7F3EA);
  static const _ivoryD = Color(0xFF14110E);
  static const _paperL = Colors.white;
  static const _paperD = Color(0xFF1E1B16);
  static const _inkL = Color(0xFF14110E);
  static const _inkD = Color(0xFFF7F3EA);
  static const _mutedL = Color(0xFF6E6A61);
  static const _mutedD = Color(0xFFAAA399);
  static const _gold = Color(0xFFC9A24A);
  static const _night = Color(0xFF14110E);

  bool isLoading = true;
  bool isLoadingMore = false;
  final ScrollController _scrollController = ScrollController();
  final int itemsPerPage = 4;
  List<Map<String, dynamic>> displayedFavourites = [];
  final database = Hive.box('myStore');
  final _api = GatewayApi();
  int _page = 1;
  bool _hasMore = true;
  bool _syncingSavedProperties = false;
  var userID;

  List<Map<String, dynamic>> favourites = [];

  String _imageUrlFrom(dynamic value) {
    if (value is String) return value.trim();
    if (value is Map) {
      return (value['url'] ??
              value['imageUrl'] ??
              value['image'] ??
              value['photo'] ??
              '')
          .toString()
          .trim();
    }
    return '';
  }

  String _firstImage(dynamic value) {
    if (value is List) {
      for (final item in value) {
        final url = _imageUrlFrom(item);
        if (url.isNotEmpty) return url;
      }
      return '';
    }
    return _imageUrlFrom(value);
  }

  Map<String, dynamic> _toCard(Map<String, dynamic> favourite) {
    final nested = favourite['property'] is Map
        ? Map<String, dynamic>.from(favourite['property'] as Map)
        : <String, dynamic>{};
    final property = {...favourite, ...nested};
    var image = '';
    for (final candidate in [
      property['images'],
      property['imageUrl'],
      property['image'],
      property['photo'],
      property['houseImg'],
    ]) {
      image = _firstImage(candidate);
      if (image.isNotEmpty) break;
    }
    final propertyId = (property['propertyId'] ??
            favourite['propertyId'] ??
            property['id'] ??
            favourite['id'] ??
            '')
        .toString();
    return {
      ...property,
      'id': propertyId,
      'propertyId': propertyId,
      'houseName': (property['name'] ??
              property['title'] ??
              property['houseName'] ??
              'Property')
          .toString(),
      'location': (property['location'] ?? property['subCounty'] ?? '').toString(),
      'price': property['price'] ?? property['amount'] ?? 0,
      'houseImg': image,
      'rating': property['rating'] ?? 0,
      'type': (property['type'] ?? property['propertyType'] ?? '').toString(),
    };
  }

  @override
  void initState() {
    super.initState();
    AuthService.instance.addListener(_onAuthChanged);
    SavedPropertiesController.instance.addListener(_onSavedPropertiesChanged);
    if (AuthService.instance.isSignedIn) {
      loadInitialData();
    } else {
      isLoading = false;
    }
    userID = database.get('userID');

    _scrollController.addListener(() {
      if (_scrollController.position.pixels >=
              _scrollController.position.maxScrollExtent - 200 &&
          !isLoadingMore &&
          _hasMore) {
        loadMoreData();
      }
    });
  }

  @override
  void dispose() {
    AuthService.instance.removeListener(_onAuthChanged);
    SavedPropertiesController.instance.removeListener(_onSavedPropertiesChanged);
    _scrollController.dispose();
    super.dispose();
  }

  void _onAuthChanged() {
    if (!mounted) return;
    if (!AuthService.instance.isSignedIn) {
      setState(() {
        favourites = const [];
        displayedFavourites = const [];
        isLoading = false;
        isLoadingMore = false;
        _page = 1;
        _hasMore = true;
      });
      return;
    }
    loadInitialData(silent: true);
  }

  void _onSavedPropertiesChanged() {
    if (!mounted || _syncingSavedProperties) return;
    loadInitialData(silent: true);
  }

  void _applyServerSavedProperties(List<Map<String, dynamic>> list) {
    _syncingSavedProperties = true;
    SavedPropertiesController.instance
        .mergeFromServer(list.map((item) => item['id']?.toString() ?? ''));
    _syncingSavedProperties = false;
  }

  Future<void> _signIn() async {
    if (!await ensureSignedIn(context)) return;
    if (!mounted) return;
    setState(() => isLoading = true);
    await loadInitialData();
  }

  Future<void> loadInitialData({bool silent = false}) async {
    if (!AuthService.instance.isSignedIn) {
      if (mounted && !silent) setState(() => isLoading = false);
      return;
    }

    if (!silent) setState(() => isLoading = true);
    try {
      final data = await _api.getFavorites(page: 1, limit: itemsPerPage);
      final list = _extract(data);
      _applyServerSavedProperties(list);
      if (mounted) {
        setState(() {
          favourites = list;
          displayedFavourites = list.take(itemsPerPage).toList();
          _page = 1;
          _hasMore = list.length >= itemsPerPage;
          if (!silent) isLoading = false;
        });
      }
    } on ApiException {
      if (mounted && !silent) {
        setState(() {
          favourites = [];
          displayedFavourites = [];
          isLoading = false;
          isLoadingMore = false;
        });
      }
    } catch (_) {
      if (mounted && !silent) {
        setState(() {
          displayedFavourites = favourites.take(itemsPerPage).toList();
          isLoading = false;
          isLoadingMore = false;
        });
      }
    }
  }

  List<Map<String, dynamic>> _extract(Map<String, dynamic> data) {
    final raw = data['favourites'] ?? data['favorites'] ?? data['properties'];
    if (raw is! List) return [];
    return raw
        .whereType<Map>()
        .map((e) => _toCard(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> loadMoreData() async {
    if (!_hasMore || isLoadingMore) return;
    setState(() => isLoadingMore = true);
    try {
      final data =
          await _api.getFavorites(page: _page + 1, limit: itemsPerPage);
        final list = _extract(data);
        _syncingSavedProperties = true;
        SavedPropertiesController.instance
            .mergeFromServer(list.map((item) => item['id']?.toString() ?? ''));
        _syncingSavedProperties = false;
        if (mounted) {

        setState(() {
          _page++;
          favourites.addAll(list);
          displayedFavourites.addAll(list);
          _hasMore = list.length >= itemsPerPage;
          isLoadingMore = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => isLoadingMore = false);
    }
  }

  Future<void> _removeFavorite(String propertyId, int index) async {
    final removed = displayedFavourites[index];
    setState(() {
      if (index < displayedFavourites.length) {
        displayedFavourites.removeAt(index);
      }
      favourites.removeWhere((f) => f['id'] == propertyId);
    });
    try {
      await _api.toggleFavorite(propertyId: propertyId);
    } on ApiException {
      if (!mounted) return;
      setState(() {
        displayedFavourites.insert(index, removed);
        favourites.insert(index, removed);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not remove saved home'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }
    SavedPropertiesController.instance.removeLocal(propertyId);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Removed from saved homes'),
        backgroundColor: Color(0xFF2E7D32),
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

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: Text(
          'Saved homes',
          style: TextStyle(
            color: ink,
            fontSize: 24,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: !AuthService.instance.isSignedIn
          ? _buildSignInState(ink: ink, muted: muted)
          : isLoading
              ? Center(
                  child: CircularProgressIndicator(color: _gold),
                )
              : displayedFavourites.isEmpty
                  ? _buildEmptyState(ink: ink, muted: muted)
                  : RefreshIndicator(
                      color: _gold,
                      onRefresh: () => loadInitialData(silent: true),
                      child: CustomScrollView(
                        controller: _scrollController,
                        physics: const AlwaysScrollableScrollPhysics(),
                        slivers: [
                          SliverToBoxAdapter(
                            child: Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(20, 12, 20, 4),
                              child: Text(
                                '${displayedFavourites.length} saved ${displayedFavourites.length == 1 ? 'home' : 'homes'}',
                                style: TextStyle(color: muted, fontSize: 13),
                              ),
                            ),
                          ),
                          SliverPadding(
                            padding:
                                const EdgeInsets.fromLTRB(20, 12, 20, 100),
                            sliver: SliverGrid(
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                childAspectRatio: 0.72,
                                crossAxisSpacing: 14,
                                mainAxisSpacing: 20,
                              ),
                              delegate:
                                  SliverChildBuilderDelegate((context, index) {
                                if (index >= displayedFavourites.length) {
                                  return null;
                                }
                                return _buildFavouriteCard(
                                  displayedFavourites[index],
                                  index,
                                  paper: paper,
                                  ink: ink,
                                  muted: muted,
                                );
                              }, childCount: displayedFavourites.length),
                            ),
                          ),
                          if (isLoadingMore)
                            const SliverToBoxAdapter(
                              child: Padding(
                                padding: EdgeInsets.all(20),
                                child: Center(
                                  child: CircularProgressIndicator(
                                      color: _gold),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
    );
  }

  Widget _buildFavouriteCard(
    Map<String, dynamic> favourite,
    int index, {
    required Color paper,
    required Color ink,
    required Color muted,
  }) {
    final img = favourite['houseImg']?.toString() ?? '';
    final title = favourite['houseName']?.toString() ?? 'Property';
    final location = favourite['location']?.toString() ?? '';
    final type = favourite['type']?.toString() ?? '';
    final booked = favourite['status']?.toString().toLowerCase() == 'booked' ||
        favourite['isAvailable'] == false;

    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PropertyDetailsPage(
              itemID: (favourite['propertyId'] ?? favourite['id'] ?? '').toString(),
              brokerCode: favourite['brokerCode']?.toString(),
            ),
          ),
        );
      },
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
                      child: Icon(Icons.home_outlined, color: muted),
                    ),
                  ),
                ),
                Positioned(
                  top: 10,
                  right: 10,
                  child: GestureDetector(
                    onTap: () => _removeFavorite(
                      favourite['id']?.toString() ?? '',
                      index,
                    ),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.bookmark,
                        color: _night,
                        size: 18,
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
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Text(
                        'Booked',
                        style: TextStyle(color: Colors.white, fontSize: 11),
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
                formatUgx(favourite['price']),
                style: TextStyle(
                  color: ink,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            location,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: muted, fontSize: 12),
          ),
          if (type.isNotEmpty)
            Text(
              type,
              style: TextStyle(color: muted, fontSize: 11),
            ),
        ],
      ),
    );
  }

  Widget _buildSignInState({
    required Color ink,
    required Color muted,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.bookmark_border, size: 72, color: muted),
            const SizedBox(height: 20),
            Text(
              'Sign in to see saved homes',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: ink,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Keep the homes you love in one clean place.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: muted),
            ),
            const SizedBox(height: 22),
            FilledButton(
              onPressed: _signIn,
              style: FilledButton.styleFrom(
                backgroundColor: _gold,
                foregroundColor: _night,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
                padding:
                    const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
              ),
              child: const Text('Sign in', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState({
    required Color ink,
    required Color muted,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.bookmark_border, size: 80, color: muted),
            const SizedBox(height: 20),
            Text(
              'No saved homes yet',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: ink,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Tap the bookmark on any home to keep it here.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: muted),
            ),
          ],
        ),
      ),
    );
  }
}
