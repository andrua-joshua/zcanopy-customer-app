import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:zcanopy/pages/itemDetails.dart';
import 'package:zcanopy/services/gateway_api.dart';
import 'package:zcanopy/utils/currency.dart';
import 'package:zcanopy/utils/property_normalizer.dart';
import 'package:zcanopy/utils/theme_extensions.dart';

class MyBookingsPage extends StatefulWidget {
  const MyBookingsPage({super.key});

  @override
  State<MyBookingsPage> createState() => _MyBookingsPageState();
}

class _MyBookingsPageState extends State<MyBookingsPage> {
  final _api = GatewayApi();
  final _db = Hive.box('myStore');
  List<Map<String, dynamic>> _bookings = [];
  bool _loading = true;
  String? _error;

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  @override
  void initState() {
    super.initState();
    _loadBookings();
  }

  Future<void> _loadBookings() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _api.getCustomerBookings(page: 1, limit: 50);
      final raw = data['bookings'] ?? data['data'] ?? data['items'];
      final remote = normalizeBookings(raw);
      final local = (_db.get('userBookings', defaultValue: <dynamic>[]) as List)
          .whereType<Map>()
          .map((e) => normalizeBooking(Map<String, dynamic>.from(e)))
          .toList();

      final seenIds = <String>{};
      final seenProperties = <String>{};
      final merged = <Map<String, dynamic>>[];
      for (final booking in [...remote, ...local]) {
        final id =
            (booking['id'] ?? booking['transactionCode'] ?? '').toString();
        final propertyId = (booking['propertyId'] ?? booking['property_id'] ?? '')
            .toString();
        if (id.isNotEmpty && !seenIds.add(id)) continue;
        if (propertyId.isNotEmpty && seenProperties.contains(propertyId)) {
          continue;
        }
        if (propertyId.isNotEmpty) seenProperties.add(propertyId);
        merged.add(booking);
      }

      if (!mounted) return;
      setState(() {
        _bookings = merged;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = "Couldn't load your bookings.";
        _loading = false;
      });
    }
  }

  String _dateLabel(String raw) {
    if (raw.isEmpty) return 'Date on request';
    final parsed = DateTime.tryParse(raw);
    if (parsed != null) {
      return '${parsed.day} ${_months[parsed.month - 1]} ${parsed.year}';
    }
    return raw.length > 10 ? raw.substring(0, 10) : raw;
  }

  String _amount(Map<String, dynamic> booking) {
    final amount = booking['amount'];
    if (amount == null || amount.toString().isEmpty) return '';
    if (amount is num) return formatUgx(amount);
    final text = amount.toString();
    return text.startsWith('UGX') ? text : 'UGX $text';
  }

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'approved':
      case 'paid':
      case 'success':
      case 'completed':
        return context.appSage;
      case 'rejected':
      case 'declined':
      case 'cancelled':
      case 'failed':
        return const Color(0xFFB45454);
      default:
        return context.appGoldDeep;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ink = context.appInk;
    final muted = context.appMuted;
    final paper = context.appPaper;
    final line = context.appLine;
    final champagne = context.appChampagne;
    final goldDeep = context.appGoldDeep;

    return Scaffold(
      backgroundColor: context.appIvory,
      appBar: AppBar(
        backgroundColor: context.appIvory,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          onPressed: () => Navigator.maybePop(context),
          icon: Icon(Icons.arrow_back_ios_new_rounded,
              size: 18, color: ink),
        ),
        title: Text(
          'My bookings',
          style: GoogleFonts.playfairDisplay(
            color: ink,
            fontSize: 20,
            fontWeight: FontWeight.w500,
          ),
        ),
        actions: [
          IconButton(
            onPressed: _loadBookings,
            icon: Icon(Icons.refresh_rounded, size: 18, color: muted),
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? Center(
                child: CircularProgressIndicator(color: context.appGold),
              )
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.cloud_off_outlined,
                              size: 32, color: goldDeep),
                          const SizedBox(height: 12),
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: ink, fontSize: 15),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: _loadBookings,
                            style: FilledButton.styleFrom(
                              backgroundColor: ink,
                              foregroundColor: context.appIvory,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            icon: const Icon(Icons.refresh_rounded, size: 16),
                            label: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  )
                : _bookings.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.calendar_month_outlined,
                                  size: 32, color: goldDeep),
                              const SizedBox(height: 12),
                              Text(
                                'No bookings yet',
                                style: GoogleFonts.playfairDisplay(
                                  color: ink,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Book a tour or inspection and it will appear here.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: muted, fontSize: 13),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                        itemCount: _bookings.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 12),
                        itemBuilder: (context, i) =>
                            _bookingCard(_bookings[i], ink, muted, paper, line,
                                champagne, goldDeep),
                      ),
      ),
    );
  }

  Widget _bookingCard(
    Map<String, dynamic> booking,
    Color ink,
    Color muted,
    Color paper,
    Color line,
    Color champagne,
    Color goldDeep,
  ) {
    final propertyId =
        (booking['propertyId'] ?? booking['property_id'] ?? '').toString();
    final title = (booking['houseName'] ??
            booking['propertyName'] ??
            booking['propertyTitle'] ??
            'Property')
        .toString();
    final image = (booking['houseImg'] ??
            booking['imageUrl'] ??
            booking['image'] ??
            '')
        .toString();
    final date = _dateLabel((booking['date'] ?? '').toString());
    final status = (booking['status'] ?? 'Pending').toString();
    final statusColor = _statusColor(status);
    final amount = _amount(booking);
    final ref = (booking['id'] ?? '').toString();

    return InkWell(
      onTap: propertyId.isEmpty
          ? null
          : () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => PropertyDetailsPage(itemID: propertyId),
                ),
              ),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: paper,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    width: 72,
                    height: 72,
                    child: image.isEmpty
                        ? Container(
                            color: champagne,
                            child: Icon(Icons.home_outlined,
                                size: 24, color: goldDeep),
                          )
                        : Image.network(
                            image,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              color: champagne,
                              child: Icon(Icons.home_outlined,
                                  size: 24, color: goldDeep),
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.playfairDisplay(
                          color: ink,
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(Icons.calendar_today_outlined,
                              size: 12, color: muted),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              date,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: muted, fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    status,
                    style: TextStyle(
                      color: statusColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            if (amount.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                amount,
                style: TextStyle(
                  color: ink,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (ref.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Ref: $ref',
                style: TextStyle(color: muted, fontSize: 11),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
