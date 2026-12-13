import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:zcanopy/pages/loadIndicator.dart';
import 'package:zcanopy/services/auth_service.dart';
import 'package:zcanopy/services/broker_session.dart';
import 'package:zcanopy/services/gateway_api.dart';
import 'package:zcanopy/utils/currency.dart';
import 'package:zcanopy/utils/phone.dart';
import 'package:zcanopy/utils/theme_extensions.dart';

class SubscriptionPage extends StatefulWidget {
  const SubscriptionPage({super.key});

  @override
  State<SubscriptionPage> createState() => _SubscriptionPageState();
}

class _SubscriptionPageState extends State<SubscriptionPage> {
  final _api = GatewayApi();
  final database = Hive.box('myStore');

  bool _isLoading = true;
  String? _error;

  List<Map<String, dynamic>> _tiers = [];

  String _activeTier = 'prop';
  DateTime? _expiresAt;

  Timer? _countdownTimer;
  Duration _remaining = Duration.zero;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    super.dispose();
  }

  String get _brokerCode =>
      BrokerSession.instance.code ??
      database.get('brokerCode')?.toString() ??
      database.get('userID')?.toString() ??
      '';

  Future<void> _loadData() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });

    if (BrokerSession.instance.needsRefresh &&
        AuthService.instance.isSignedIn) {
      await AuthService.instance.refreshBrokerSession();
    }

    final code = _brokerCode;

    try {
      final results = await Future.wait([
        _api.getSubscriptionPackages(),
        if (code.isNotEmpty)
          _api.getSubscriptionDetails(brokerCode: code)
        else
          Future.value(<String, dynamic>{}),
      ]);

      final packagesRes = results.first;
      final details = results.length > 1 ? results[1] : <String, dynamic>{};

      final tiers = _extractTiers(packagesRes);
      String activeTier = 'prop';
      DateTime? expiresAt;

      if (details['success'] != false && details.isNotEmpty) {
        activeTier =
            (details['subscriptionTier'] ??
                    details['subscription_tier'] ??
                    details['tier'] ??
                    activeTier)
                .toString();
        final rawExpiry =
            details['subscriptionExpiresAt'] ??
            details['subscription_expires_at'];
        if (rawExpiry != null && rawExpiry.toString().isNotEmpty) {
          expiresAt = DateTime.tryParse(rawExpiry.toString());
        }
      }

      if (!mounted) return;
      setState(() {
        _tiers = tiers.isEmpty ? _defaultTiers() : tiers;
        _activeTier = activeTier;
        _expiresAt = expiresAt;
        _isLoading = false;
      });
      _startCountdown();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _tiers = _tiers.isEmpty ? _defaultTiers() : _tiers;
        _isLoading = false;
        _error = 'Could not load your subscription. Pull down to try again.';
      });
      _startCountdown();
    }
  }

  List<Map<String, dynamic>> _extractTiers(Map<String, dynamic> response) {
    final raw = response['tiers'] ?? response['packages'] ?? response['data'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  List<Map<String, dynamic>> _defaultTiers() {
    return [
      {
        'tier': 'prop',
        'name': 'Prop',
        'price': 0,
        'currency': 'UGX',
        'expiryDays': 0,
        'advantages': [
          'Up to 3 properties',
          '15 photos per property',
          '1 video per property',
          '500MB max video size',
        ],
        'limits': {
          'maxProperties': 3,
          'maxPhotosPerProperty': 15,
          'maxVideosPerProperty': 1,
          'maxVideoSizeMB': 500,
        },
      },
      {
        'tier': 'buttress',
        'name': 'Buttress',
        'price': 50000,
        'currency': 'UGX',
        'expiryDays': 30,
        'advantages': [
          'Up to 12 properties',
          '50 photos per property',
          '4 videos per property',
          '4GB max video size',
          'Priority support',
        ],
        'limits': {
          'maxProperties': 12,
          'maxPhotosPerProperty': 50,
          'maxVideosPerProperty': 4,
          'maxVideoSizeMB': 4 * 1024,
        },
      },
      {
        'tier': 'fibrous',
        'name': 'Fibrous',
        'price': 25000,
        'currency': 'UGX',
        'expiryDays': 30,
        'advantages': [
          'Up to 8 properties',
          '25 photos per property',
          '2 videos per property',
          '12GB max video size',
          'Premium support',
          'Advanced analytics',
        ],
        'limits': {
          'maxProperties': 8,
          'maxPhotosPerProperty': 25,
          'maxVideosPerProperty': 2,
          'maxVideoSizeMB': 12 * 1024,
        },
      },
    ];
  }

  void _startCountdown() {
    _updateRemaining();
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _updateRemaining();
    });
  }

  void _updateRemaining() {
    if (_expiresAt == null) return;
    final diff = _expiresAt!.difference(DateTime.now());
    if (mounted) {
      setState(() {
        _remaining = diff.isNegative ? Duration.zero : diff;
      });
    }
  }

  bool get _isExpired =>
      _expiresAt != null && _expiresAt!.isBefore(DateTime.now());

  String _formatCountdown(Duration d) {
    if (_activeTier == 'prop' || _expiresAt == null) return 'No expiry';
    if (d == Duration.zero) return 'Expired';
    final days = d.inDays;
    final hours = d.inHours.remainder(24);
    final minutes = d.inMinutes.remainder(60);
    final seconds = d.inSeconds.remainder(60);
    return '${days}d ${hours}h ${minutes}m ${seconds}s';
  }

  Map<String, dynamic> get _activeTierData {
    return _tiers.firstWhere(
      (t) => t['tier'] == _activeTier,
      orElse: () => _tiers.isNotEmpty
          ? _tiers.first
          : {'tier': 'prop', 'name': 'Prop', 'price': 0, 'currency': 'UGX'},
    );
  }

  String _tierIcon(String tier) {
    switch (tier) {
      case 'buttress':
        return 'assets/buttress-root.svg';
      case 'fibrous':
        return 'assets/fibrous-root.svg';
      case 'prop':
      default:
        return 'assets/prop-root.svg';
    }
  }

  String _tierName(Map<String, dynamic> tier) {
    final name = (tier['name'] ?? tier['tier'] ?? 'Plan').toString();
    if (name.isEmpty) return 'Plan';
    return name[0].toUpperCase() + name.substring(1);
  }

  String _formatPrice(Map<String, dynamic> tier) {
    final price = tier['price'] ?? 0;
    final currency = (tier['currency'] ?? 'UGX').toString();
    final numeric = price is num ? price : num.tryParse(price.toString()) ?? 0;
    if (numeric <= 0) return 'Free';
    return '$currency ${formatThousands(numeric)}';
  }

  String _formatVideoSize(dynamic mb) {
    final value = mb is num ? mb : num.tryParse('$mb') ?? 0;
    if (value >= 1024) return '${(value / 1024).toStringAsFixed(0)}GB max';
    return '${value.round()}MB max';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appIvory,
      appBar: AppBar(
        title: Text(
          'Subscriptions',
          style: TextStyle(
            fontFamily: 'PlayfairDisplay',
            color: context.appInk,
            fontWeight: FontWeight.w600,
          ),
        ),
        centerTitle: false,
        elevation: 0,
        backgroundColor: context.appIvory,
        surfaceTintColor: Colors.transparent,
      ),
      body: _isLoading
          ? Center(child: ZLoadingIndicator(color: context.appGoldDeep))
          : RefreshIndicator(
              onRefresh: _loadData,
              color: context.appGoldDeep,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_error != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 14),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: context.appChampagne,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: context.appLine),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.info_outline,
                              size: 18,
                              color: context.appGoldDeep,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _error!,
                                style: TextStyle(
                                  color: context.appInk,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    _buildActiveTierCard(),
                    const SizedBox(height: 26),
                    Text(
                      'Available plans',
                      style: TextStyle(
                        fontFamily: 'PlayfairDisplay',
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        color: context.appInk,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Upgrade for more listings, media and visibility. Paid plans renew every 30 days.',
                      style: TextStyle(
                        fontSize: 13,
                        color: context.appMuted,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 14),
                    ..._tiers.map(_buildTierCard),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildActiveTierCard() {
    final tier = _activeTierData;
    final isFree = _activeTier == 'prop';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.appNight,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: context.appGold.withOpacity(0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                height: 54,
                width: 54,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: context.appGold.withOpacity(0.16),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: SvgPicture.asset(
                  _tierIcon(_activeTier),
                  colorFilter: ColorFilter.mode(
                    context.appGold,
                    BlendMode.srcIn,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: context.appGold.withOpacity(0.18),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        _isExpired ? 'PLAN EXPIRED' : 'CURRENT PLAN',
                        style: TextStyle(
                          color: context.appGold,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _tierName(tier),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      _formatPrice(tier),
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.72),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.06),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Icon(
                  isFree ? Icons.all_inclusive : Icons.schedule,
                  size: 18,
                  color: context.appGold,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isFree ? 'Free plan' : 'Time remaining',
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.62),
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _formatCountdown(_remaining),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_isExpired && !isFree)
                  FilledButton(
                    onPressed: () => _openPaymentDialog(tier),
                    style: FilledButton.styleFrom(
                      backgroundColor: context.appGold,
                      foregroundColor: context.appNight,
                    ),
                    child: const Text('Renew'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTierCard(Map<String, dynamic> tier) {
    final isActive = tier['tier'] == _activeTier;
    final limits = Map<String, dynamic>.from(tier['limits'] ?? {});
    final advantages = List<dynamic>.from(tier['advantages'] ?? []);
    final expiryDays = tier['expiryDays'];

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.appPaper,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isActive ? context.appGoldDeep : context.appLine,
          width: isActive ? 1.6 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SvgPicture.asset(
                _tierIcon(tier['tier'].toString()),
                height: 38,
                width: 38,
                colorFilter: ColorFilter.mode(
                  context.appGoldDeep,
                  BlendMode.srcIn,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _tierName(tier),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: context.appInk,
                      ),
                    ),
                    Text(
                      _formatPrice(tier),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: context.appGoldDeep,
                      ),
                    ),
                  ],
                ),
              ),
              if (isActive)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: context.appSageSoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'ACTIVE',
                    style: TextStyle(
                      color: context.appSage,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(Icons.schedule, size: 15, color: context.appMuted),
              const SizedBox(width: 6),
              Text(
                expiryDays == null || expiryDays == 0
                    ? 'No expiry'
                    : 'Renews every $expiryDays days',
                style: TextStyle(fontSize: 12, color: context.appMuted),
              ),
            ],
          ),
          if (advantages.isNotEmpty) ...[
            const SizedBox(height: 12),
            Divider(color: context.appLine, height: 1),
            const SizedBox(height: 12),
            ...advantages.map((a) => _buildAdvantageRow(a.toString())),
          ],
          if (limits.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _buildLimitChip(
                  Icons.home_work_outlined,
                  '${limits['maxProperties']} properties',
                ),
                _buildLimitChip(
                  Icons.photo_library_outlined,
                  '${limits['maxPhotosPerProperty']} photos',
                ),
                _buildLimitChip(
                  Icons.videocam_outlined,
                  '${limits['maxVideosPerProperty']} videos',
                ),
                _buildLimitChip(
                  Icons.storage_outlined,
                  _formatVideoSize(limits['maxVideoSizeMB']),
                ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: isActive ? null : () => _openPaymentDialog(tier),
              style: FilledButton.styleFrom(
                backgroundColor: context.appNight,
                foregroundColor: Colors.white,
                disabledBackgroundColor: context.appLine,
                disabledForegroundColor: context.appMuted,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
              child: Text(
                isActive ? 'Current plan' : 'Choose plan',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAdvantageRow(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.check_circle, size: 15, color: context.appSage),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 13, color: context.appInk),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLimitChip(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: context.appChampagne,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: context.appGoldDeep),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: context.appGoldDeep,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openPaymentDialog(Map<String, dynamic> tier) async {
    final code = _brokerCode;
    if (code.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sign in as a broker to change your plan.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    final phoneCtrl = TextEditingController(
      text: normalizeUgandaPhone(BrokerSession.instance.phoneNumber) ??
          BrokerSession.instance.phoneNumber ??
          '',
    );
    final formKey = GlobalKey<FormState>();
    var selectedMethod = 0;
    var submitting = false;
    String? sheetError;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, rebuild) => AnimatedPadding(
          duration: const Duration(milliseconds: 160),
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: context.appPaper,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
              border: Border(top: BorderSide(color: context.appLine)),
            ),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 44,
                          height: 4,
                          decoration: BoxDecoration(
                            color: context.appLine,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          SvgPicture.asset(
                            _tierIcon(tier['tier'].toString()),
                            height: 44,
                            width: 44,
                            colorFilter: ColorFilter.mode(
                              context.appGoldDeep,
                              BlendMode.srcIn,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Upgrade to ${_tierName(tier)}',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: context.appInk,
                                  ),
                                ),
                                Text(
                                  '${_formatPrice(tier)} · charged via Mobile Money',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: context.appGoldDeep,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Payment method',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                          color: context.appInk,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _paymentOption(
                        "MTN Mobile Money",
                        selectedMethod == 0,
                        Colors.yellow.shade700,
                        'assets/mtnSym.png',
                        0,
                        (i) => rebuild(() => selectedMethod = i),
                      ),
                      const SizedBox(height: 8),
                      _paymentOption(
                        "Airtel Money",
                        selectedMethod == 1,
                        Colors.red.shade600,
                        'assets/airtelSym.png',
                        1,
                        (i) => rebuild(() => selectedMethod = i),
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: phoneCtrl,
                        keyboardType: TextInputType.phone,
                        style: TextStyle(color: context.appInk),
                        validator: (value) =>
                            normalizeUgandaPhone(value) == null
                                ? 'Enter a valid number, e.g. 0701234567'
                                : null,
                        onChanged: (value) {
                          final normalized = normalizeUgandaPhone(value);
                          if (normalized != null &&
                              !value.trim().startsWith('+') &&
                              value.trim().length >= 9) {
                            phoneCtrl.value = TextEditingValue(
                              text: normalized,
                              selection: TextSelection.collapsed(
                                offset: normalized.length,
                              ),
                            );
                          }
                        },
                        decoration: InputDecoration(
                          labelText: 'Mobile money number',
                          helperText:
                              'You will get a payment prompt on this line.',
                          filled: true,
                          fillColor: context.appIvory,
                          prefixIcon: Icon(
                            Icons.phone_outlined,
                            color: context.appGoldDeep,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: context.appLine),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: context.appLine),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: context.appGoldDeep),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (sheetError != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.red.shade50,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.red.shade200),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.error_outline,
                                size: 18,
                                color: Colors.red.shade700,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  sheetError!,
                                  style: TextStyle(
                                    color: Colors.red.shade900,
                                    fontSize: 13,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 52,
                        child: FilledButton(
                          onPressed: submitting
                              ? null
                              : () async {
                                  if (!(formKey.currentState?.validate() ??
                                      false)) {
                                    return;
                                  }
                                  rebuild(() => submitting = true);
                                  final outcome = await _subscribeTier(
                                    tier: tier,
                                    method: selectedMethod == 0
                                        ? 'MTN'
                                        : 'AIRTEL',
                                    phoneNumber: normalizeUgandaPhone(
                                      phoneCtrl.text,
                                    )!,
                                  );
                                  if (!sheetContext.mounted) return;
                                  if (outcome.ok) {
                                    Navigator.pop(sheetContext);
                                    return;
                                  }
                                  rebuild(() {
                                    submitting = false;
                                    sheetError = outcome.message;
                                  });
                                },
                          style: FilledButton.styleFrom(
                            backgroundColor: context.appNight,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: submitting
                              ? Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white70,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    const Text(
                                      'Waiting for approval on your phone…',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                )
                              : Text(
                                  'Pay ${_formatPrice(tier)}',
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    phoneCtrl.dispose();
  }
  Future<({bool ok, String message})> _subscribeTier({
    required Map<String, dynamic> tier,
    required String method,
    required String phoneNumber,
  }) async {
    final code = _brokerCode;
    try {
      final response = await _api.subscribeBroker(
        brokerId: code,
        tier: tier['tier'].toString(),
        phoneNumber: phoneNumber,
        paymentMethod: method,
      );
      final success = response['success'] == true;
      final message = (response['message'] ?? 'Payment failed. Try again.')
          .toString();
      if (success && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Payment initiated for ${_tierName(tier)} via $method. '
              'Approve the prompt on $phoneNumber.',
            ),
            backgroundColor: context.appSage,
          ),
        );
        await _loadData();
      }
      return (ok: success, message: message);
    } on ApiException catch (e) {
      return (ok: false, message: e.message);
    } catch (e) {
      return (
        ok: false,
        message: 'Could not reach ZCanopy. Check your connection and retry.',
      );
    }
  }

  Widget _paymentOption(
    String text,
    bool selected,
    Color color,
    String iconPath,
    int index,
    Function(int) onTap,
  ) {
    return GestureDetector(
      onTap: () => onTap(index),
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(
            color: selected ? context.appGoldDeep : context.appLine,
            width: selected ? 1.6 : 1,
          ),
          borderRadius: BorderRadius.circular(14),
          color: selected ? context.appChampagne : context.appIvory,
        ),
        child: ListTile(
          leading: Image.asset(iconPath, width: 22, height: 22),
          title: Text(
            text,
            style: TextStyle(
              fontWeight: FontWeight.w500,
              color: context.appInk,
            ),
          ),
          trailing: selected
              ? Icon(Icons.check_circle, color: context.appGoldDeep)
              : null,
        ),
      ),
    );
  }

}
