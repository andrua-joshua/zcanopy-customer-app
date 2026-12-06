import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:location/location.dart' as device_location;
import 'package:video_player/video_player.dart';
import 'package:shimmer/shimmer.dart';
import 'package:zcanopy/pages/userProfile.dart';
import 'package:zcanopy/pages/explorer.dart';
import 'package:zcanopy/pages/favourite.dart';
import 'package:zcanopy/pages/itemDetails.dart';
import 'package:zcanopy/pages/loadIndicator.dart';
import 'package:zcanopy/pages/reels_page.dart';
import 'package:zcanopy/services/auth_service.dart';
import 'package:zcanopy/services/gateway_api.dart';
import 'package:zcanopy/services/funnel_tracker.dart';
import 'package:zcanopy/services/push_service.dart';
import 'package:zcanopy/services/saved_properties_controller.dart';
import 'package:zcanopy/pages/notifications.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:zcanopy/pages/sell.dart';
import 'package:zcanopy/pages/session.dart';
import 'package:zcanopy/utils/property_constants.dart';
import 'package:zcanopy/utils/auth_gate.dart';
import 'package:zcanopy/widgets/property_listing_card.dart';
import 'package:zcanopy/widgets/tiktok_video_reel.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomePageState();
}

class _HomePageState extends State<HomeScreen> {
  final ScrollController _scrollController = ScrollController();
  final _apiService = GatewayApi();
  final database = Hive.box("myStore");

  static final List<String> _propertyCategories = [
    'All',
    ...zcanopyPropertyTypes,
  ];

  static const Map<String, IconData> _categoryIcons = {
    'All': Icons.grid_view,
    'Bungalow': Icons.home,
    'Townhouse': Icons.holiday_village,
    'Condominium': Icons.apartment,
    'Studio': Icons.meeting_room,
    'Single Room': Icons.bed,
    'Double Room': Icons.king_bed,
    'Self-contained': Icons.home_work,
    'Shop Unit': Icons.storefront,
    'Stall': Icons.store,
    'Mall': Icons.local_mall,
    'Plaza': Icons.business,
    'Corporate Tower': Icons.location_city,
    'Storage': Icons.inventory_2,
    'Depot': Icons.warehouse,
    'Plot of Land': Icons.terrain,
    'Farmland': Icons.agriculture,
    'Acreage': Icons.landscape,
    'Mailo Land': Icons.map,
    'Hotel': Icons.hotel,
    'Guest House': Icons.house,
    'Safari Lodge': Icons.cabin,
    'Lodge': Icons.cottage,
    'Shops Below, Flats Above': Icons.store_mall_directory,
  };

  List<Map<String, dynamic>> allProperties = [];
  int _page = 1;
  bool _hasMore = true;
  bool _loadFailed = false;

  List<Map<String, dynamic>> displayedProperties = [];
  List<Map<String, dynamic>> _videoTours = [];
  List<Map<String, dynamic>> reels = [];
  final Set<String> _savedProperties = {};

  Future<void> _toggleSaveProperty(Map<String, dynamic> property) async {
    if (!await ensureSignedIn(context)) return;
    if (!mounted) return;
    final id = property['id']?.toString() ?? '';
    if (id.isEmpty) return;
    try {
      await SavedPropertiesController.instance.toggle(
        propertyId: id,
        propertyTitle: (property['name'] ?? property['title'])?.toString(),
        propertyLocation: (property['location'] ?? property['subCounty'])
            ?.toString(),
        brokerCode: property['brokerCode']?.toString(),
        imageUrl: (property['image'] ?? property['imageUrl'])?.toString(),
        price: property['price'] is num ? property['price'] as num : null,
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

  bool _isSaved(String id) => SavedPropertiesController.instance.isSaved(id);

  void _onSavedPropertiesChanged() {
    if (!mounted) return;
    _savedProperties
      ..clear()
      ..addAll(SavedPropertiesController.instance.ids);
    setState(() {});
  }

  final ScrollController _reelScrollController = ScrollController();
  final Map<int, VideoPlayerController> _reelControllers = {};
  int _activeReelIndex = -1;
  final Set<int> _initializedReels = {};

  String selectedType = 'All';
  double maxPrice = 200000;
  String selectedLocation = 'All';
  String selectedSubCounty = 'All';
  String selectedDistrict = 'All';
  String _locationLabel = 'Kampala';

  bool isLoading = true;
  bool _initialLoading = false;
  bool isLoadingMore = false;
  //bool isGridView = false;
  bool showReels = false;

  final int itemsPerPage = 2;

  @override
  void initState() {
    super.initState();
    AuthService.instance.addListener(_onAuthChanged);
    SavedPropertiesController.instance.addListener(_onSavedPropertiesChanged);
    _savedProperties.addAll(SavedPropertiesController.instance.ids);
    loadInitialData();
    _loadVideoTours();
    _loadCurrentLocation();
    _scrollController.addListener(() {
      if (_scrollController.position.pixels >=
              _scrollController.position.maxScrollExtent - 200 &&
          !isLoadingMore &&
          _hasMore) {
        loadMoreData();
      }
    });
  }

  Future<void> _loadCurrentLocation() async {
    final cached = database.get('currentLocationLabel')?.toString();
    final areas = database.get('onboardingAreas');
    if (cached != null && cached.isNotEmpty) {
      _locationLabel = cached;
    } else if (areas is List && areas.isNotEmpty) {
      _locationLabel = areas.first.toString();
    }

    try {
      final service = device_location.Location();
      var permission = await service.hasPermission();
      if (permission == device_location.PermissionStatus.denied) {
        permission = await service.requestPermission();
      }
      if (permission != device_location.PermissionStatus.granted) {
        return;
      }

      final position = await service.getLocation();
      final lat = position.latitude;
      final long = position.longitude;
      if (lat == null || long == null) return;

      final response = await _apiService.getCurrentLocation(
        lat: lat,
        long: long,
      );
      final resolved =
          response['locationName'] ??
          response['subCounty'] ??
          response['district'] ??
          response['formattedAddress'];
      final label = resolved?.toString().trim() ?? '';
      if (label.isEmpty) return;

      await database.put('currentLocationLabel', label);
      if (mounted) setState(() => _locationLabel = label);
    } catch (_) {}
  }

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  String get _homeName {
    if (!AuthService.instance.isSignedIn) return 'there';
    final first = AuthService.instance.firstName?.trim() ?? '';
    if (first.isNotEmpty) return first;
    final emailName = AuthService.instance.email?.split('@').first.trim() ?? '';
    return emailName.isNotEmpty ? emailName : 'there';
  }

  void _initReelControllers() {
    for (int i = 0; i < reels.length; i++) {
      if (!_initializedReels.contains(i)) {
        final url = reels[i]['videoUrl'] ?? '';
        if (url.isEmpty) continue;
        final controller = VideoPlayerController.networkUrl(Uri.parse(url));
        controller.setLooping(true);
        controller.setVolume(0);
        controller
            .initialize()
            .then((_) {
              if (mounted) {
                _initializedReels.add(i);
                setState(() {});
              }
            })
            .catchError((e) {
              debugPrint('Reel $i init error: $e');
            });
        _reelControllers[i] = controller;
      }
    }
  }

  void _onReelScroll() {
    if (!mounted || reels.isEmpty) return;
    final controller = _reelScrollController;
    final maxScroll = controller.position.maxScrollExtent;
    if (maxScroll <= 0) return;
    final offset = controller.offset;
    final cardWidth = 150.0 + 12.0;
    final index = ((offset / cardWidth) + 0.5).floor().clamp(
      0,
      reels.length - 1,
    );
    if (index != _activeReelIndex) {
      _pauseAllReels();
      final c = _reelControllers[index];
      if (c != null && c.value.isInitialized) {
        c.seekTo(const Duration(seconds: 0));
        c.play();
      }
      setState(() => _activeReelIndex = index);
    }
  }

  void _pauseAllReels() {
    for (final c in _reelControllers.values) {
      if (c.value.isInitialized) c.pause();
    }
  }

  void _disposeReelControllers() {
    for (final c in _reelControllers.values) {
      c.dispose();
    }
    _reelControllers.clear();
    _initializedReels.clear();
  }

  void _rebuildReels() {
    _disposeReelControllers();
    _activeReelIndex = -1;
    final list = <Map<String, dynamic>>[];
    final source = _videoTours.isNotEmpty ? _videoTours : displayedProperties;
    for (final p in source) {
      final video = p['video'];
      if (video != null && video.toString().isNotEmpty) {
        list.add({
          'id': p['id']?.toString() ?? '',
          'videoUrl': video,
          'videoUrls': p['videoUrl'] is List ? p['videoUrl'] : [video],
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
        });
      }
    }
    reels = list;
    _initReelControllers();
  }

  Future<void> _loadVideoTours() async {
    List<Map<String, dynamic>> tours = const [];

    try {
      final response = await _apiService.getVideoTours(page: 1, limit: 12);
      tours = (response['properties'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where((p) => (p['video'] ?? '').toString().isNotEmpty)
          .toList();
    } catch (e) {
      debugPrint('Home video tours error: $e');
    }

    if (tours.isEmpty) {
      try {
        final response = await _apiService.searchProperties(
          limit: 12,
          hasVideoTour: true,
        );
        tours = (response['properties'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .where((p) => (p['video'] ?? '').toString().isNotEmpty)
            .toList();
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _videoTours = tours;
      _rebuildReels();
    });
  }

  Future<List<Map<String, dynamic>>> _fallbackProperties({
    required int page,
    required int limit,
  }) async {
    try {
      final response = await _apiService.getCustomerAllProperties(
        page: page,
        limit: limit,
      );
      final result = (response['properties'] as List? ?? [])
          .whereType<Map<String, dynamic>>()
          .toList();
      if (result.isNotEmpty) return result;
    } catch (_) {}
    try {
      final response = await _apiService.getFeaturedProperties(limit: limit);
      return (response['properties'] as List? ?? [])
          .whereType<Map<String, dynamic>>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Map<String, dynamic>? _onboardingRecommendationLocation() {
    final areas = database.get('onboardingAreas');
    final cleanAreas = areas is List
        ? areas
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList()
        : const <String>[];
    if (cleanAreas.isEmpty) return null;
    return {'areas': cleanAreas, 'city': _locationLabel};
  }

  Future<void> loadInitialData() async {
    if (_initialLoading) return;
    _initialLoading = true;
    final isSessionValid = await SessionService.validateSession();
    if (!isSessionValid) {
      debugPrint('Home session is not valid; trying anonymous/public fallback');
    }

    try {
      List<Map<String, dynamic>> fetched = [];
      try {
        fetched = await _apiService.getRecommendationProperties(
          templateKey: database.get('recommendationTemplateKey')?.toString(),
          location: _onboardingRecommendationLocation(),
          limit: 12,
          offset: 0,
        );
      } catch (_) {
        fetched = [];
      }
      if (fetched.isEmpty) {
        fetched = await _fallbackProperties(page: 1, limit: 12);
      }
      if (mounted) {
        setState(() {
          allProperties = fetched;
          displayedProperties = List.from(fetched);
          _page = 1;
          _hasMore = fetched.length >= 12;
          _loadFailed = fetched.isEmpty;
          isLoading = false;
          _rebuildReels();
        });
      }
    } catch (e) {
      debugPrint('Load properties error: $e');
      if (mounted) {
        setState(() {
          allProperties = [];
          displayedProperties = [];
          _hasMore = false;
          _loadFailed = true;
          isLoading = false;
          _rebuildReels();
        });
      }
    } finally {
      _initialLoading = false;
    }
  }

  Future<void> loadMoreData() async {
    if (isLoadingMore || !_hasMore) return;
    setState(() => isLoadingMore = true);
    try {
      List<Map<String, dynamic>> next = [];
      try {
        next = await _apiService.getRecommendationProperties(
          templateKey: database.get('recommendationTemplateKey')?.toString(),
          location: _onboardingRecommendationLocation(),
          limit: 12,
          offset: _page * 12,
        );
      } catch (_) {
        next = [];
      }
      if (next.isEmpty) {
        next = await _fallbackProperties(page: _page + 1, limit: 12);
      }
      if (mounted) {
        setState(() {
          if (next.isEmpty) {
            _hasMore = false;
          } else {
            _page++;
            allProperties.addAll(next);
            displayedProperties = List.from(allProperties);
            _rebuildReels();
          }
        });
      }
    } catch (e) {
      debugPrint('Load more properties error: $e');
      if (mounted) setState(() => _hasMore = false);
    } finally {
      if (mounted) setState(() => isLoadingMore = false);
    }
  }

  List<String> get _subCounties => [
    'All',
    ...{
      for (final p in allProperties) p['subCounty'] as String? ?? '',
    }.where((e) => e.isNotEmpty).toList(),
  ];

  List<String> get _districts => [
    'All',
    ...{
      for (final p in allProperties) p['district'] as String? ?? '',
    }.where((e) => e.isNotEmpty).toList(),
  ];

  void applyFilters() {
    final minPrice = double.tryParse(_minPriceCtrl.text);
    final maxPriceVal = double.tryParse(_maxPriceCtrl.text);

    setState(() {
      displayedProperties = allProperties.where((prop) {
        final matchesType =
            selectedType == 'All' || prop['type'] == selectedType;
        final matchesLocation =
            selectedLocation == 'All' || prop['location'] == selectedLocation;
        final matchesSub =
            selectedSubCounty == 'All' ||
            (prop['subCounty'] ?? '') == selectedSubCounty;
        final matchesDistrict =
            selectedDistrict == 'All' ||
            (prop['district'] ?? '') == selectedDistrict;
        final matchesPrice =
            (minPrice == null || prop['price'] >= minPrice) &&
            (maxPriceVal == null || prop['price'] <= maxPriceVal);
        return matchesType &&
            matchesLocation &&
            matchesSub &&
            matchesDistrict &&
            matchesPrice;
      }).toList();
      _rebuildReels();
    });

    // The `search` stage itself is recorded server side when recordSearch lands;
    // this only attaches the filter intent to the session.
    FunnelTracker.instance.setIntent(<String, dynamic>{
      'query': selectedType == 'All' ? null : selectedType,
      'propertyType': selectedType == 'All' ? null : selectedType,
      'area': selectedSubCounty == 'All' ? selectedLocation : selectedSubCounty,
      'district': selectedDistrict == 'All' ? null : selectedDistrict,
      'minPrice': minPrice,
      'maxPrice': maxPriceVal,
      'resultCount': displayedProperties.length,
    });

    unawaited(
      _apiService
          .recordSearch(
            query: selectedType == 'All' ? null : selectedType,
            location: selectedLocation == 'All' ? null : selectedLocation,
            propertyType: selectedType == 'All' ? null : selectedType,
            minPrice: minPrice,
            maxPrice: maxPriceVal,
            subCounty: selectedSubCounty == 'All' ? null : selectedSubCounty,
            district: selectedDistrict == 'All' ? null : selectedDistrict,
            filters: {
              'type': selectedType,
              'location': selectedLocation,
              'subCounty': selectedSubCounty,
              'district': selectedDistrict,
              'minPrice': _minPriceCtrl.text.trim(),
              'maxPrice': _maxPriceCtrl.text.trim(),
            },
            resultCount: displayedProperties.length,
            resultPropertyIds: displayedProperties
                .map((p) => p['id']?.toString() ?? '')
                .where((id) => id.isNotEmpty)
                .toList(),
          )
          .catchError((_) => <String, dynamic>{'success': false}),
    );
  }

  final TextEditingController _minPriceCtrl = TextEditingController();
  final TextEditingController _maxPriceCtrl = TextEditingController();

  void openFilterSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(5)),
      ),
      builder: (_) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 24,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        "Filter Properties",
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 20),
                      _filterDropdown(
                        "District",
                        selectedDistrict,
                        _districts,
                        (val) => setModalState(() => selectedDistrict = val!),
                      ),
                      const SizedBox(height: 16),
                      _filterDropdown(
                        "Sub-County",
                        selectedSubCounty,
                        _subCounties,
                        (val) => setModalState(() => selectedSubCounty = val!),
                      ),
                      const SizedBox(height: 16),
                      _filterDropdown("Location", selectedLocation, [
                        'All',
                        'Ntinda',
                        'Kisaasi',
                        'Naalya',
                        'Bweyogerere',
                      ], (val) => setModalState(() => selectedLocation = val!)),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _minPriceCtrl,
                              keyboardType: TextInputType.number,
                              decoration: _priceDecoration('Min Price'),
                              onChanged: (_) => applyFilters(),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _maxPriceCtrl,
                              keyboardType: TextInputType.number,
                              decoration: _priceDecoration('Max Price'),
                              onChanged: (_) => applyFilters(),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: () {
                            Navigator.pop(context);
                            applyFilters();
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color.fromARGB(
                              255,
                              169,
                              97,
                              14,
                            ),
                          ),
                          child: const Text(
                            "Apply Filters",
                            style: TextStyle(color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  InputDecoration _priceDecoration(String label) {
    return InputDecoration(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      labelText: label,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(30)),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(30),
        borderSide: const BorderSide(color: Colors.brown),
      ),
      floatingLabelStyle: const TextStyle(
        color: Color.fromARGB(255, 169, 97, 14),
      ),
    );
  }

  Widget _filterDropdown(
    String label,
    String value,
    List<String> items,
    Function(String?) onChanged,
  ) {
    return DropdownButtonFormField<String>(
      value: value,
      items: items
          .map((e) => DropdownMenuItem(value: e, child: Text(e)))
          .toList(),
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: label,
        border: OutlineInputBorder(
          borderRadius: const BorderRadius.all(Radius.circular(10)),
          borderSide: const BorderSide(color: Color.fromARGB(255, 169, 97, 14)),
        ),
        floatingLabelStyle: const TextStyle(
          color: Color.fromARGB(255, 169, 97, 14),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: const BorderRadius.all(Radius.circular(10)),
          borderSide: const BorderSide(
            color: Color.fromARGB(255, 169, 97, 14),
            width: 1.5,
          ),
        ),
      ),
    );
  }

  void _onAuthChanged() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void dispose() {
    AuthService.instance.removeListener(_onAuthChanged);
    SavedPropertiesController.instance.removeListener(
      _onSavedPropertiesChanged,
    );
    _scrollController.dispose();
    _reelScrollController.dispose();
    _disposeReelControllers();
    super.dispose();
  }

  Future<void> _onRefresh() async {
    await loadInitialData();
    await _loadVideoTours();
  }

  Widget buildShimmerCard() {
    return Shimmer.fromColors(
      baseColor: Colors.grey.shade300,
      highlightColor: Colors.grey.shade100,
      child: Card(
        margin: const EdgeInsets.only(bottom: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        child: Container(height: 220, color: Colors.white),
      ),
    );
  }

  Widget _buildReelSection() {
    if (reels.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              "Video Tours",
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            TextButton(
              onPressed: () => _openReelFullscreen(),
              child: const Text("View all"),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 260,
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              _onReelScroll();
              return false;
            },
            child: ListView.separated(
              controller: _reelScrollController,
              scrollDirection: Axis.horizontal,
              itemCount: reels.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final reel = reels[index];
                final controller = _reelControllers[index];
                final isActive = index == _activeReelIndex;
                final isInit = controller?.value.isInitialized ?? false;
                return GestureDetector(
                  onTap: () => _openReelFullscreen(initial: index),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: SizedBox(
                      width: 150,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Container(color: Colors.black12),
                          if (isInit)
                            Center(
                              child: AspectRatio(
                                aspectRatio: controller!.value.aspectRatio,
                                child: VideoPlayer(controller),
                              ),
                            ),
                          if (!isActive)
                            Container(
                              color: Colors.black.withValues(alpha: 0.35),
                              child: const Center(
                                child: Icon(
                                  Icons.play_circle_fill,
                                  color: Colors.white,
                                  size: 38,
                                ),
                              ),
                            ),
                          Container(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Colors.transparent, Colors.black54],
                              ),
                            ),
                          ),
                          Positioned(
                            left: 10,
                            right: 10,
                            bottom: 10,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  reel['title'] ?? '',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                                Text(
                                  reel['subCounty'] ?? '',
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  void _openReelFullscreen({int initial = 0}) {
    if (reels.isEmpty) return;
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
              child: TikTokVideoReel(videos: reels),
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

  Widget _buildPropertyCard(
    Map<String, dynamic> property, {
    EdgeInsetsGeometry? margin,
  }) {
    return PropertyListingCard(
      property: property,
      margin: margin ?? const EdgeInsets.only(bottom: 24),
      isSaved: _isSaved,
      onToggleSave: (id) => _toggleSaveProperty(property),
      onOpen: () {
        // Which listing the user chose, and where it sat in their feed — this is
        // the link between the search and the view the funnel cannot see
        // otherwise. getRecommendationProperties stores the match score as
        // 'score'; 'rank' is the position in the currently displayed list.
        final score =
            property['score'] is num
            ? property['score'] as num
            : property['matchScore'] is num
            ? property['matchScore'] as num
            : null;
        final rank = displayedProperties.indexWhere(
          (item) => item['id']?.toString() == property['id']?.toString(),
        );
        FunnelTracker.instance.track(
          FunnelStage.resultClick,
          propertyId: property['id']?.toString(),
          rank: rank >= 0 ? rank + 1 : null,
          score: score,
          metadata: const {'from': 'home'},
        );
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PropertyDetailsPage(property: property),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: isDark
          ? Theme.of(context).scaffoldBackgroundColor
          : Colors.grey.shade100,
      body: Container(
        color: isDark ? const Color(0xFF12100D) : const Color(0xFFF7F2E9),
        child: RefreshIndicator(
          onRefresh: _onRefresh,
          color: const Color(0xFFC9A24A),
          child: CustomScrollView(
            controller: _scrollController,
            slivers: [
              SliverAppBar(
                pinned: true,
                centerTitle: false,
                automaticallyImplyLeading: false,
                backgroundColor: isDark
                    ? const Color(0xFF12100D)
                    : const Color(0xFFF7F2E9),
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                toolbarHeight: 64,
                titleSpacing: 0,
                title: Padding(
                  padding: const EdgeInsets.only(left: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$_greeting, $_homeName',
                        style: GoogleFonts.manrope(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: isDark
                              ? const Color(0xFFF3ECE0)
                              : const Color(0xFF1E1B16),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(
                            Icons.location_on_outlined,
                            size: 13,
                            color: isDark
                                ? const Color(0xFFDCBB6E)
                                : const Color(0xFF85621D),
                          ),
                          const SizedBox(width: 3),
                          Text(
                            _locationLabel,
                            style: GoogleFonts.manrope(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: isDark
                                  ? const Color(0xFFA59C8C)
                                  : const Color(0xFF6B6457),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                actions: [
                  Padding(
                    padding: const EdgeInsets.only(right: 20),
                    child: ListenableBuilder(
                      listenable: UnreadBadge.instance,
                      builder: (context, _) {
                        final unread = UnreadBadge.instance.count;
                        return Badge(
                          isLabelVisible: unread > 0,
                          label: Text(unread > 99 ? '99+' : '$unread'),
                          backgroundColor: const Color(0xFFC0392B),
                          child: IconButton(
                            icon: Icon(
                              unread > 0
                                  ? Icons.notifications_rounded
                                  : Icons.notifications_none_rounded,
                              color: isDark
                                  ? const Color(0xFFF3ECE0)
                                  : const Color(0xFF1E1B16),
                            ),
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const NotificationsPage(),
                              ),
                            ),
                            style: IconButton.styleFrom(
                              backgroundColor: isDark
                                  ? const Color(0xFF1C1915)
                                  : const Color(0xFFFFFDF8),
                              side: BorderSide(
                                color: isDark
                                    ? const Color(0xFF2E2922)
                                    : const Color(0xFFE5DCCB),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: 'Find your next home near ',
                              style: GoogleFonts.playfairDisplay(
                                fontSize: 32,
                                height: 1.1,
                                fontWeight: FontWeight.w500,
                                color: isDark
                                    ? const Color(0xFFF3ECE0)
                                    : const Color(0xFF1E1B16),
                              ),
                            ),
                            TextSpan(
                              text: '$_locationLabel.',
                              style: GoogleFonts.playfairDisplay(
                                fontSize: 32,
                                height: 1.1,
                                fontWeight: FontWeight.w500,
                                color: isDark
                                    ? const Color(0xFFA59C8C)
                                    : const Color(0xFF6B6457),
                              ),
                            ),
                          ],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: GestureDetector(
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ExplorePage(),
                                ),
                              ),
                              child: Container(
                                height: 52,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF1C1915)
                                      : const Color(0xFFFFFDF8),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: isDark
                                        ? const Color(0xFF2E2922)
                                        : const Color(0xFFE5DCCB),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.search,
                                      color: isDark
                                          ? const Color(0xFFA59C8C)
                                          : const Color(0xFF6B6457),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        'Search areas, streets, property names',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: isDark
                                              ? const Color(0xFFA59C8C)
                                              : const Color(0xFF6B6457),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => ExplorePage()),
                            ),
                            child: Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFFF3ECE0)
                                    : const Color(0xFF1E1B16),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Icon(
                                Icons.tune,
                                color: isDark
                                    ? const Color(0xFF12100D)
                                    : const Color(0xFFFFFDF8),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        height: 38,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: _propertyCategories.take(6).map((type) {
                            final sel = selectedType == type;
                            return Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                showCheckmark: false,
                                label: Text(type),
                                selected: sel,
                                onSelected: (_) {
                                  setState(() {
                                    selectedType = type;
                                    applyFilters();
                                  });
                                },
                                backgroundColor: isDark
                                    ? const Color(0xFF1C1915)
                                    : const Color(0xFFFFFDF8),
                                selectedColor: isDark
                                    ? const Color(0xFFF3ECE0)
                                    : const Color(0xFF1E1B16),
                                labelStyle: TextStyle(
                                  color: sel
                                      ? (isDark
                                            ? const Color(0xFF12100D)
                                            : const Color(0xFFFFFDF8))
                                      : (isDark
                                            ? const Color(0xFFA59C8C)
                                            : const Color(0xFF6B6457)),
                                  fontWeight: FontWeight.w500,
                                ),
                                side: BorderSide(
                                  color: sel
                                      ? Colors.transparent
                                      : (isDark
                                            ? const Color(0xFF2E2922)
                                            : const Color(0xFFE5DCCB)),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(999),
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
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                sliver: isLoading
                    ? SliverList(
                        delegate: SliverChildListDelegate(
                          List.generate(3, (_) => buildShimmerCard()),
                        ),
                      )
                    : SliverList(
                        delegate: SliverChildListDelegate([
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12, top: 8),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Recommended',
                                  style: GoogleFonts.playfairDisplay(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w500,
                                    color: isDark
                                        ? const Color(0xFFF3ECE0)
                                        : const Color(0xFF1E1B16),
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => ExplorePage(),
                                    ),
                                  ),
                                  child: Text(
                                    'View all',
                                    style: TextStyle(
                                      color: isDark
                                          ? const Color(0xFFDCBB6E)
                                          : const Color(0xFF85621D),
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          ...displayedProperties.map((property) {
                            return _buildPropertyCard(property);
                          }),
                          if (!isLoading && displayedProperties.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 32),
                              child: Column(
                                children: [
                                  Icon(
                                    _loadFailed
                                        ? Icons.cloud_off
                                        : Icons.search_off,
                                    size: 42,
                                    color: Colors.grey,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    _loadFailed
                                        ? "Couldn't reach the server."
                                        : "No properties found.",
                                    style: const TextStyle(color: Colors.grey),
                                  ),
                                  const SizedBox(height: 8),
                                  TextButton(
                                    onPressed: () {
                                      setState(() => isLoading = true);
                                      loadInitialData();
                                    },
                                    child: const Text("Retry"),
                                  ),
                                ],
                              ),
                            ),
                          if (isLoadingMore)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 20),
                              child: Center(
                                child: ZLoadingIndicator(
                                  size: 22,
                                  strokeWidth: 2,
                                  color: Color.fromARGB(255, 169, 97, 14),
                                ),
                              ),
                            ),
                        ]),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _SearchHeaderDelegate({required this.child, required this.height});
  final Widget child;
  final double height;

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => SizedBox(height: maxExtent, child: child);

  @override
  bool shouldRebuild(covariant _SearchHeaderDelegate old) =>
      old.child != child || old.height != height;
}

class BottomNavBar extends StatefulWidget {
  const BottomNavBar({Key? key}) : super(key: key);

  @override
  State<BottomNavBar> createState() => _BottomNavBar();
}

class _BottomNavBar extends State<BottomNavBar> {
  int _selectedIndex = 0;

  List<Widget> get _pages => [
    const HomeScreen(),
    const SellPage(),
    ReelsPage(active: _selectedIndex == 2),
    const FavouritePage(),
    const ProfilePage(),
  ];

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    super.dispose();
  }

  void _onTapped(int index) {
    setState(() => _selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark
          ? const Color(0xFF12100D)
          : const Color(0xFFF7F2E9),
      body: IndexedStack(index: _selectedIndex, children: _pages),

      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1C1915) : const Color(0xF2FFFDF8),
          border: Border(
            top: BorderSide(
              color: isDark ? const Color(0xFF2E2922) : const Color(0xFFE5DCCB),
            ),
          ),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 68,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: _navItem(
                      icon: Icons.home_outlined,
                      activeIcon: Icons.home_rounded,
                      label: 'Home',
                      index: 0,
                      activeColor: isDark
                          ? const Color(0xFFF3ECE0)
                          : const Color(0xFF1E1B16),
                      inactiveColor: isDark
                          ? const Color(0xFFA59C8C)
                          : const Color(0xFF6B6457),
                    ),
                  ),
                  Expanded(
                    child: _navItem(
                      icon: Icons.storefront_outlined,
                      activeIcon: Icons.storefront,
                      label: 'Sell',
                      index: 1,
                      activeColor: isDark
                          ? const Color(0xFFF3ECE0)
                          : const Color(0xFF1E1B16),
                      inactiveColor: isDark
                          ? const Color(0xFFA59C8C)
                          : const Color(0xFF6B6457),
                    ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      onTap: () => _onTapped(2),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 50,
                            height: 50,
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF2A241C)
                                  : const Color(0xFF1E1B16),
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(
                                    0xFF1E1B16,
                                  ).withValues(alpha: 0.35),
                                  blurRadius: 24,
                                  offset: const Offset(0, 10),
                                ),
                              ],
                              border: Border.all(
                                color: isDark
                                    ? const Color(0xFF12100D)
                                    : const Color(0xFFF7F2E9),
                                width: 4,
                              ),
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              color: Color(0xFFC9A24A),
                              size: 26,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Reels',
                            style: TextStyle(
                              color: isDark
                                  ? const Color(0xFFA59C8C)
                                  : const Color(0xFF6B6457),
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: _navItem(
                      icon: Icons.favorite_border_rounded,
                      activeIcon: Icons.favorite_rounded,
                      label: 'Saved',
                      index: 3,
                      activeColor: isDark
                          ? const Color(0xFFF3ECE0)
                          : const Color(0xFF1E1B16),
                      inactiveColor: isDark
                          ? const Color(0xFFA59C8C)
                          : const Color(0xFF6B6457),
                    ),
                  ),
                  Expanded(
                    child: _navItem(
                      icon: Icons.person_outline_rounded,
                      activeIcon: Icons.person_rounded,
                      label: 'Profile',
                      index: 4,
                      activeColor: isDark
                          ? const Color(0xFFF3ECE0)
                          : const Color(0xFF1E1B16),
                      inactiveColor: isDark
                          ? const Color(0xFFA59C8C)
                          : const Color(0xFF6B6457),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _navItem({
    required IconData icon,
    required IconData activeIcon,
    required String label,
    required int index,
    required Color activeColor,
    required Color inactiveColor,
  }) {
    final selected = _selectedIndex == index;
    final color = selected ? activeColor : inactiveColor;
    return InkWell(
      onTap: () => _onTapped(index),
      child: Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(selected ? activeIcon : icon, color: color, size: 24),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 4),
            Container(
              width: 4,
              height: 4,
              decoration: BoxDecoration(
                color: selected ? const Color(0xFFC9A24A) : Colors.transparent,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
