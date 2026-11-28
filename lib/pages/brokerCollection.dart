import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:zcanopy/services/gateway_api.dart';
import 'package:zcanopy/services/saved_properties_controller.dart';
import 'package:zcanopy/pages/itemDetails.dart';
import 'package:zcanopy/utils/auth_gate.dart';
import 'package:zcanopy/utils/theme_extensions.dart';
import 'package:zcanopy/widgets/property_listing_card.dart';
import 'package:zcanopy/widgets/tiktok_video_reel.dart';
import 'package:zcanopy/widgets/video_tour_player.dart';

const _primary = Color(0xFFC9A24A);

class BrokerCollectionPage extends StatefulWidget {
  final String brokerCode;
  final String brokerName;
  final String brokerPhone;
  final num? brokerRating;

  const BrokerCollectionPage({
    super.key,
    required this.brokerCode,
    required this.brokerName,
    this.brokerPhone = '',
    this.brokerRating,
  });

  @override
  State<BrokerCollectionPage> createState() => _BrokerCollectionPageState();
}

class _BrokerCollectionPageState extends State<BrokerCollectionPage> {
  final _api = GatewayApi();
  List<Map<String, dynamic>> _properties = [];
  bool _loading = true;
  bool _failed = false;
  final Set<String> _savedProperties = {};

  @override
  void initState() {
    super.initState();
    SavedPropertiesController.instance.addListener(_onSavedPropertiesChanged);
    _savedProperties.addAll(SavedPropertiesController.instance.ids);
    _load();
  }

  @override
  void dispose() {
    SavedPropertiesController.instance.removeListener(_onSavedPropertiesChanged);
    super.dispose();
  }

  void _onSavedPropertiesChanged() {
    if (!mounted) return;
    setState(() {
      _savedProperties
        ..clear()
        ..addAll(SavedPropertiesController.instance.ids);
    });
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final res = await _api.getBrokerPropertiesForCustomer(
        brokerCode: widget.brokerCode,
        page: 1,
        limit: 50,
      );
      final raw = res['properties'];
      final list = raw is List
          ? raw
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
          : <Map<String, dynamic>>[];
      _applyBrokerMeta(list);
      if (mounted) {
        setState(() {
          _properties = list;
          _loading = false;
        });
      }
    } catch (e) {
      debugPrint('Broker properties fetch failed: $e');
      if (mounted) {
        setState(() {
          _properties = [];
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  void _applyBrokerMeta(List<Map<String, dynamic>> list) {
    for (final p in list) {
      p['brokerCode'] ??= widget.brokerCode;
      p['brokerName'] ??= widget.brokerName;
      p['brokerPhone'] ??= widget.brokerPhone;
    }
  }

  Future<void> _toggleSaveProperty(String id) async {
    if (!await ensureSignedIn(context)) return;
    if (!mounted) return;
    final property = _properties.firstWhere(
      (item) => item['id']?.toString() == id,
      orElse: () => <String, dynamic>{'id': id},
    );
    final rawImage = property['imageUrl'] ?? property['image'];
    final imageUrl = rawImage is List && rawImage.isNotEmpty
        ? rawImage.first.toString()
        : rawImage?.toString();
    try {
      await SavedPropertiesController.instance.toggle(
        propertyId: id,
        propertyTitle:
            (property['title'] ?? property['name'] ?? property['houseName'])
                ?.toString(),
        propertyLocation:
            (property['location'] ?? property['subCounty'])?.toString(),
        brokerCode: (property['brokerCode'] ?? widget.brokerCode).toString(),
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

  bool _isSaved(String id) => SavedPropertiesController.instance.isSaved(id);

  void _openDetails(Map<String, dynamic> property) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PropertyDetailsPage(property: property),
      ),
    );
  }

  void _openVideoTour(Map<String, dynamic> property) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => VideoTourPlayer(property: property)),
    );
  }

  List<Map<String, dynamic>> get _videoTours => _properties
      .where((p) => p['video'] != null && p['video'].toString().isNotEmpty)
      .map(
        (p) => {
          'id': p['id']?.toString() ?? '',
          'videoUrl': p['video'],
          'videoUrls': p['videoUrl'] is List ? p['videoUrl'] : [p['video']],
          'imageUrl': p['imageUrl'] is List ? p['imageUrl'] : [p['image']].where((e) => (e ?? '').toString().isNotEmpty).toList(),
          'title': p['name']?.toString() ?? 'Property tour',
          'description': p['description']?.toString() ?? '',
          'propertyType': p['type']?.toString() ?? p['propertyType']?.toString() ?? '',
          'location': p['location']?.toString() ?? '',
          'subCounty': p['subCounty']?.toString() ?? '',
          'district': p['district']?.toString() ?? '',
          'brokerCode': widget.brokerCode,
          'brokerName': widget.brokerName,
          'brokerPhone': widget.brokerPhone,
          'price': p['price'],
          'isAvailable': p['isAvailable'] ?? p['status']?.toString() != 'Booked',
          'property': p,
        },
      )
      .toList();

  void _openVideoTours() {
    final videos = _videoTours;
    if (videos.isEmpty) return;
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
              child: TikTokVideoReel(videos: videos),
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

  String get _initials {
    final parts = widget.brokerName.trim().split(RegExp(r'\s+'));
    if (parts.length >= 2) {
      return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
    }
    return widget.brokerName.isNotEmpty
        ? widget.brokerName[0].toUpperCase()
        : 'B';
  }

  @override
  Widget build(BuildContext context) {
    final hasTours = _videoTours.isNotEmpty;
    return Scaffold(
      backgroundColor: Theme.of(context).brightness==Brightness.dark ? const Color(0xFF12100D) : const Color(0xFFF7F2E9),
      floatingActionButton: hasTours
          ? FloatingActionButton.extended(
              onPressed: _openVideoTours,
              heroTag: 'broker_video_tours',
              backgroundColor: const Color(0xFF12100D),
              foregroundColor: const Color(0xFFF7F2E9),
              elevation: 6,
              icon: const Icon(Icons.play_circle_fill, size: 22),
              label: const Text(
                'Video Tours',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: _load,
        color: _primary,
        child: CustomScrollView(
          slivers: [
            SliverAppBar(
              pinned: true,
              expandedHeight: 190,
              backgroundColor: const Color(0xFF12100D),
              foregroundColor: const Color(0xFFF7F2E9),
              elevation: 0,
              flexibleSpace: FlexibleSpaceBar(
                collapseMode: CollapseMode.parallax,
                background: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF2A241C), Color(0xFF1E1B16), Color(0xFF33291D)],
                    ),
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: _BrokerHeader(
                name: widget.brokerName,
                initials: _initials,
                rating: widget.brokerRating,
                listingCount: _properties.length,
              ),
            ),
            if (_loading)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 80),
                  child: Center(
                    child: CircularProgressIndicator(color: _primary),
                  ),
                ),
              )
            else if (_properties.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: _failed
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.cloud_off,
                              size: 40,
                              color: Colors.grey,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              "Couldn't load properties. Check your connection.",
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: context.appMutedTextColor,
                              ),
                            ),
                            const SizedBox(height: 12),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF12100D),
                                foregroundColor: const Color(0xFFF7F2E9),
                              ),
                              onPressed: () {
                                setState(() => _loading = true);
                                _load();
                              },
                              child: const Text('Retry'),
                            ),
                          ],
                        )
                      : Text(
                          'No properties from this broker yet.',
                          style: TextStyle(color: context.appMutedTextColor),
                        ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final property = _properties[index];
                    return PropertyListingCard(
                      property: property,
                      isSaved: _isSaved,
                      onToggleSave: _toggleSaveProperty,
                      onOpen: () => _openDetails(property),
                      onPlayVideo: () => _openVideoTour(property),
                    );
                  }, childCount: _properties.length),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _BrokerHeader extends StatelessWidget {
  final String name;
  final String initials;
  final num? rating;
  final int listingCount;

  const _BrokerHeader({
    required this.name,
    required this.initials,
    required this.rating,
    required this.listingCount,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDarkMode;
    final muted = context.appMutedTextColor;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 16, 12, 8),
      padding: const EdgeInsets.fromLTRB(12, 20, 12, 16),
      decoration: BoxDecoration(
        color: context.appCardColor,
        borderRadius: BorderRadius.circular(20),
        border: isDark ? Border.all(color: Colors.white12) : null,
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF6B4A1F), _primary],
                  ),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2.5),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.15),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: Text(
                  initials,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: isDark ? Colors.white : Colors.black87,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.verified,
                          color: Color(0xFF1B9E48),
                          size: 18,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(
                          Icons.pin_drop_outlined,
                          size: 15,
                          color: _primary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '$listingCount listings available',
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                      ],
                    ),
                    if (rating != null) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          for (var i = 1; i <= 5; i++)
                            Icon(
                              i <= rating!.round()
                                  ? Icons.star_rate_rounded
                                  : Icons.star_outline_rounded,
                              color: Colors.amber,
                              size: 16,
                            ),
                          const SizedBox(width: 6),
                          Text(
                            rating!.toStringAsFixed(1),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: muted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
