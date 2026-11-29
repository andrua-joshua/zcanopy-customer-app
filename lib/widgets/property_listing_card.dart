import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:zcanopy/utils/currency.dart';

/// Shared property listing card — same format used across the Home and
/// broker screens. Renders the hero image, save bookmark, optional video-tour
/// overlay, availability, price, location and broker details.
class PropertyListingCard extends StatelessWidget {
  final Map<String, dynamic> property;
  final bool Function(String id)? isSaved;
  final void Function(String id)? onToggleSave;
  final VoidCallback? onOpen;
  final VoidCallback? onPlayVideo;
  final EdgeInsetsGeometry? margin;

  const PropertyListingCard({
    super.key,
    required this.property,
    this.isSaved,
    this.onToggleSave,
    this.onOpen,
    this.onPlayVideo,
    this.margin,
  });

  String get _imageUrl {
    final images = property['images'];
    if (images is List && images.isNotEmpty) {
      return images.first.toString();
    }
    final imageUrl = property['imageUrl'];
    if (imageUrl is List && imageUrl.isNotEmpty) {
      return imageUrl.first.toString();
    }
    if (imageUrl != null && imageUrl.toString().isNotEmpty) {
      return imageUrl.toString();
    }
    final single = property['image'] ?? property['mainImage'];
    return single?.toString() ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? const Color(0xFFF3ECE0) : const Color(0xFF1E1B16);
    final muted = isDark ? const Color(0xFFA59C8C) : const Color(0xFF6B6457);
    final paper = isDark ? const Color(0xFF1C1915) : const Color(0xFFFFFDF8);
    final line = isDark ? const Color(0xFF2E2922) : const Color(0xFFE5DCCB);
    final sageSoft = isDark ? const Color(0xFF1C2A23) : const Color(0xFFEAF1EC);
    final sage = isDark ? const Color(0xFF89B095) : const Color(0xFF5E7A66);
    final goldDeep = isDark ? const Color(0xFFDCBB6E) : const Color(0xFF85621D);
    final champagne = isDark ? const Color(0xFF2A241C) : const Color(0xFFEFE4CC);

    final hasVideo = property['video'] != null &&
        property['video'].toString().isNotEmpty;
    final booked = property['status']?.toString().toLowerCase() == 'booked';
    final area = (property['subCounty']?.toString().isNotEmpty == true
            ? property['subCounty']
            : property['location'])
        ?.toString() ?? '';
    final beds = property['bedrooms'] ?? property['beds'];
    final baths = property['bathrooms'] ?? property['baths'];
    final measurement = property['measurement']?.toString().trim() ?? '';
    final areaSqm = property['areaSqm']?.toString().trim() ?? '';
    final areaSpec = measurement.isNotEmpty
        ? measurement
        : areaSqm.isNotEmpty
            ? '$areaSqm sqm'
            : '';
    final listingKind = (property['listingKind'] ?? '')
        .toString()
        .toLowerCase()
        .trim();
    final isSale = listingKind.contains('sale') ||
        listingKind.contains('buy') ||
        listingKind.contains('sell');
    final specs = <String>[
      if (beds != null) '${beds.toString()} bd',
      if (baths != null) '${baths.toString()} ba',
      if (areaSpec.isNotEmpty) areaSpec,
    ].join(' · ');
    final broker = property['brokerName']?.toString() ?? 'Broker';
    final id = property['id']?.toString() ?? '';

    return GestureDetector(
      onTap: onOpen,
      child: Padding(
        padding: margin ?? const EdgeInsets.only(bottom: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: AspectRatio(
                    aspectRatio: 4 / 3,
                    child: _imageUrl.isEmpty
                        ? Container(
                            color: champagne,
                            child: Icon(Icons.home_outlined,
                                color: muted, size: 40),
                          )
                        : Image.network(
                            _imageUrl,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Container(
                              color: champagne,
                              child: Icon(Icons.home_outlined,
                                  color: muted, size: 40),
                            ),
                          ),
                  ),
                ),
                Positioned(
                  top: 12,
                  right: 12,
                  child: GestureDetector(
                    onTap: id.isEmpty ? null : () => onToggleSave?.call(id),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: paper.withValues(alpha: 0.92),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        id.isNotEmpty && (isSaved?.call(id) ?? false)
                            ? Icons.bookmark
                            : Icons.bookmark_border,
                        size: 18,
                        color: ink,
                      ),
                    ),
                  ),
                ),
                if (hasVideo)
                  Positioned(
                    bottom: 12,
                    left: 12,
                    child: onPlayVideo != null
                        ? GestureDetector(
                            onTap: onPlayVideo,
                            child: _videoPill(),
                          )
                        : _videoPill(),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        property['name']?.toString() ?? 'Property',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: ink,
                            fontSize: 17,
                            fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Icon(Icons.location_on_outlined,
                              size: 14, color: Color(0xFF6B6457)),
                          if (area.isNotEmpty)
                            Text(area,
                                style: TextStyle(color: muted, fontSize: 13)),
                          if (area.isNotEmpty && specs.isNotEmpty)
                            Text('•', style: TextStyle(color: line)),
                          if (specs.isNotEmpty)
                            Text(specs,
                                style: TextStyle(color: muted, fontSize: 13)),
                          if ((area.isNotEmpty || specs.isNotEmpty) &&
                              broker.isNotEmpty)
                            Text('•', style: TextStyle(color: line)),
                          if (broker.isNotEmpty)
                            Text(broker,
                                style: TextStyle(color: muted, fontSize: 13)),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: booked ? champagne : sageSoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: booked ? goldDeep : sage,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        booked ? 'Booked' : 'Available',
                        style: TextStyle(
                            color: booked ? goldDeep : sage,
                            fontSize: 11,
                            fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            RichText(
              text: TextSpan(
                style: GoogleFonts.playfairDisplay(
                    color: ink, fontSize: 22, fontWeight: FontWeight.w600),
                children: [
                  TextSpan(text: formatUgx(property['price'])),
                  TextSpan(
                    text: isSale ? '' : ' / mo',
                    style: GoogleFonts.manrope(
                        color: muted,
                        fontSize: 13,
                        fontWeight: FontWeight.w400),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _videoPill() {
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 4, 10, 4),
      decoration: BoxDecoration(
        color: const Color(0xCC1E1B16),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 20,
            height: 20,
            decoration: const BoxDecoration(
              color: Color(0xFFFFFDF8),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.play_arrow_rounded,
                size: 14, color: Color(0xFF1E1B16)),
          ),
          const SizedBox(width: 6),
          const Text('Video tour',
              style: TextStyle(
                  color: Color(0xFFFFFDF8),
                  fontSize: 11,
                  fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}
