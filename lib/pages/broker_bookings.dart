import 'package:flutter/material.dart';
import 'package:zcanopy/services/gateway_api.dart';
import 'package:zcanopy/utils/currency.dart';
import 'package:zcanopy/utils/theme_extensions.dart';

class BrokerBookingsPage extends StatefulWidget {
  const BrokerBookingsPage({super.key});

  @override
  State<BrokerBookingsPage> createState() => _BrokerBookingsPageState();
}

class _BrokerBookingsPageState extends State<BrokerBookingsPage> {
  final GatewayApi _api = GatewayApi();
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _bookings = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await _api.getBrokerBookings(page: 1, limit: 50);
      final raw = response['bookings'] ?? response['data'] ?? response['items'];
      if (!mounted) return;
      setState(() {
        _bookings = raw is List
            ? raw
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .toList()
            : <Map<String, dynamic>>[];
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is ApiException ? e.message : 'Could not load bookings';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appIvory,
      appBar: AppBar(
        backgroundColor: context.appIvory,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: Text(
          'Broker bookings',
          style: TextStyle(color: context.appInk, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            onPressed: _load,
            icon: Icon(Icons.refresh, color: context.appMuted),
          ),
        ],
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: context.appGoldDeep))
          : RefreshIndicator(
              onRefresh: _load,
              color: context.appGoldDeep,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 30),
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        _error!,
                        style:
                            TextStyle(color: Colors.red.shade600, fontSize: 13),
                      ),
                    ),
                  if (_bookings.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 60),
                      child: Column(
                        children: [
                          Icon(Icons.calendar_today_outlined,
                              size: 54, color: context.appLine),
                          const SizedBox(height: 14),
                          Text(
                            'No bookings yet',
                            style: TextStyle(
                              color: context.appInk,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    ..._bookings.map(_buildBooking),
                ],
              ),
            ),
    );
  }

  Widget _buildBooking(Map<String, dynamic> booking) {
    final title =
        (booking['propertyTitle'] ?? booking['propertyName'] ?? 'Property')
            .toString();
    final customer =
        (booking['customerName'] ?? booking['customerPhone'] ?? 'Client')
            .toString();
    final status = (booking['status'] ?? 'pending').toString();
    final amount = booking['amount'] ?? 0;
    final escrow = booking['escrowAmount'];
    final released = booking['fundsReleased'] == true;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.appPaper,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.appLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.appInk,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: context.appChampagne,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  status,
                  style: TextStyle(color: context.appGoldDeep, fontSize: 10),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '$customer · ${booking['date'] ?? ''}',
            style: TextStyle(color: context.appMuted, fontSize: 12),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                formatUgx(amount),
                style: TextStyle(
                  color: context.appInk,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (escrow != null) ...[
                const SizedBox(width: 12),
                Text(
                  '${released ? 'Released' : 'Escrow'}: ${formatUgx(escrow)}',
                  style: TextStyle(color: context.appGoldDeep, fontSize: 12),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
