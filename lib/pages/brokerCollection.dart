import 'package:flutter/material.dart';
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
  String _tenure = '';
  bool? _brokerVerified;
  List<Map<String, dynamic>> _reviews = [];
  bool _reviewsLoading = true;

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
      _loadBrokerProfile(list);
      _loadReviews(list);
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
      p['name'] ??= p['title'] ?? p['propertyTitle'];
      final images = p['imageUrl'];
      if (p['image'] == null && images is List && images.isNotEmpty) {
        p['image'] = images.first.toString();
      }
      final videos = p['videoUrl'];
      if (p['video'] == null && videos is List && videos.isNotEmpty) {
        p['video'] = videos.first.toString();
      }
    }
  }

  DateTime? _parseDate(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    return DateTime.tryParse(value.toString());
  }

  String _tenureLabel(DateTime joined) {
    final now = DateTime.now();
    final days = now.difference(joined).inDays;
    if (days < 1) return 'New on ZCanopy';
    if (days < 30) return 'On ZCanopy for $days ${days == 1 ? 'day' : 'days'}';
    final months = (days / 30).floor();
    if (months < 12) {
      return 'On ZCanopy for $months ${months == 1 ? 'month' : 'months'}';
    }
    final years = (days / 365).floor();
    return 'On ZCanopy for $years ${years == 1 ? 'year' : 'years'}';
  }

  bool? _parseVerified(Map broker) {
    final raw = broker['isVerified'] ??
        broker['verified'] ??
        broker['isVerifiedBroker'];
    if (raw != null) {
      if (raw is bool) return raw;
      if (raw is num) return raw != 0;
      final value = raw.toString().trim().toLowerCase();
      if (value.isNotEmpty) {
        if ({'true', '1', 'yes', 'verified', 'approved'}.contains(value)) {
          return true;
        }
        if ({'false', '0', 'no', 'unverified', 'pending', 'rejected'}
            .contains(value)) {
          return false;
        }
      }
    }
    final status = (broker['verificationStatus'] ?? broker['kycStatus'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    if (status.isEmpty) return null;
    if ({'approved', 'verified', 'active'}.contains(status)) return true;
    if ({'pending', 'rejected', 'unverified', 'not_verified'}.contains(status)) {
      return false;
    }
    return null;
  }

  Future<void> _loadBrokerProfile(List<Map<String, dynamic>> properties) async {
    DateTime? joined;
    bool? verified;
    try {
      Map<String, dynamic> data;
      try {
        data = await _api.getCustomerBrokerSummary(widget.brokerCode);
      } catch (_) {
        data = await _api.getBroker(widget.brokerCode);
      }
      final broker = data['broker'] ?? data['data'] ?? data;
      if (broker is Map) {
        joined = _parseDate(broker['createdAt'] ?? broker['created_at']);
        verified = _parseVerified(broker);
      }
    } catch (_) {}
    for (final property in properties) {
      final date = _parseDate(property['createdAt'] ?? property['created_at']);
      if (date != null && (joined == null || date.isBefore(joined))) {
        joined = date;
      }
    }
    final joinedDate = joined;
    if (mounted) {
      setState(() {
        _tenure = joinedDate == null ? 'New on ZCanopy' : _tenureLabel(joinedDate);
        _brokerVerified = verified;
      });
    }
  }

  Future<void> _loadReviews(List<Map<String, dynamic>> properties) async {
    if (!mounted) return;
    setState(() => _reviewsLoading = true);
    final batches = await Future.wait(properties.take(20).map((property) async {
      final id = (property['id'] ?? property['propertyId'] ?? '').toString();
      if (id.isEmpty) return <Map<String, dynamic>>[];
      try {
        final data = await _api.getPropertyComments(propertyId: id, limit: 50);
        final raw = data['comments'] ?? data['data'] ?? [];
        if (raw is! List) return <Map<String, dynamic>>[];
        return raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      } catch (_) {
        return <Map<String, dynamic>>[];
      }
    }));
    final reviews = batches.expand((batch) => batch).toList();
    if (!mounted) return;
    setState(() {
      _reviews = reviews;
      _reviewsLoading = false;
    });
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

  Widget _buildReviewsTab() {
    final isDark = context.isDarkMode;
    final ink = isDark ? const Color(0xFFF3ECE0) : const Color(0xFF1E1B16);
    final muted = isDark ? const Color(0xFFA59C8C) : const Color(0xFF6B6457);
    final line = isDark ? const Color(0xFF2E2922) : const Color(0xFFE5DCCB);
    final rating = widget.brokerRating;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Row(
          children: [
            const Icon(Icons.star_rate_rounded, color: Colors.amber, size: 20),
            const SizedBox(width: 6),
            Text(
              rating != null
                  ? '${rating.toStringAsFixed(1)} rating'
                  : 'Rating not available',
              style: TextStyle(
                color: ink,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              '${_reviews.length} ${_reviews.length == 1 ? 'review' : 'reviews'}',
              style: TextStyle(color: muted, fontSize: 13),
            ),
          ],
        ),
        const SizedBox(height: 18),
        if (_reviewsLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Center(
              child: CircularProgressIndicator(color: _primary),
            ),
          )
        else if (_reviews.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: line),
            ),
            child: Column(
              children: [
                Icon(Icons.rate_review_outlined, size: 34, color: muted),
                const SizedBox(height: 10),
                Text(
                  'No broker reviews yet',
                  style: TextStyle(
                    color: ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Feedback from completed tours will appear here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted, fontSize: 13),
                ),
              ],
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _reviews.length,
            separatorBuilder: (_, _) => Divider(color: line, height: 24),
            itemBuilder: (context, index) =>
                _BrokerReviewTile(review: _reviews[index]),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasTours = _videoTours.isNotEmpty;
    final isDark = context.isDarkMode;
    final background = isDark ? const Color(0xFF12100D) : const Color(0xFFF7F2E9);
    final ink = isDark ? const Color(0xFFF3ECE0) : const Color(0xFF1E1B16);
    final muted = isDark ? const Color(0xFFA59C8C) : const Color(0xFF6B6457);

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: background,
        appBar: AppBar(
          title: Text(
            'Broker details',
            style: TextStyle(color: ink, fontWeight: FontWeight.w700),
          ),
          backgroundColor: background,
          foregroundColor: ink,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(136),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _BrokerSummary(
                  name: widget.brokerName,
                  initials: _initials,
                  rating: widget.brokerRating,
                  listingCount: _properties.length,
                  reviewCount: _reviews.length,
                  tenure: _tenure,
                  isVerified: _brokerVerified,
                ),
                TabBar(
                  labelColor: ink,
                  unselectedLabelColor: muted,
                  indicatorColor: _primary,
                  dividerHeight: 0,
                  dividerColor: Colors.transparent,
                  tabs: const [
                    Tab(icon: Icon(Icons.home_outlined), text: 'Properties'),
                    Tab(icon: Icon(Icons.rate_review_outlined), text: 'Reviews'),
                  ],
                ),
              ],
            ),
          ),
        ),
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
        body: TabBarView(
          children: [
            RefreshIndicator(
              onRefresh: _load,
              color: _primary,
              child: CustomScrollView(
                slivers: [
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
                                style:
                                    TextStyle(color: context.appMutedTextColor),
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
                            margin: const EdgeInsets.only(bottom: 24),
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
            RefreshIndicator(
              onRefresh: _load,
              color: _primary,
              child: _buildReviewsTab(),
            ),
          ],
        ),
      ),
    );
  }
}

class _BrokerSummary extends StatelessWidget {
  final String name;
  final String initials;
  final num? rating;
  final int listingCount;
  final int reviewCount;
  final String tenure;
  final bool? isVerified;

  const _BrokerSummary({
    required this.name,
    required this.initials,
    required this.rating,
    required this.listingCount,
    required this.reviewCount,
    required this.tenure,
    required this.isVerified,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDarkMode;
    final ink = isDark ? const Color(0xFFF3ECE0) : const Color(0xFF1E1B16);
    final muted = isDark ? const Color(0xFFA59C8C) : const Color(0xFF6B6457);
    final verified = isVerified;
    final stats = <String>[
      '$listingCount ${listingCount == 1 ? 'listing' : 'listings'}',
      if (rating != null) '${rating!.toStringAsFixed(1)} rating',
      '$reviewCount ${reviewCount == 1 ? 'review' : 'reviews'}',
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF6B4A1F), _primary],
              ),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              initials,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ink,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (verified != null) ...[
                      const SizedBox(width: 8),
                      _VerificationBadge(verified: verified),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(
                      Icons.schedule_outlined,
                      size: 13,
                      color: _primary,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        tenure.isEmpty ? 'New on ZCanopy' : tenure,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ink,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  stats.join('  •  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: muted, fontSize: 11.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _VerificationBadge extends StatelessWidget {
  final bool verified;

  const _VerificationBadge({required this.verified});

  @override
  Widget build(BuildContext context) {
    final color = verified ? const Color(0xFF1B9E48) : const Color(0xFF8C8070);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: verified ? 0.14 : 0.10),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            verified ? Icons.verified_rounded : Icons.verified_outlined,
            size: 12,
            color: color,
          ),
          const SizedBox(width: 3),
          Text(
            verified ? 'Verified' : 'Not verified',
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _BrokerReviewTile extends StatelessWidget {
  final Map<String, dynamic> review;

  const _BrokerReviewTile({required this.review});

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDarkMode;
    final ink = isDark ? const Color(0xFFF3ECE0) : const Color(0xFF1E1B16);
    final muted = context.appMutedTextColor;
    final name = (review['customerName'] ??
            review['name'] ??
            review['userName'] ??
            'Customer')
        .toString();
    final text = (review['comment'] ?? review['text'] ?? review['body'] ?? '')
        .toString();
    final rating = review['rating'];
    final createdAt = review['createdAt'] ?? review['created_at'];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 18,
          backgroundColor: _primary.withValues(alpha: 0.18),
          child: Text(
            name.trim().isEmpty ? 'C' : name.trim()[0].toUpperCase(),
            style: const TextStyle(
              color: _primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      name,
                      style: TextStyle(
                        color: ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (createdAt != null)
                    Text(
                      createdAt.toString().split('T').first,
                      style: TextStyle(color: muted, fontSize: 11),
                    ),
                ],
              ),
              const SizedBox(height: 5),
              if (rating is num)
                Row(
                  children: [
                    for (var i = 1; i <= 5; i++)
                      Icon(
                        i <= rating.round()
                            ? Icons.star_rate_rounded
                            : Icons.star_border_rounded,
                        color: Colors.amber,
                        size: 14,
                      ),
                  ],
                ),
              if (text.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  text,
                  style: TextStyle(color: muted, fontSize: 13, height: 1.4),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
