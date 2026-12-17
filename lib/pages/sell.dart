import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:location/location.dart' as device_location;
import 'package:video_player/video_player.dart';
import 'package:zcanopy/services/auth_service.dart';
import 'package:zcanopy/services/broker_session.dart';
import 'package:zcanopy/services/gateway_api.dart';
import 'package:zcanopy/pages/subscriptionsPage.dart';
import 'package:zcanopy/utils/auth_gate.dart';
import 'package:zcanopy/utils/currency.dart';
import 'package:zcanopy/utils/property_constants.dart';
import 'package:zcanopy/utils/local_video_controller_io.dart'
    if (dart.library.html) 'package:zcanopy/utils/local_video_controller_web.dart';
import 'package:zcanopy/utils/theme_extensions.dart';

class SellPage extends StatefulWidget {
  const SellPage({super.key});

  @override
  State<SellPage> createState() => _SellPageState();
}

class _SellPageState extends State<SellPage> {
  final GatewayApi _api = GatewayApi();
  final Box _store = Hive.box('myStore');

  bool _loading = true;
  bool _checkedBroker = false;
  bool _busy = false;
  bool _otpSending = false;
  bool _otpSent = false;
  bool _packagesLoaded = false;
  bool _packagesLoading = false;
  List<Map<String, dynamic>> _properties = [];
  Map<String, dynamic> _limits = const {};
  String _tier = 'Prop';
  DateTime? _subscriptionExpiresAt;

  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _emailCodeCtrl = TextEditingController();
  final TextEditingController _phoneCodeCtrl = TextEditingController();
  final TextEditingController _upgradeOtpCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();
  final TextEditingController _brandCtrl = TextEditingController();
  final TextEditingController _areaCtrl = TextEditingController();
  final TextEditingController _registrationCtrl = TextEditingController();
  final TextEditingController _idNumberCtrl = TextEditingController();
  final ImagePicker _picker = ImagePicker();

  int _step = 0;
  String _brokerCode = '';
  String? _error;
  String? _notice;
  bool _showUpgradeOverview = true;
  String _idType = 'National ID';
  String _selectedTier = 'prop';
  List<Map<String, dynamic>> _tiers = const <Map<String, dynamic>>[];
  List<String> _operatingAreas = const <String>[];
  List<XFile> _kycFiles = const <XFile>[];

  bool get _isBroker => BrokerSession.instance.hasBrokerAccount;
  bool get _isCustomerUpgrade => !_isBroker && AuthService.instance.isSignedIn;

  @override
  void initState() {
    super.initState();
    _bootstrapBrokerState();
  }

  Future<void> _bootstrapBrokerState() async {
    final wasBroker = BrokerSession.instance.hasBrokerAccount;
    if (wasBroker) {
      await _loadBrokerData();
      if (BrokerSession.instance.needsRefresh &&
          AuthService.instance.isSignedIn) {
        final refreshed = await AuthService.instance.refreshBrokerSession();
        if (refreshed) await _loadBrokerData();
      }
    } else if (AuthService.instance.isSignedIn) {
      final refreshed = await AuthService.instance.refreshBrokerSession();
      if (!mounted) return;
      if (refreshed) {
        await _loadBrokerData();
      } else {
        _prefillFromCustomer();
      }
    } else {
      _prefillFromCustomer();
    }

    if (!mounted) return;
    setState(() {
      _checkedBroker = true;
      if (!_isBroker) _loading = false;
    });
  }

  void _prefillFromCustomer() {
    if (!_isCustomerUpgrade) return;
    _nameCtrl.text = AuthService.instance.displayName == 'Guest User'
        ? ''
        : AuthService.instance.displayName;
    _emailCtrl.text = AuthService.instance.email ?? '';
    _phoneCtrl.text = AuthService.instance.phoneNumber ?? '';
    _brandCtrl.text = _store.get('businessName')?.toString() ?? '';
  }

  Future<void> _signInToContinue() async {
    if (!await ensureSignedIn(context)) return;
    if (!mounted) return;
    _prefillFromCustomer();
    setState(() {});
  }

  Future<void> _loadBrokerData() async {
    if (!mounted) return;
    setState(() => _loading = true);
    final code =
        BrokerSession.instance.code ??
        _store.get('brokerCode')?.toString() ??
        '';

    try {
      final results = await Future.wait([
        _api.getOwnerProperties(brokerCode: code, page: 1, limit: 50),
        if (code.isNotEmpty)
          _api.getSubscriptionDetails(brokerCode: code)
        else
          Future.value(<String, dynamic>{}),
      ]);

      final propertyResponse = results.first;
      final raw = propertyResponse['properties'] ?? propertyResponse['data'];
      final details = results.length > 1 ? results[1] : <String, dynamic>{};
      final limits = details['limits'];

      if (!mounted) return;
      setState(() {
        _properties = raw is List
            ? raw
                  .whereType<Map>()
                  .map((item) => Map<String, dynamic>.from(item))
                  .toList()
            : <Map<String, dynamic>>[];
        _tier = (details['subscriptionTier'] ?? details['tier'] ?? _tier)
            .toString();
        if (limits is Map) _limits = Map<String, dynamic>.from(limits);
        final rawExpiry =
            details['subscriptionExpiresAt'] ??
            details['subscription_expires_at'];
        _subscriptionExpiresAt = rawExpiry == null
            ? null
            : DateTime.tryParse(rawExpiry.toString());
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appIvory,
      floatingActionButton:
          _checkedBroker && _isBroker && _properties.isNotEmpty
          ? FloatingActionButton(
              onPressed: () => _openEditor(null),
              tooltip: 'Add property',
              backgroundColor: context.appNight,
              foregroundColor: context.appGold,
              child: const Icon(Icons.add),
            )
          : null,
      body: SafeArea(
        child: !_checkedBroker
            ? Center(
                child: CircularProgressIndicator(color: context.appGoldDeep),
              )
            : _isBroker
            ? _buildBrokerDashboard()
            : _buildBecomeBrokerFlow(),
      ),
    );
  }

  Widget _buildBecomeBrokerFlow() {
    if (_showUpgradeOverview) return _buildUpgradeOverview();
    final steps = ['Your details', 'Business areas', 'Verify', 'KYC', 'Plan'];
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Sell on ZCanopy',
            style: TextStyle(
              fontFamily: 'PlayfairDisplay',
              fontSize: 30,
              fontWeight: FontWeight.w600,
              color: context.appInk,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Join as a broker to list properties, manage bookings and get paid securely.',
            style: TextStyle(
              fontSize: 14,
              color: context.appMuted,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 24),
          Row(
            children: List.generate(steps.length, (index) {
              final done = index < _step;
              final active = index == _step;
              return Expanded(
                child: Container(
                  margin: EdgeInsets.only(
                    right: index == steps.length - 1 ? 0 : 6,
                  ),
                  height: 4,
                  decoration: BoxDecoration(
                    color: done || active
                        ? context.appGoldDeep
                        : context.appLine,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 10),
          Text(
            'Step ${_step + 1} of ${steps.length} · ${steps[_step]}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: context.appGoldDeep,
            ),
          ),
          const SizedBox(height: 22),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_step == 0) ..._buildDetailsStep(),
              if (_step == 1) ..._buildAreasStep(),
              if (_step == 2) ..._buildVerifyStep(),
              if (_step == 3) ..._buildKycStep(),
              if (_step == 4) ..._buildPlanStep(),
              if (_error != null) ...[
                const SizedBox(height: 14),
                Text(
                  _error!,
                  style: TextStyle(fontSize: 13, color: Colors.red.shade600),
                ),
              ],
              if (_notice != null) ...[
                const SizedBox(height: 14),
                Text(
                  _notice!,
                  style: TextStyle(fontSize: 13, color: context.appSage),
                ),
              ],
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _busy ? null : _continueOnboarding,
                  style: FilledButton.styleFrom(
                    backgroundColor: context.appNight,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _busy
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          _step == 4
                              ? 'Finish upgrade'
                              : _isCustomerUpgrade && _step == 0
                              ? 'Confirm details'
                              : 'Continue',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Center(
            child: TextButton(
              onPressed: _showBrokerSignIn,
              child: Text(
                'Already a broker? Sign in',
                style: TextStyle(
                  color: context.appGoldDeep,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUpgradeOverview() {
    final signedIn = AuthService.instance.isSignedIn;
    final steps = signedIn
        ? <Map<String, String>>[
            {
              'title': 'Keep your current account',
              'body':
                  'We use your ZCanopy details. No new account and no second sign-in.',
            },
            {
              'title': 'Add broker details',
              'body':
                  'Tell us your business name and the areas where you operate.',
            },
            {
              'title': 'Verify and complete KYC',
              'body':
                  'Confirm your email and phone, then add your verification document.',
            },
            {
              'title': 'Start on the Free tier',
              'body':
                  'You will be placed on Free automatically and can compare other tiers before finishing.',
            },
          ]
        : <Map<String, String>>[
            {
              'title': 'Sign in first',
              'body':
                  'Use your existing ZCanopy account. This keeps your saved homes and bookings in one place.',
            },
            {
              'title': 'Upgrade in place',
              'body':
                  'Your account becomes a broker account. You will not create another account or sign in twice.',
            },
            {
              'title': 'Set up selling',
              'body':
                  'Add your business details, operating areas and verification documents.',
            },
            {
              'title': 'Choose how to grow',
              'body':
                  'Start free, then compare the remaining subscription tiers.',
            },
          ];

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            signedIn ? 'Upgrade to broker' : 'Sell on ZCanopy',
            style: TextStyle(
              fontFamily: 'PlayfairDisplay',
              fontSize: 30,
              fontWeight: FontWeight.w600,
              color: context.appInk,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            signedIn
                ? 'A guided upgrade that keeps your current account, details and activity.'
                : 'Sign in first, then upgrade your account to start listing properties.',
            style: TextStyle(
              fontSize: 14,
              color: context.appMuted,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 24),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'How it works',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: context.appInk,
                ),
              ),
              const SizedBox(height: 16),
              ...List.generate(steps.length, (index) {
                final step = steps[index];
                return Padding(
                  padding: EdgeInsets.only(
                    bottom: index == steps.length - 1 ? 0 : 18,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: context.appChampagne,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Center(
                          child: Text(
                            '${index + 1}',
                            style: TextStyle(
                              color: context.appGoldDeep,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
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
                              step['title'] ?? '',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: context.appInk,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              step['body'] ?? '',
                              style: TextStyle(
                                fontSize: 13,
                                color: context.appMuted,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
          const SizedBox(height: 18),
          if (signedIn)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: context.appChampagne,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.verified_outlined,
                    size: 18,
                    color: context.appGoldDeep,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Upgrading ${AuthService.instance.displayName} without creating a new account.',
                      style: TextStyle(fontSize: 12, color: context.appInk),
                    ),
                  ),
                ],
              ),
            ),
          if (!signedIn)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: context.appChampagne,
                borderRadius: BorderRadius.circular(14),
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
                      'You need to be signed in before the broker upgrade can start.',
                      style: TextStyle(fontSize: 12, color: context.appInk),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 22),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: signedIn
                  ? () {
                      _prefillFromCustomer();
                      setState(() {
                        _showUpgradeOverview = false;
                        _step = 0;
                        _error = null;
                        _notice = null;
                      });
                    }
                  : _signInToContinue,
              style: FilledButton.styleFrom(
                backgroundColor: context.appNight,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Text(
                signedIn ? 'Start broker upgrade' : 'Sign in to continue',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (signedIn)
            Center(
              child: TextButton(
                onPressed: _showBrokerSignIn,
                child: Text(
                  'Already a broker? Sign in',
                  style: TextStyle(
                    color: context.appGoldDeep,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _buildAreasStep() {
    return [
      Text(
        'Where do you operate?',
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: context.appInk,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        'Add the locations you cover. Buyers use these to find your listings.',
        style: TextStyle(fontSize: 13, color: context.appMuted),
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(
            child: _field(
              controller: _areaCtrl,
              label: 'Area or location',
              icon: Icons.place_outlined,
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 56,
            child: FilledButton(
              onPressed: () {
                final value = _areaCtrl.text.trim();
                if (value.isEmpty) return;
                if (!_operatingAreas.contains(value)) {
                  setState(() => _operatingAreas = [..._operatingAreas, value]);
                }
                _areaCtrl.clear();
              },
              style: FilledButton.styleFrom(
                backgroundColor: context.appGoldDeep,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Icon(Icons.add, size: 18),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      if (_operatingAreas.isEmpty)
        Text(
          'Add at least one area to continue.',
          style: TextStyle(fontSize: 12, color: context.appMuted),
        )
      else
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _operatingAreas
              .map(
                (area) => Chip(
                  label: Text(area),
                  backgroundColor: context.appChampagne,
                  onDeleted: () => setState(
                    () => _operatingAreas = _operatingAreas
                        .where((e) => e != area)
                        .toList(),
                  ),
                  deleteIcon: const Icon(Icons.close, size: 15),
                ),
              )
              .toList(),
        ),
      const SizedBox(height: 16),
      _field(
        controller: _registrationCtrl,
        label: 'Business registration number (optional)',
        icon: Icons.numbers_outlined,
      ),
      const SizedBox(height: 12),
      _field(
        controller: _brandCtrl,
        label: 'Business or brand name',
        icon: Icons.business_outlined,
      ),
    ];
  }

  List<Widget> _buildKycStep() {
    return [
      Text(
        'Complete your KYC',
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: context.appInk,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        'This verifies you as a broker before listings go live.',
        style: TextStyle(fontSize: 13, color: context.appMuted),
      ),
      const SizedBox(height: 16),
      DropdownButtonFormField<String>(
        initialValue: _idType,
        decoration: InputDecoration(
          labelText: 'Document type',
          prefixIcon: Icon(Icons.badge_outlined, color: context.appGoldDeep),
          filled: true,
          fillColor: context.appIvory,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        ),
        items: const [
          DropdownMenuItem(value: 'National ID', child: Text('National ID')),
          DropdownMenuItem(value: 'Passport', child: Text('Passport')),
          DropdownMenuItem(
            value: 'Driving licence',
            child: Text('Driving licence'),
          ),
        ],
        onChanged: (value) => setState(() => _idType = value ?? 'National ID'),
      ),
      const SizedBox(height: 12),
      _field(
        controller: _idNumberCtrl,
        label: 'Document number',
        icon: Icons.credit_card_outlined,
      ),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: () async {
          final image = await _picker.pickImage(source: ImageSource.gallery);
          if (image == null) return;
          setState(() => _kycFiles = [..._kycFiles, image]);
        },
        icon: Icon(Icons.upload_file_outlined, color: context.appGoldDeep),
        label: Text(
          'Add document photo',
          style: TextStyle(color: context.appInk),
        ),
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: context.appLine),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(vertical: 14),
        ),
      ),
      if (_kycFiles.isNotEmpty) ...[
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _kycFiles
              .map(
                (file) => Chip(
                  label: Text(file.name, overflow: TextOverflow.ellipsis),
                ),
              )
              .toList(),
        ),
      ],
    ];
  }

  Future<void> _loadPackages() async {
    if (_packagesLoaded || _packagesLoading) return;
    setState(() => _packagesLoading = true);
    try {
      final result = await _api.getSubscriptionPackages();
      final raw = result['tiers'] ?? result['packages'] ?? result['data'];
      final tiers = raw is List
          ? raw
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .toList()
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() {
        _tiers = tiers;
        _packagesLoaded = true;
        if (tiers.isNotEmpty &&
            !tiers.any((tier) => tier['tier']?.toString() == _selectedTier)) {
          _selectedTier = tiers.first['tier']?.toString() ?? 'prop';
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _packagesLoaded = true);
    } finally {
      if (mounted) setState(() => _packagesLoading = false);
    }
  }

  String _planName(Map<String, dynamic> plan) {
    final name = (plan['name'] ?? plan['tier'] ?? '').toString();
    if (name.isEmpty) return 'Plan';
    return name[0].toUpperCase() + name.substring(1);
  }

  String _planPrice(Map<String, dynamic> plan) {
    final price = plan['price'] ?? 0;
    final currency = (plan['currency'] ?? 'UGX').toString();
    final numeric = price is num ? price : num.tryParse(price.toString()) ?? 0;
    if (numeric <= 0) return 'Free';
    return '$currency ${formatThousands(numeric)}';
  }

  List<Widget> _buildPlanStep() {
    final plans = _tiers.isNotEmpty
        ? _tiers
        : <Map<String, dynamic>>[
            {
              'tier': 'prop',
              'name': 'Prop',
              'price': 0,
              'currency': 'UGX',
              'advantages': const [
                'Up to 3 properties',
                '15 photos per property',
                '1 video per property',
              ],
            },
          ];

    return [
      Text(
        'Choose your plan',
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: context.appInk,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        'Your account starts on the free Prop tier. Pick another tier if you want more capacity and visibility.',
        style: TextStyle(fontSize: 13, color: context.appMuted, height: 1.4),
      ),
      const SizedBox(height: 16),
      if (_packagesLoading)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Center(
            child: CircularProgressIndicator(color: context.appGoldDeep),
          ),
        )
      else
        ...plans.map((plan) {
          final tier = (plan['tier'] ?? plan['name'] ?? '').toString();
          final selected = _selectedTier == tier;
          final advantages = plan['advantages'];
          final points = advantages is List
              ? advantages.map((e) => e.toString()).toList()
              : <String>[];
          final expiryDays = plan['expiryDays'];
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: GestureDetector(
              onTap: () => setState(() => _selectedTier = tier),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: selected ? context.appChampagne : context.appIvory,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: selected ? context.appGoldDeep : context.appLine,
                    width: selected ? 1.5 : 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _planName(plan),
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: context.appInk,
                            ),
                          ),
                        ),
                        Text(
                          _planPrice(plan),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: context.appGoldDeep,
                          ),
                        ),
                        if (selected) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.check_circle,
                            size: 18,
                            color: context.appGoldDeep,
                          ),
                        ],
                      ],
                    ),
                    if (expiryDays != null &&
                        (expiryDays is num ? expiryDays > 0 : false)) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Every $expiryDays days',
                        style: TextStyle(fontSize: 11, color: context.appMuted),
                      ),
                    ],
                    if (points.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      ...points
                          .take(4)
                          .map(
                            (point) => Padding(
                              padding: const EdgeInsets.only(bottom: 3),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    Icons.check,
                                    size: 13,
                                    color: context.appSage,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      point,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: context.appMuted,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }),
      const SizedBox(height: 6),
      Text(
        'The free Prop tier activates immediately. Paid tiers start a mobile money payment after your upgrade.',
        style: TextStyle(fontSize: 12, color: context.appMuted),
      ),
    ];
  }

  List<Widget> _buildDetailsStep() {
    return [
      Text(
        'Tell us about you',
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: context.appInk,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        'We will send verification codes to your email and phone.',
        style: TextStyle(fontSize: 13, color: context.appMuted),
      ),
      const SizedBox(height: 18),
      _field(
        controller: _nameCtrl,
        label: 'Full name',
        icon: Icons.person_outline,
      ),
      const SizedBox(height: 12),
      _field(
        controller: _emailCtrl,
        label: 'Email address',
        icon: Icons.email_outlined,
        keyboard: TextInputType.emailAddress,
      ),
      const SizedBox(height: 12),
      _field(
        controller: _phoneCtrl,
        label: 'Phone number',
        icon: Icons.phone_outlined,
        keyboard: TextInputType.phone,
      ),
    ];
  }

  List<Widget> _buildVerifyStep() {
    if (_isCustomerUpgrade) {
      return [
        Text(
          'Verify your contacts',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: context.appInk,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _otpSent
              ? 'Enter the six-digit code sent to ${_emailCtrl.text} and ${_phoneCtrl.text}. The same code works for either.'
              : 'We will send one code to both your email and phone number.',
          style: TextStyle(fontSize: 13, color: context.appMuted, height: 1.4),
        ),
        const SizedBox(height: 18),
        _field(
          controller: _upgradeOtpCtrl,
          label: 'Verification code',
          icon: Icons.verified_user_outlined,
          keyboard: TextInputType.number,
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                _otpSent
                    ? 'Didn\'t get the code? You can request another one.'
                    : 'Send a code to confirm you own this account.',
                style: TextStyle(fontSize: 12, color: context.appMuted),
              ),
            ),
            TextButton(
              onPressed: _otpSending ? null : _sendUpgradeOtp,
              child: _otpSending
                  ? const SizedBox(
                      height: 14,
                      width: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(_otpSent ? 'Resend code' : 'Send code'),
            ),
          ],
        ),
      ];
    }

    return [
      Text(
        'Verify your contacts',
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: context.appInk,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        'Enter the six-digit codes sent to ${_emailCtrl.text} and ${_phoneCtrl.text}.',
        style: TextStyle(fontSize: 13, color: context.appMuted),
      ),
      const SizedBox(height: 18),
      _field(
        controller: _emailCodeCtrl,
        label: 'Email code',
        icon: Icons.mark_email_read_outlined,
        keyboard: TextInputType.number,
      ),
      const SizedBox(height: 12),
      _field(
        controller: _phoneCodeCtrl,
        label: 'Phone code',
        icon: Icons.sms_outlined,
        keyboard: TextInputType.number,
      ),
    ];
  }

  Future<void> _sendUpgradeOtp() async {
    final email = _emailCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    if (!email.contains('@') || phone.length < 9) {
      setState(() => _error = 'Add a valid email and phone number first.');
      return;
    }

    setState(() {
      _otpSending = true;
      _error = null;
      _notice = null;
    });

    try {
      final result = await _api.sendBrokerUpgradeOtp(
        email: email,
        phoneNumber: phone,
      );
      if (result['success'] == false) {
        throw ApiException(
          400,
          result['message']?.toString() ?? 'Could not send code',
        );
      }
      if (!mounted) return;
      setState(() {
        _otpSent = true;
        _notice =
            result['message']?.toString() ??
            'A verification code was sent to your email and phone number.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e is ApiException ? e.message : e.toString());
    } finally {
      if (mounted) setState(() => _otpSending = false);
    }
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    TextInputType? keyboard,
    bool obscure = false,
  }) {
    return TextField(
      controller: controller,
      keyboardType: keyboard,
      obscureText: obscure,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: context.appGoldDeep),
        filled: true,
        fillColor: context.appIvory,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: context.appLine),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: context.appLine),
        ),
      ),
    );
  }

  Future<String> _uploadFile(XFile file) async {
    final contentType = file.mimeType ?? 'application/octet-stream';
    final presigned = await _api.presignUpload(
      filename: file.name,
      contentType: contentType,
      folder: 'properties',
    );
    final uploadUrl = presigned['uploadUrl']?.toString() ?? '';
    final publicUrl = presigned['publicUrl']?.toString() ?? '';
    final key = presigned['key']?.toString() ?? '';
    if (uploadUrl.isEmpty || publicUrl.isEmpty || key.isEmpty) {
      throw ApiException(0, 'Upload service returned an invalid response');
    }
    final bytes = await file.readAsBytes();
    final response = await http
        .put(
          Uri.parse(uploadUrl),
          headers: {'Content-Type': contentType, 'x-amz-acl': 'public-read'},
          body: bytes,
        )
        .timeout(const Duration(seconds: 60));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, 'Upload failed');
    }
    await _api.makeUploadPublic(key: key);
    return publicUrl;
  }

  Future<void> _continueOnboarding() async {
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });

    try {
      if (_step == 0) {
        if (_nameCtrl.text.trim().isEmpty ||
            !_emailCtrl.text.contains('@') ||
            _phoneCtrl.text.trim().length < 9) {
          throw 'Add your name, a valid email and phone number.';
        }
        if (_isCustomerUpgrade) {
          if (!mounted) return;
          setState(() {
            _step = 1;
            _notice = 'Details confirmed. No new account was created.';
          });
          return;
        }
        await _api.registerBroker(
          fullName: _nameCtrl.text,
          email: _emailCtrl.text,
          phoneNumber: _phoneCtrl.text,
        );
        if (!mounted) return;
        setState(() {
          _step = 1;
          _notice = 'Verification codes sent.';
        });
        return;
      }

      if (_step == 1) {
        if (_isCustomerUpgrade) {
          if (_operatingAreas.isEmpty || _brandCtrl.text.trim().isEmpty) {
            throw 'Add at least one operating area and your business name.';
          }
          if (!mounted) return;
          setState(() {
            _step = 2;
            _notice = null;
          });
          await _sendUpgradeOtp();
          return;
        }
        if (_operatingAreas.isEmpty || _brandCtrl.text.trim().isEmpty) {
          throw 'Add at least one area and a business name.';
        }
        setState(() => _step = 2);
        return;
      }

      if (_step == 2) {
        if (_isCustomerUpgrade) {
          final otp = _upgradeOtpCtrl.text.trim();
          if (otp.length != 6) {
            throw 'Enter the six-digit verification code.';
          }
          final result = await _api.verifyBrokerUpgradeOtp(
            email: _emailCtrl.text,
            phoneNumber: _phoneCtrl.text,
            otp: otp,
          );
          if (result['success'] == false) {
            throw result['message']?.toString() ?? 'Invalid verification code';
          }
          if (!mounted) return;
          setState(() {
            _step = 3;
            _notice = 'Contacts confirmed. Add your KYC details.';
          });
          return;
        }
        if (_emailCodeCtrl.text.trim().length < 4 ||
            _phoneCodeCtrl.text.trim().length < 4) {
          throw 'Enter both verification codes.';
        }
        final result = await _api.verifyBrokerOtp(
          email: _emailCtrl.text,
          phoneNumber: _phoneCtrl.text,
          emailCode: _emailCodeCtrl.text,
          phoneCode: _phoneCodeCtrl.text,
        );
        final code = (result['brokerCode'] ?? result['code'])?.toString() ?? '';
        if (code.isEmpty) throw 'We could not verify your codes. Try again.';
        if (!mounted) return;
        setState(() {
          _brokerCode = code;
          _step = 3;
          _notice = 'Verified. Add your KYC details.';
        });
        return;
      }

      if (_step == 3) {
        if (_idNumberCtrl.text.trim().length < 5 || _kycFiles.isEmpty) {
          throw 'Add your document number and at least one document photo.';
        }
        if (!mounted) return;
        setState(() {
          _step = 4;
          _notice = 'KYC details ready. Review your plan.';
        });
        await _loadPackages();
        return;
      }

      if (_isCustomerUpgrade) {
        final idFrontUrl = _kycFiles.isNotEmpty
            ? await _uploadFile(_kycFiles.first)
            : null;
        final idBackUrl = _kycFiles.length > 1
            ? await _uploadFile(_kycFiles[1])
            : null;
        final result = await AuthService.instance.upgradeToBroker(
          fullName: _nameCtrl.text.trim(),
          email: _emailCtrl.text.trim(),
          phoneNumber: _phoneCtrl.text.trim(),
          brokerBrandName: _brandCtrl.text.trim(),
          idFrontUrl: idFrontUrl,
          idBackUrl: idBackUrl,
          legalName: _registrationCtrl.text.trim(),
          idNumber: _idNumberCtrl.text.trim(),
          otp: _upgradeOtpCtrl.text.trim(),
        );
        await BrokerSession.instance.applySetup(
          result,
          phoneNumber: _phoneCtrl.text.trim(),
        );

        final brokerCode = (result['brokerCode'] ?? '').toString();
        var message = 'Broker account created. Listing tools are now unlocked.';
        if (_selectedTier.isNotEmpty &&
            _selectedTier != 'prop' &&
            brokerCode.isNotEmpty) {
          try {
            final subscription = await _api.subscribeBroker(
              brokerId: brokerCode,
              tier: _selectedTier,
              phoneNumber: _phoneCtrl.text.trim(),
            );
            if (subscription['success'] == false) {
              message =
                  'Broker account created, but the ${_planName({'tier': _selectedTier})} plan could not be activated: ${subscription['message'] ?? 'payment failed'}.';
            } else {
              message =
                  'Broker account created and the ${_planName({'tier': _selectedTier})} plan is being activated.';
            }
          } catch (e) {
            message =
                'Broker account created. The selected plan could not be activated: $e';
          }
        }

        if (mounted) await _loadBrokerData();
        if (!mounted) return;
        setState(() {
          _brokerCode = brokerCode;
          _notice = message;
        });
        return;
      }

      if (_brandCtrl.text.trim().isEmpty || _passwordCtrl.text.length < 6) {
        throw 'Add a brand name and a password of at least 6 characters.';
      }
      final setup = await _api.setupBroker(
        brokerCode: _brokerCode,
        password: _passwordCtrl.text,
        brokerBrandName: _brandCtrl.text,
      );
      await BrokerSession.instance.applySetup(
        setup,
        phoneNumber: _phoneCtrl.text.trim(),
      );

      final login = await _api.loginBroker(
        email: _emailCtrl.text,
        password: _passwordCtrl.text,
      );
      final token = (login['accessToken'] ?? login['token'])?.toString() ?? '';
      if (token.isEmpty) {
        if (!mounted) return;
        setState(() {
          _error = 'Account created. Sign in with your email and password.';
          _notice = null;
        });
        return;
      }
      await BrokerSession.instance.applyLogin(
        login,
        email: _emailCtrl.text.trim(),
        phoneNumber: _phoneCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {});
      await _loadBrokerData();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e is ApiException ? e.message : e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showBrokerSignIn() async {
    final emailCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    String? error;
    bool busy = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: context.appPaper,
              title: Text(
                'Broker sign in',
                style: TextStyle(color: context.appInk),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: emailCtrl,
                    decoration: const InputDecoration(labelText: 'Email'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passwordCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Password'),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(error!, style: TextStyle(color: Colors.red.shade600)),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          setDialogState(() {
                            busy = true;
                            error = null;
                          });
                          try {
                            final result = await _api.loginBroker(
                              email: emailCtrl.text,
                              password: passwordCtrl.text,
                            );
                            final token =
                                (result['accessToken'] ?? result['token'])
                                    ?.toString() ??
                                '';
                            if (token.isEmpty) {
                              throw 'Sign in failed. Check your details.';
                            }
                            await BrokerSession.instance.applyLogin(
                              result,
                              email: emailCtrl.text.trim(),
                            );
                            if (!mounted) return;
                            Navigator.pop(dialogContext);
                            setState(() {});
                            await _loadBrokerData();
                          } catch (e) {
                            setDialogState(() {
                              error = e is ApiException
                                  ? e.message
                                  : e.toString();
                              busy = false;
                            });
                          }
                        },
                  child: busy
                      ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Sign in'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  String get _tierName {
    if (_tier.trim().isEmpty) return 'Prop';
    final value = _tier.trim();
    return value[0].toUpperCase() + value.substring(1);
  }

  String get _planSummary {
    final maxProperties = _limits['maxProperties'];
    final maxPhotos = _limits['maxPhotosPerProperty'];
    final maxVideos = _limits['maxVideosPerProperty'];
    final parts = <String>[];
    if (maxProperties != null) {
      parts.add('Up to $maxProperties properties');
    }
    if (maxPhotos != null) {
      parts.add('$maxPhotos photos each');
    }
    if (maxVideos != null) {
      parts.add(
        '$maxVideos video${maxVideos.toString() == '1' ? '' : 's'} each',
      );
    }
    return parts.join(' · ');
  }

  bool get _subscriptionExpired {
    final expiry = _subscriptionExpiresAt;
    return expiry != null && expiry.isBefore(DateTime.now());
  }

  bool get _subscriptionExpiringSoon {
    final expiry = _subscriptionExpiresAt;
    if (expiry == null) return false;
    final remaining = expiry.difference(DateTime.now());
    return !remaining.isNegative && remaining <= const Duration(days: 7);
  }

  bool get _propertyLimitReached {
    final maxProperties = _limits['maxProperties'];
    if (maxProperties is! num) return false;
    return _properties.length >= maxProperties;
  }

  bool get _propertyLimitClose {
    final maxProperties = _limits['maxProperties'];
    if (maxProperties is! num || maxProperties <= 1) return false;
    return (_properties.length - maxProperties).abs() <= 1 &&
        _properties.length < maxProperties;
  }

  bool get _showSubscriptionItem =>
      _subscriptionExpired ||
      _subscriptionExpiringSoon ||
      _propertyLimitReached ||
      _propertyLimitClose;

  Future<void> _openSubscriptions() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const SubscriptionPage()));
    if (mounted) await _loadBrokerData();
  }

  Widget _buildBrokerDashboard() {
    final maxProperties = _limits['maxProperties'];
    return RefreshIndicator(
      onRefresh: _loadBrokerData,
      color: context.appGoldDeep,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Sell with ZCanopy',
                style: TextStyle(
                  fontFamily: 'PlayfairDisplay',
                  fontSize: 28,
                  fontWeight: FontWeight.w600,
                  color: context.appInk,
                ),
              ),
              Text(
                BrokerSession.instance.displayName,
                style: TextStyle(fontSize: 13, color: context.appMuted),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (_showSubscriptionItem) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'CURRENT PLAN',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.1,
                          color: context.appGoldDeep,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$_tierName plan',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: context.appInk,
                        ),
                      ),
                      if (_planSummary.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          _planSummary,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.35,
                            color: context.appMuted,
                          ),
                        ),
                      ],
                      const SizedBox(height: 6),
                      Text(
                        _subscriptionExpired
                            ? 'Your plan has expired.'
                            : '${_properties.length}${maxProperties == null ? '' : ' / $maxProperties'} properties listed',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _subscriptionExpired
                              ? Colors.red.shade600
                              : context.appMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: _openSubscriptions,
                  style: FilledButton.styleFrom(
                    backgroundColor: context.appNight,
                    foregroundColor: context.appGold,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.workspace_premium_outlined, size: 18),
                  label: const Text('Upgrade'),
                ),
              ],
            ),
            const SizedBox(height: 22),
          ],
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 60),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_properties.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 60),
              child: Column(
                children: [
                  Icon(
                    Icons.apartment_outlined,
                    size: 58,
                    color: context.appLine,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'No properties yet',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: context.appInk,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Add your first listing to start receiving bookings.',
                    style: TextStyle(fontSize: 13, color: context.appMuted),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 18),
                  OutlinedButton.icon(
                    onPressed: () => _openEditor(null),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: context.appNight,
                      side: BorderSide(color: context.appLine),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 13,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(Icons.add_home_work_outlined, size: 18),
                    label: const Text('Add your first property'),
                  ),
                ],
              ),
            )
          else
            ..._properties.map(_buildPropertyCard),
        ],
      ),
    );
  }

  Widget _buildPropertyCard(Map<String, dynamic> property) {
    final image = _firstImage(property);
    final title = (property['title'] ?? property['name'] ?? 'Untitled property')
        .toString();
    final location = (property['location'] ?? property['subCounty'] ?? '')
        .toString();
    final price = property['price'] ?? property['amount'] ?? 0;
    final available = property['isAvailable'] != false;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: context.appPaper,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.appLine),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: image.isNotEmpty
                  ? Image.network(
                      image,
                      width: 78,
                      height: 78,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        width: 78,
                        height: 78,
                        color: context.appChampagne,
                        child: Icon(
                          Icons.home_outlined,
                          color: context.appGoldDeep,
                        ),
                      ),
                    )
                  : Container(
                      width: 78,
                      height: 78,
                      color: context.appChampagne,
                      child: Icon(
                        Icons.home_outlined,
                        color: context.appGoldDeep,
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
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: context.appInk,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    location.isEmpty ? 'Location not set' : location,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: context.appMuted),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    formatUgx(price),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: context.appGoldDeep,
                    ),
                  ),
                ],
              ),
            ),
            Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: available
                        ? context.appSageSoft
                        : context.appChampagne,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    available ? 'Live' : 'Hidden',
                    style: TextStyle(
                      fontSize: 10,
                      color: available ? context.appSage : context.appGoldDeep,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: Icon(
                        Icons.edit_outlined,
                        size: 18,
                        color: context.appMuted,
                      ),
                      onPressed: () => _openEditor(property),
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.delete_outline,
                        size: 18,
                        color: Colors.red.shade500,
                      ),
                      onPressed: () => _confirmDelete(property),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _firstImage(Map<String, dynamic> property) {
    final images = _stringList(
      property['imageUrl'] ??
          property['images'] ??
          property['mainImage'] ??
          property['image'],
    );
    return images.isEmpty ? '' : images.first;
  }

  List<String> _stringList(dynamic value) {
    if (value is List) {
      return value
          .map((item) => item?.toString() ?? '')
          .where((item) => item.isNotEmpty)
          .toList();
    }
    final text = value?.toString() ?? '';
    return text.isEmpty ? <String>[] : <String>[text];
  }

  Future<void> _openEditor(Map<String, dynamic>? property) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PropertyEditorPage(
          property: property,
          brokerCode:
              BrokerSession.instance.code ??
              _store.get('brokerCode')?.toString() ??
              '',
          limits: _limits,
        ),
      ),
    );
    if (changed == true) await _loadBrokerData();
  }

  Future<void> _confirmDelete(Map<String, dynamic> property) async {
    final id = (property['id'] ?? property['propertyId'])?.toString() ?? '';
    if (id.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: context.appPaper,
        title: Text(
          'Delete property?',
          style: TextStyle(color: context.appInk),
        ),
        content: Text(
          'This listing will be removed from ZCanopy.',
          style: TextStyle(color: context.appMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await _api.deleteProperty(propertyId: id);
      if (!mounted) return;
      setState(() {
        _properties.removeWhere(
          (item) => (item['id'] ?? item['propertyId'])?.toString() == id,
        );
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is ApiException ? e.message : 'Could not delete property',
          ),
        ),
      );
    }
  }
}

class PropertyEditorPage extends StatefulWidget {
  const PropertyEditorPage({
    super.key,
    required this.property,
    required this.brokerCode,
    required this.limits,
  });

  final Map<String, dynamic>? property;
  final String brokerCode;
  final Map<String, dynamic> limits;

  @override
  State<PropertyEditorPage> createState() => _PropertyEditorPageState();
}

class _PropertyEditorPageState extends State<PropertyEditorPage> {
  final GatewayApi _api = GatewayApi();
  final ImagePicker _picker = ImagePicker();
  final PageController _pageController = PageController();
  final List<GlobalKey<FormState>> _formKeys = List.generate(
    6,
    (_) => GlobalKey<FormState>(),
  );

  static const int _stepCount = 6;
  static const List<String> _stepLabels = [
    'Type & purpose',
    'Photos & video',
    'Details',
    'Pricing',
    'Location',
    'Review',
  ];
  static const List<IconData> _stepIcons = [
    Icons.home_work_outlined,
    Icons.photo_library_outlined,
    Icons.tune_outlined,
    Icons.payments_outlined,
    Icons.location_on_outlined,
    Icons.fact_check_outlined,
  ];

  int _step = 0;

  late final TextEditingController _titleCtrl;
  late final TextEditingController _descriptionCtrl;
  late final TextEditingController _locationCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _feeCtrl;
  late final TextEditingController _bedroomsCtrl;
  late final TextEditingController _bathroomsCtrl;
  late final TextEditingController _measurementCtrl;
  late final TextEditingController _areaSqmCtrl;

  static final List<String> _types = List<String>.from(zcanopyPropertyTypes);

  String _propertyType = 'Bungalow';
  String _listingKind = 'rent';
  List<String> _imageUrls = [];
  List<String> _videoUrls = [];
  final Map<String, Uint8List> _localImages = {};
  final Map<String, XFile> _localFiles = {};
  int _localMediaSeq = 0;
  double _lat = 0;
  double _lng = 0;
  bool _isAvailable = true;
  bool _busy = false;
  bool _uploading = false;
  String? _error;

  bool get _isEditing => widget.property != null;

  int get _maxPhotos {
    final raw = widget.limits['maxPhotosPerProperty'];
    final value = int.tryParse(raw?.toString() ?? '');
    return value != null && value > 0 ? value : 15;
  }

  int get _maxVideos {
    final raw = widget.limits['maxVideosPerProperty'];
    final value = int.tryParse(raw?.toString() ?? '');
    return value != null && value > 0 ? value : 1;
  }

  int get _maxVideoSizeMb {
    final raw = widget.limits['maxVideoSizeMB'];
    final value = int.tryParse(raw?.toString() ?? '');
    return value != null && value > 0 ? value : 500;
  }

  int? get _maxProperties {
    final raw = widget.limits['maxProperties'];
    final value = int.tryParse(raw?.toString() ?? '');
    return value != null && value > 0 ? value : null;
  }

  @override
  void initState() {
    super.initState();
    final property = widget.property ?? const <String, dynamic>{};
    _titleCtrl = TextEditingController(
      text: (property['title'] ?? property['name'] ?? '').toString(),
    );
    _descriptionCtrl = TextEditingController(
      text: (property['description'] ?? '').toString(),
    );
    _locationCtrl = TextEditingController(
      text: (property['location'] ?? '').toString(),
    );
    _priceCtrl = TextEditingController(
      text: (property['price'] ?? property['amount'] ?? '').toString(),
    );
    _feeCtrl = TextEditingController(
      text: (property['brokerBookingFee'] ?? '').toString(),
    );
    _bedroomsCtrl = TextEditingController(
      text: property['bedrooms']?.toString() ?? '',
    );
    _bathroomsCtrl = TextEditingController(
      text: property['bathrooms']?.toString() ?? '',
    );
    _measurementCtrl = TextEditingController(
      text: (property['measurement'] ?? '').toString(),
    );
    _areaSqmCtrl = TextEditingController(
      text: property['areaSqm']?.toString() ?? '',
    );
    final rawListingKind =
        (property['listingKind'] ?? property['operation'])
            ?.toString()
            .toLowerCase() ??
        'rent';
    _listingKind = rawListingKind == 'sale' ? 'sale' : 'rent';
    _propertyType = _types.contains(property['propertyType'])
        ? property['propertyType'].toString()
        : 'Bungalow';
    _imageUrls = _stringList(
      property['imageUrl'] ??
          property['images'] ??
          property['mainImage'] ??
          property['image'],
    );
    _videoUrls = _stringList(
      property['videoUrl'] ?? property['videos'] ?? property['video'],
    );
    _lat = _toDouble(property['lat'] ?? property['latitude']) ?? 0;
    _lng = _toDouble(property['lng'] ?? property['longitude']) ?? 0;
    _isAvailable = property['isAvailable'] != false;
  }

  Future<void> _getCurrentCoordinates() async {
    try {
      final service = device_location.Location();
      var permission = await service.hasPermission();
      if (permission == device_location.PermissionStatus.denied) {
        permission = await service.requestPermission();
      }
      if (permission != device_location.PermissionStatus.granted) {
        if (!mounted) return;
        setState(() => _error = 'Location permission denied. You can still pick a spot on the map.');
        return;
      }
      final position = await service.getLocation();
      if (position.latitude == null || position.longitude == null) {
        if (!mounted) return;
        setState(() => _error = 'Could not read your location. Try picking a spot on the map.');
        return;
      }
      if (!mounted) return;
      setState(() {
        _lat = position.latitude!;
        _lng = position.longitude!;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Could not read your location. Try picking a spot on the map.');
    }
  }

  Future<void> _pickOnMap() async {
    final picked = await Navigator.of(context).push<LatLng>(
      MaterialPageRoute(
        builder: (_) => MapPickerPage(
          initialLat: _lat,
          initialLng: _lng,
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _lat = picked.latitude;
      _lng = picked.longitude;
      _error = null;
    });
  }

  void _clearMapLocation() {
    setState(() {
      _lat = 0;
      _lng = 0;
    });
  }

  double? _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }

  List<String> _stringList(dynamic value) {
    if (value is List) {
      return value
          .map((item) => item?.toString() ?? '')
          .where((item) => item.isNotEmpty)
          .toList();
    }
    final text = value?.toString() ?? '';
    return text.isEmpty ? <String>[] : <String>[text];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appIvory,
      appBar: AppBar(
        backgroundColor: context.appIvory,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          tooltip: _step == 0 ? 'Close' : 'Back',
          onPressed: _busy ? null : _back,
          icon: Icon(_step == 0 ? Icons.close : Icons.arrow_back),
        ),
        title: Text(
          _isEditing ? 'Edit property' : 'Add property',
          style: TextStyle(color: context.appInk, fontWeight: FontWeight.w700),
        ),
      ),
      body: Column(
        children: [
          _buildProgress(),
          Expanded(
            child: PageView(
              controller: _pageController,
              physics: const NeverScrollableScrollPhysics(),
              onPageChanged: (index) {
                if (index != _step) setState(() => _step = index);
              },
              children: [
                _buildTypePage(),
                _buildMediaPage(),
                _buildDetailsPage(),
                _buildPricingPage(),
                _buildLocationPage(),
                _buildReviewPage(),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: _buildBottomBar(),
    );
  }

  void _back() {
    if (_step == 0) {
      Navigator.pop(context);
      return;
    }
    _goToStep(_step - 1);
  }

  void _goToStep(int step, {String? error}) {
    if (step < 0 || step >= _stepCount) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _step = step;
      _error = error;
    });
    _pageController.animateToPage(
      step,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  void _next() {
    FocusScope.of(context).unfocus();
    if (!_validateStep(_step)) return;
    _goToStep(_step + 1);
  }

  bool _validateStep(int step) {
    final formValid = _formKeys[step].currentState?.validate() ?? true;
    if (!formValid) {
      setState(() => _error = 'Check the highlighted fields to continue.');
      return false;
    }
    final message = _validationError(step);
    if (message != null) {
      setState(() => _error = message);
      return false;
    }
    return true;
  }

  num? _number(TextEditingController controller) {
    return num.tryParse(controller.text.trim().replaceAll(',', ''));
  }

  String _moneyLabel(TextEditingController controller) {
    final value = _number(controller);
    if (value == null || value < 0) return 'UGX —';
    return 'UGX ${formatThousands(value)}';
  }

  String? _validationError(int step) {
    switch (step) {
      case 0:
        if (_titleCtrl.text.trim().isEmpty) {
          return 'Give your listing a title.';
        }
        return null;
      case 1:
        if (_imageUrls.isEmpty) {
          return 'Add at least one photo of the property.';
        }
        if (_imageUrls.length > _maxPhotos) {
          return 'Remove photos so you have at most $_maxPhotos on your plan.';
        }
        if (_videoUrls.isEmpty) {
          return 'Add a video tour before continuing.';
        }
        if (_videoUrls.length > _maxVideos) {
          return 'Remove videos so you have at most $_maxVideos on your plan.';
        }
        return null;
      case 2:
        if (_descriptionCtrl.text.trim().isEmpty) {
          return 'Add a short description of the property.';
        }
        return null;
      case 3:
        final price = _number(_priceCtrl);
        if (price == null || price <= 0) {
          return 'Enter a price greater than zero.';
        }
        final feeRaw = _feeCtrl.text.trim();
        final fee = _number(_feeCtrl);
        if (feeRaw.isEmpty || fee == null || fee < 0) {
          return 'Enter the tour booking fee. Use 0 if it is free.';
        }
        return null;
      case 4:
        if (_locationCtrl.text.trim().isEmpty) {
          return 'Add the property location.';
        }
        return null;
      default:
        return null;
    }
  }

  int? _firstInvalidStep() {
    for (var step = 0; step < _stepCount - 1; step++) {
      if (_validationError(step) != null) return step;
    }
    return null;
  }

  Widget _buildProgress() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Step ${_step + 1} of $_stepCount',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: context.appMuted,
                ),
              ),
              const Spacer(),
              Text(
                _stepLabels[_step],
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: context.appGoldDeep,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: List.generate(_stepCount, (index) {
              final complete = index < _step;
              final active = index == _step;
              return Expanded(
                child: Container(
                  height: 6,
                  margin: EdgeInsets.only(
                    right: index == _stepCount - 1 ? 0 : 6,
                  ),
                  decoration: BoxDecoration(
                    color: complete
                        ? context.appSage
                        : active
                        ? context.appGoldDeep
                        : context.appLine,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar() {
    final isLast = _step == _stepCount - 1;
    final busy = _busy || _uploading;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        decoration: BoxDecoration(
          color: context.appPaper,
          border: Border(top: BorderSide(color: context.appLine)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_error != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: Colors.red.withOpacity(0.07),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.red.withOpacity(0.18)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 17,
                      color: Colors.red.shade600,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _error!,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.35,
                          color: Colors.red.shade700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy ? null : _back,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                      foregroundColor: context.appInk,
                      side: BorderSide(color: context.appLine),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(_step == 0 ? 'Cancel' : 'Back'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    onPressed: busy ? null : (isLast ? _save : _next),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                      backgroundColor: context.appNight,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: busy
                        ? const SizedBox(
                            height: 17,
                            width: 17,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            isLast
                                ? Icons.check_circle_outline
                                : Icons.arrow_forward_rounded,
                            size: 18,
                          ),
                    label: Text(
                      _uploading
                          ? (_busy ? 'Uploading…' : 'Preparing…')
                          : _busy
                          ? 'Saving…'
                          : isLast
                          ? (_isEditing ? 'Save changes' : 'Publish property')
                          : 'Continue',
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _stepPage({
    required int step,
    required IconData icon,
    required List<InlineSpan> sentence,
    required List<Widget> children,
  }) {
    return Form(
      key: _formKeys[step],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 20),
        children: [
          _promptCard(icon: icon, spans: sentence),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }

  Widget _promptCard({
    required IconData icon,
    required List<InlineSpan> spans,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.appChampagne,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.appGoldDeep.withOpacity(0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: context.appGoldDeep),
              const SizedBox(width: 8),
              Text(
                'Build your listing',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.2,
                  color: context.appGoldDeep,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text.rich(
            TextSpan(
              style: TextStyle(
                fontSize: 18,
                height: 1.45,
                fontWeight: FontWeight.w500,
                color: context.appInk,
              ),
              children: spans,
            ),
          ),
        ],
      ),
    );
  }

  InlineSpan _sentence(String text) => TextSpan(text: text);

  InlineSpan _sentenceValue(String text) => TextSpan(
    text: text,
    style: TextStyle(fontWeight: FontWeight.w800, color: context.appGoldDeep),
  );

  TextStyle get _labelStyle => TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w700,
    color: context.appInk,
  );

  TextStyle get _helperStyle =>
      TextStyle(fontSize: 11, height: 1.35, color: context.appMuted);

  Widget _buildTypePage() {
    return _stepPage(
      step: 0,
      icon: _stepIcons[0],
      sentence: [
        _sentence('My property is a '),
        _sentenceValue(_propertyType.toLowerCase()),
        _sentence(' and it is '),
        _sentenceValue(_listingKind == 'sale' ? 'for sale' : 'for rent'),
        _sentence('.'),
      ],
      children: [
        DropdownButtonFormField<String>(
          initialValue: _propertyType,
          isExpanded: true,
          decoration: _dropdownDecoration(
            'Property type',
            Icons.category_outlined,
            helperText: 'Choose the closest match for your property.',
          ),
          items: _types
              .map((type) => DropdownMenuItem(value: type, child: Text(type)))
              .toList(),
          onChanged: (value) {
            if (value != null) setState(() => _propertyType = value);
          },
        ),
        const SizedBox(height: 20),
        Text('Listing type', style: _labelStyle),
        const SizedBox(height: 8),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _listingOption(
                  value: 'rent',
                  title: 'For rent',
                  subtitle: 'Earn monthly income',
                  icon: Icons.key_outlined,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _listingOption(
                  value: 'sale',
                  title: 'For sale',
                  subtitle: 'Sell the property',
                  icon: Icons.sell_outlined,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        _input(
          _titleCtrl,
          'Property title',
          Icons.title,
          helperText: 'A short name buyers will recognize.',
          onChanged: (_) => setState(() {}),
        ),
      ],
    );
  }

  Widget _listingOption({
    required String value,
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    final selected = _listingKind == value;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => setState(() => _listingKind = value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? context.appChampagne : context.appIvory,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? context.appGoldDeep : context.appLine,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: selected ? context.appGoldDeep : context.appMuted,
                ),
                const Spacer(),
                if (selected)
                  Icon(
                    Icons.check_circle_rounded,
                    size: 18,
                    color: context.appGoldDeep,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(title, style: _labelStyle),
            const SizedBox(height: 3),
            Text(subtitle, style: _helperStyle),
          ],
        ),
      ),
    );
  }

  Widget _buildMediaPage() {
    return _stepPage(
      step: 1,
      icon: _stepIcons[1],
      sentence: [
        _sentence('These are some of the images and the video tour for my '),
        _sentenceValue(_propertyType.toLowerCase()),
        _sentence('.'),
      ],
      children: [
        Row(
          children: [
            Expanded(child: Text('Photos', style: _labelStyle)),
            Text(
              '${_imageUrls.length}/$_maxPhotos',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: context.appGoldDeep,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text('The first photo becomes the cover image.', style: _helperStyle),
        const SizedBox(height: 10),
        _mediaButton(
          label: _imageUrls.isEmpty ? 'Add photos' : 'Add more photos',
          icon: Icons.add_photo_alternate_outlined,
          enabled: !_uploading && _imageUrls.length < _maxPhotos,
          onPressed: _pickImages,
        ),
        if (_imageUrls.isNotEmpty) ...[
          const SizedBox(height: 12),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
            ),
            itemCount: _imageUrls.length,
            itemBuilder: (context, index) {
              final url = _imageUrls[index];
              return _mediaThumbnail(
                url: url,
                isCover: index == 0,
                onTap: () => _openImagePreview(url),
                onRemove: () => setState(() {
                  final removed = _imageUrls.removeAt(index);
                  _localImages.remove(removed);
                  _localFiles.remove(removed);
                }),
              );
            },
          ),
        ],
        const SizedBox(height: 20),
        Divider(color: context.appLine),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(child: Text('Video tour', style: _labelStyle)),
            Text(
              '${_videoUrls.length}/$_maxVideos',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: context.appGoldDeep,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text('Max ${_maxVideoSizeMb}MB for each video.', style: _helperStyle),
        const SizedBox(height: 10),
        _mediaButton(
          label: _videoUrls.isEmpty ? 'Add video tour' : 'Add video',
          icon: Icons.video_call_outlined,
          enabled: !_uploading && _videoUrls.length < _maxVideos,
          onPressed: _pickVideo,
        ),
        if (_videoUrls.isNotEmpty) ...[
          const SizedBox(height: 12),
          ..._videoUrls.asMap().entries.map(
            (entry) => _videoPreviewCard(
              entry.value,
              entry.key,
              () => _openVideoPreview(entry.value),
              () => setState(() {
                final removed = _videoUrls.removeAt(entry.key);
                _localFiles.remove(removed);
              }),
            ),
          ),
        ],
        const SizedBox(height: 10),
        _infoNote(
          Icons.info_outline,
          'A video tour is required so buyers can preview the property before booking.',
        ),
      ],
    );
  }

  Widget _buildDetailsPage() {
    final beds = _bedroomsCtrl.text.trim();
    final baths = _bathroomsCtrl.text.trim();
    final measurement = _measurementCtrl.text.trim();
    final area = _areaSqmCtrl.text.trim();
    return _stepPage(
      step: 2,
      icon: _stepIcons[2],
      sentence: [
        _sentence('It has '),
        _sentenceValue(beds.isEmpty ? '…' : beds),
        _sentence(' bedrooms, '),
        _sentenceValue(baths.isEmpty ? '…' : baths),
        _sentence(' bathrooms, measures '),
        _sentenceValue(measurement.isEmpty ? '…' : measurement),
        _sentence(', and covers '),
        _sentenceValue(area.isEmpty ? '…' : '$area sqm'),
        _sentence('.'),
      ],
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _counterInput(
                  _bedroomsCtrl,
                  'Bedrooms',
                  Icons.bed_outlined,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _counterInput(
                  _bathroomsCtrl,
                  'Bathrooms',
                  Icons.bathtub_outlined,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _input(
                _measurementCtrl,
                'Measurement',
                Icons.straighten_outlined,
                requiredField: false,
                helperText: 'e.g. 50 x 100 ft',
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _input(
                _areaSqmCtrl,
                'Area (sqm)',
                Icons.square_foot_outlined,
                keyboard: TextInputType.number,
                requiredField: false,
                helperText: 'Total floor area',
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _input(
          _descriptionCtrl,
          'Description',
          Icons.description_outlined,
          maxLines: 5,
          helperText: 'Highlight what makes this property special.',
          showIcon: false,
          onChanged: (_) => setState(() {}),
        ),
      ],
    );
  }

  Widget _counterInput(
    TextEditingController controller,
    String label,
    IconData icon,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: context.appGoldDeep),
              const SizedBox(width: 7),
              Expanded(child: Text(label, style: _labelStyle)),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              _roundButton(Icons.remove, () => _bump(controller, -1)),
              Expanded(
                child: TextFormField(
                  controller: controller,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: context.appInk,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    hintText: '0',
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                ),
              ),
              _roundButton(Icons.add, () => _bump(controller, 1)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _roundButton(IconData icon, VoidCallback onPressed) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onPressed,
      child: Container(
        height: 32,
        width: 32,
        decoration: BoxDecoration(
          color: context.appPaper,
          shape: BoxShape.circle,
          border: Border.all(color: context.appLine),
        ),
        child: Icon(icon, size: 17, color: context.appGoldDeep),
      ),
    );
  }

  void _bump(TextEditingController controller, int delta) {
    final current = int.tryParse(controller.text.trim()) ?? 0;
    final next = (current + delta).clamp(0, 99);
    controller.text = next.toString();
    setState(() {});
  }

  Widget _buildPricingPage() {
    return _stepPage(
      step: 3,
      icon: _stepIcons[3],
      sentence: [
        _sentence('It is listed at '),
        _sentenceValue(_moneyLabel(_priceCtrl)),
        _sentence(_listingKind == 'sale' ? ' for sale' : ' per month'),
        _sentence(', with a '),
        _sentenceValue(_moneyLabel(_feeCtrl)),
        _sentence(' tour booking fee.'),
      ],
      children: [
        _input(
          _priceCtrl,
          _listingKind == 'sale' ? 'Sale price' : 'Monthly price',
          Icons.sell_outlined,
          keyboard: TextInputType.number,
          prefixText: 'UGX ',
          helperText: _listingKind == 'sale'
              ? 'The total amount for the sale.'
              : 'The monthly rent buyers will pay.',
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        _input(
          _feeCtrl,
          'Tour booking fee',
          Icons.receipt_long_outlined,
          keyboard: TextInputType.number,
          prefixText: 'UGX ',
          helperText:
              'What a buyer pays to book a viewing, tour or inspection. Use 0 if it is free.',
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 14),
        _infoNote(
          Icons.lightbulb_outline,
          'The price is for the property. The tour booking fee is separate and is paid before viewing.',
        ),
      ],
    );
  }

  Widget _buildLocationPage() {
    final location = _locationCtrl.text.trim();
    return _stepPage(
      step: 4,
      icon: _stepIcons[4],
      sentence: [
        _sentence('It is located at '),
        _sentenceValue(location.isEmpty ? '…' : location),
        _sentence('.'),
      ],
      children: [
        _input(
          _locationCtrl,
          'Location',
          Icons.place_outlined,
          helperText: 'Area, street or landmark buyers will recognize.',
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        _locationCard(),
        const SizedBox(height: 14),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _isAvailable,
          onChanged: (value) => setState(() => _isAvailable = value),
          title: Text(
            'Visible to buyers',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: context.appInk,
            ),
          ),
          subtitle: Text(
            'Turn off to hide this listing from search.',
            style: _helperStyle,
          ),
          activeThumbColor: context.appGoldDeep,
        ),
      ],
    );
  }

  Widget _locationCard() {
    final hasCoords = _lat != 0 && _lng != 0;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.appPaper,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: hasCoords ? context.appSage.withValues(alpha: 0.4) : context.appLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 38,
                width: 38,
                decoration: BoxDecoration(
                  color: hasCoords ? context.appSageSoft : context.appChampagne,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  hasCoords ? Icons.place : Icons.map_outlined,
                  size: 19,
                  color: hasCoords ? context.appSage : context.appGoldDeep,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasCoords ? 'Pin dropped on the map' : 'Pin on map (optional)',
                      style: _labelStyle,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      hasCoords
                          ? '${_lat.toStringAsFixed(5)}, ${_lng.toStringAsFixed(5)}'
                          : 'Add a GPS pin so buyers can find the exact spot. You can skip this.',
                      style: _helperStyle,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _locationButton(
                  icon: Icons.my_location_outlined,
                  label: 'Use my location',
                  onTap: _getCurrentCoordinates,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _locationButton(
                  icon: Icons.map_outlined,
                  label: 'Pick on map',
                  onTap: _pickOnMap,
                  filled: true,
                ),
              ),
            ],
          ),
          if (hasCoords) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _clearMapLocation,
                style: TextButton.styleFrom(foregroundColor: Colors.red.shade500),
                icon: const Icon(Icons.close, size: 16),
                label: const Text('Remove pin', style: TextStyle(fontSize: 12)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _locationButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool filled = false,
  }) {
    return FilledButton.icon(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        backgroundColor: filled ? context.appNight : context.appChampagne,
        foregroundColor: filled ? Colors.white : context.appGoldDeep,
        padding: const EdgeInsets.symmetric(vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      icon: Icon(icon, size: 17),
      label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }

  Widget _buildReviewPage() {
    final location = _locationCtrl.text.trim();
    final fee = _number(_feeCtrl);
    final price = _number(_priceCtrl);
    final title = _titleCtrl.text.trim();
    final description = _descriptionCtrl.text.trim();
    final beds = _bedroomsCtrl.text.trim();
    final baths = _bathroomsCtrl.text.trim();
    final measurement = _measurementCtrl.text.trim();
    final area = _areaSqmCtrl.text.trim();
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 20),
      children: [
        _promptCard(
          icon: _stepIcons[5],
          spans: [
            _sentence('Review your listing. Your '),
            _sentenceValue(_propertyType.toLowerCase()),
            _sentence(' is '),
            _sentenceValue(_listingKind == 'sale' ? 'for sale' : 'for rent'),
            _sentence(', located at '),
            _sentenceValue(location.isEmpty ? '…' : location),
            _sentence('.'),
          ],
        ),
        const SizedBox(height: 14),
        _section(
          title: 'Type & purpose',
          subtitle: 'The basics of your listing',
          icon: Icons.home_work_outlined,
          action: _editButton(0),
          children: [
            _reviewLine(
              'Title',
              title.isEmpty ? 'No title yet' : title,
              emphasize: true,
            ),
            _reviewLine('Property type', _propertyType),
            _reviewLine(
              'Listing type',
              _listingKind == 'sale' ? 'For sale' : 'For rent',
            ),
          ],
        ),
        const SizedBox(height: 12),
        _section(
          title: 'Photos & video',
          subtitle: 'The media buyers will see',
          icon: Icons.photo_library_outlined,
          action: _editButton(1),
          children: [
            _reviewLine('Photos', '${_imageUrls.length} of $_maxPhotos added'),
            if (_imageUrls.isEmpty)
              _reviewEmpty('No photos added yet.')
            else
              SizedBox(
                height: 96,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _imageUrls.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) => _reviewThumb(
                    _imageUrls[index],
                    badge: index == 0 ? 'Cover' : null,
                  ),
                ),
              ),
            const SizedBox(height: 12),
            _reviewLine(
              'Video tours',
              '${_videoUrls.length} of $_maxVideos added',
            ),
            if (_videoUrls.isEmpty)
              _reviewEmpty('No video tour attached yet.')
            else
              ..._videoUrls.asMap().entries.map(
                (entry) => _reviewVideo(entry.key, entry.value),
              ),
          ],
        ),
        const SizedBox(height: 12),
        _section(
          title: 'Property details',
          subtitle: 'The numbers buyers care about',
          icon: Icons.tune_outlined,
          action: _editButton(2),
          children: [
            Row(
              children: [
                Expanded(
                  child: _reviewMetric(
                    Icons.bed_outlined,
                    'Bedrooms',
                    beds.isEmpty ? 'Not set' : beds,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _reviewMetric(
                    Icons.bathtub_outlined,
                    'Bathrooms',
                    baths.isEmpty ? 'Not set' : baths,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _reviewMetric(
                    Icons.straighten_outlined,
                    'Measurement',
                    measurement.isEmpty ? 'Not set' : measurement,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _reviewMetric(
                    Icons.square_foot_outlined,
                    'Area',
                    area.isEmpty ? 'Not set' : '$area sqm',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text('Description', style: _labelStyle),
            const SizedBox(height: 6),
            Text(
              description.isEmpty ? 'No description added yet.' : description,
              style: TextStyle(
                fontSize: 13,
                height: 1.45,
                color: description.isEmpty ? context.appMuted : context.appInk,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _section(
          title: 'Pricing',
          subtitle: _listingKind == 'sale' ? 'Sale listing' : 'Rental listing',
          icon: Icons.payments_outlined,
          action: _editButton(3),
          children: [
            _reviewLine(
              _listingKind == 'sale' ? 'Sale price' : 'Monthly price',
              price == null ? 'Not set' : 'UGX ${formatThousands(price)}',
              emphasize: true,
            ),
            _reviewLine(
              'Tour booking fee',
              fee == null ? 'Not set' : 'UGX ${formatThousands(fee)}',
            ),
          ],
        ),
        const SizedBox(height: 12),
        _section(
          title: 'Location & visibility',
          subtitle: 'Where buyers will find it',
          icon: Icons.location_on_outlined,
          action: _editButton(4),
          children: [
            _reviewLine('Address', location.isEmpty ? 'Not set' : location),
            _reviewLine(
              'GPS coordinates',
              _lat != 0 && _lng != 0
                  ? '${_lat.toStringAsFixed(5)}, ${_lng.toStringAsFixed(5)}'
                  : 'Not captured',
            ),
            _reviewLine(
              'Visibility',
              _isAvailable ? 'Visible to buyers' : 'Hidden from search',
            ),
          ],
        ),
        const SizedBox(height: 18),
        _infoNote(
          Icons.check_circle_outline,
          'Everything looks good? Publish your listing using the button below.',
        ),
      ],
    );
  }

  Widget _editButton(int step) {
    return TextButton(
      onPressed: () => _goToStep(step),
      style: TextButton.styleFrom(
        foregroundColor: context.appGoldDeep,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        visualDensity: VisualDensity.compact,
      ),
      child: const Text('Edit'),
    );
  }

  Widget _reviewThumb(String url, {String? badge}) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _openImagePreview(url),
      child: SizedBox(
        width: 92,
        height: 92,
        child: Stack(
          children: [
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: _thumbnailImage(url),
              ),
            ),
            if (badge != null)
              Positioned(
                left: 5,
                bottom: 5,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: context.appNight.withOpacity(0.72),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    badge,
                    style: const TextStyle(color: Colors.white, fontSize: 9),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _reviewEmpty(String message) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(message, style: _helperStyle),
    );
  }

  Widget _reviewMetric(IconData icon, String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
      decoration: BoxDecoration(
        color: context.appIvory,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: context.appLine),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: context.appGoldDeep),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 10, color: context.appMuted),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: context.appInk,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _reviewVideo(int index, String url) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _openVideoPreview(url),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Container(
              height: 36,
              width: 48,
              decoration: BoxDecoration(
                color: context.appNight,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                Icons.play_arrow_rounded,
                color: context.appGold,
                size: 24,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Video tour ${index + 1}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: context.appInk,
                ),
              ),
            ),
            Icon(Icons.open_in_new, size: 16, color: context.appMuted),
          ],
        ),
      ),
    );
  }

  Widget _reviewLine(String label, String value, {bool emphasize = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 116,
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: context.appMuted),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: emphasize ? 15 : 13,
                height: 1.35,
                fontWeight: emphasize ? FontWeight.w800 : FontWeight.w600,
                color: context.appInk,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoNote(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.appIvory,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.appLine),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: context.appGoldDeep),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: context.appMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _dropdownDecoration(
    String label,
    IconData icon, {
    String? helperText,
  }) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, color: context.appGoldDeep),
      helperText: helperText,
      helperMaxLines: 2,
      helperStyle: _helperStyle,
      filled: true,
      fillColor: context.appPaper,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: context.appLine),
      ),
    );
  }

  Widget _section({
    required String title,
    required String subtitle,
    required IconData icon,
    required List<Widget> children,
    Widget? action,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.appPaper,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.appLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                height: 34,
                width: 34,
                decoration: BoxDecoration(
                  color: context.appChampagne,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 17, color: context.appGoldDeep),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: context.appInk,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 11, color: context.appMuted),
                    ),
                  ],
                ),
              ),
              if (action != null) action,
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  Widget _input(
    TextEditingController controller,
    String label,
    IconData icon, {
    int maxLines = 1,
    TextInputType? keyboard,
    bool requiredField = true,
    bool showIcon = true,
    String? helperText,
    String? prefixText,
    ValueChanged<String>? onChanged,
  }) {
    return TextFormField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboard,
      onChanged: onChanged,
      validator: requiredField
          ? (value) {
              if (value == null || value.trim().isEmpty) {
                return '$label is required';
              }
              return null;
            }
          : null,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: showIcon ? Icon(icon, color: context.appGoldDeep) : null,
        prefixText: prefixText,
        helperText: helperText,
        helperMaxLines: 3,
        helperStyle: _helperStyle,
        errorMaxLines: 2,
        filled: true,
        fillColor: context.appIvory,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: context.appLine),
        ),
      ),
    );
  }

  Widget _mediaButton({
    required String label,
    required IconData icon,
    required bool enabled,
    required VoidCallback onPressed,
  }) {
    return OutlinedButton.icon(
      onPressed: enabled ? onPressed : null,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
        side: BorderSide(color: context.appLine),
        foregroundColor: context.appInk,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      icon: Icon(icon, color: context.appGoldDeep),
      label: Text(_uploading ? 'Preparing…' : label),
    );
  }

  Widget _thumbnailImage(String url) {
    final bytes = _localImages[url];
    if (bytes != null) {
      return Image.memory(
        bytes,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Container(
          color: context.appChampagne,
          child: Icon(
            Icons.image_not_supported_outlined,
            color: context.appGoldDeep,
            size: 20,
          ),
        ),
      );
    }
    return Image.network(
      url,
      fit: BoxFit.cover,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return Container(
          color: context.appChampagne,
          child: Center(
            child: SizedBox(
              height: 18,
              width: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: context.appGoldDeep,
              ),
            ),
          ),
        );
      },
      errorBuilder: (_, _, _) => Container(
        color: context.appChampagne,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.image_not_supported_outlined,
              color: context.appGoldDeep,
              size: 20,
            ),
            const SizedBox(height: 4),
            Text(
              'Tap to open',
              style: TextStyle(fontSize: 9, color: context.appGoldDeep),
            ),
          ],
        ),
      ),
    );
  }

  Widget _mediaThumbnail({
    required String url,
    required bool isCover,
    required VoidCallback onTap,
    required VoidCallback onRemove,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: _thumbnailImage(url),
            ),
          ),
          if (isCover)
            Positioned(
              left: 4,
              bottom: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: context.appNight.withOpacity(0.7),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'Cover',
                  style: TextStyle(color: Colors.white, fontSize: 9),
                ),
              ),
            ),
          Positioned(
            top: 2,
            right: 2,
            child: InkWell(
              onTap: onRemove,
              child: const CircleAvatar(
                radius: 11,
                backgroundColor: Colors.black54,
                child: Icon(Icons.close, size: 13, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _videoPreviewCard(
    String url,
    int index,
    VoidCallback onTap,
    VoidCallback onRemove,
  ) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Container(
              height: 42,
              width: 54,
              decoration: BoxDecoration(
                color: context.appNight,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                Icons.play_arrow_rounded,
                color: context.appGold,
                size: 26,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Video tour ${index + 1}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: context.appInk,
                    ),
                  ),
                  Text(
                    'Tap to preview',
                    style: TextStyle(fontSize: 11, color: context.appMuted),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: onRemove,
              icon: Icon(
                Icons.delete_outline,
                size: 18,
                color: Colors.red.shade400,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickImages() async {
    if (_imageUrls.length >= _maxPhotos) {
      setState(
        () => _error =
            'You can upload up to $_maxPhotos photos on your current plan.',
      );
      return;
    }

    final files = await _picker.pickMultiImage();
    if (files.isEmpty) return;

    final remaining = _maxPhotos - _imageUrls.length;
    final selected = files.take(remaining).toList();
    if (files.length > remaining) {
      setState(
        () => _error =
            'Only the first $remaining photo(s) were added to stay within your plan limit.',
      );
    }

    setState(() => _uploading = true);
    try {
      for (final file in selected) {
        final bytes = await file.readAsBytes();
        if (!mounted) return;
        final token = 'local-image-${_localMediaSeq++}';
        setState(() {
          _localFiles[token] = file;
          _localImages[token] = bytes;
          _imageUrls.add(token);
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not add photos');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _pickVideo() async {
    if (_videoUrls.length >= _maxVideos) {
      setState(
        () => _error =
            'You can upload up to $_maxVideos video(s) on your current plan.',
      );
      return;
    }

    final file = await _picker.pickVideo(source: ImageSource.gallery);
    if (file == null) return;

    final sizeMb = await file.length() / (1024 * 1024);
    if (sizeMb > _maxVideoSizeMb) {
      setState(
        () => _error =
            'That video is ${sizeMb.toStringAsFixed(1)}MB. Your plan allows up to ${_maxVideoSizeMb}MB.',
      );
      return;
    }

    final token = 'local-video-${_localMediaSeq++}';
    setState(() {
      _error = null;
      _localFiles[token] = file;
      _videoUrls = [..._videoUrls, token];
    });
  }

  void _openImagePreview(String url) {
    if (url.trim().isEmpty) return;
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => _ImagePreviewPage(url: url, bytes: _localImages[url]),
      ),
    );
  }

  void _openVideoPreview(String url) {
    if (url.trim().isEmpty) return;
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => _VideoPreviewPage(url: url, file: _localFiles[url]),
      ),
    );
  }

  Future<String> _uploadFile(XFile file) async {
    final contentType = file.mimeType ?? 'application/octet-stream';
    Object? lastError;
    // A presigned Spaces PUT can fail transiently on mobile connections; one
    // retry keeps a dropped upload from killing the whole publish.
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        return await _putFile(file, contentType);
      } catch (e) {
        lastError = e;
        if (e is ApiException && e.statusCode != 0 && e.statusCode < 500) rethrow;
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
    throw lastError is ApiException
        ? lastError
        : ApiException(
            0,
            'Upload failed after several tries. Check your connection and try again.',
          );
  }

  Future<String> _putFile(XFile file, String contentType) async {
    final presigned = await _api.presignUpload(
      filename: file.name,
      contentType: contentType,
      folder: 'properties',
    );
    final uploadUrl = presigned['uploadUrl']?.toString() ?? '';
    final publicUrl = presigned['publicUrl']?.toString() ?? '';
    final key = presigned['key']?.toString() ?? '';
    if (uploadUrl.isEmpty || publicUrl.isEmpty || key.isEmpty) {
      throw ApiException(0, 'Upload service returned an invalid response');
    }
    final size = await file.length();
    // Streamed PUT: buffering a 500MB video with readAsBytes spikes memory and
    // invites OOM kills mid-publish on low-end devices.
    final request = http.StreamedRequest('PUT', Uri.parse(uploadUrl))
      ..contentLength = size
      ..headers.addAll({
        'Content-Type': contentType,
        'x-amz-acl': 'public-read',
      });
    final sink = Future<void>(() async {
      await for (final chunk in file.openRead()) {
        request.sink.add(chunk);
      }
      await request.sink.close();
    });
    final streamed = await request.send().timeout(
      Duration(seconds: size > 20 * 1024 * 1024 ? 600 : 120),
    );
    final response = await http.Response.fromStream(streamed);
    await sink;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, 'Upload failed');
    }
    await _api.makeUploadPublic(key: key);
    return publicUrl;
  }

  Future<List<String>> _publishMedia(List<String> refs) async {
    final published = <String>[];
    for (final ref in refs) {
      final file = _localFiles[ref];
      if (file == null) {
        published.add(ref);
        continue;
      }
      published.add(await _uploadFile(file));
    }
    return published;
  }

  Future<void> _save() async {
    // Without a broker code the listing would be attached to nobody and could
    // trip the server's plan/subscription lookups — fail here with a message
    // the broker can act on instead of a opaque API error.
    if (!_isEditing && widget.brokerCode.trim().isEmpty) {
      setState(
        () => _error =
            'Your broker session expired. Sign out and back in as a broker, then publish again.',
      );
      return;
    }
    final invalidStep = _firstInvalidStep();
    if (invalidStep != null) {
      _goToStep(invalidStep, error: _validationError(invalidStep));
      return;
    }

    final price = num.tryParse(_priceCtrl.text.trim().replaceAll(',', '')) ?? 0;

    setState(() {
      _busy = true;
      _uploading = _localFiles.isNotEmpty;
      _error = null;
    });

    try {
      final imageUrls = await _publishMedia(_imageUrls);
      final videoUrls = await _publishMedia(_videoUrls);
      final fee = num.tryParse(_feeCtrl.text.trim().replaceAll(',', ''));
      final bedrooms = int.tryParse(_bedroomsCtrl.text.trim());
      final bathrooms = int.tryParse(_bathroomsCtrl.text.trim());
      final measurement = _measurementCtrl.text.trim();
      final areaSqm = _toDouble(_areaSqmCtrl.text.trim());
      String location = _locationCtrl.text.trim();
      String subCounty = '';
      String district = '';

      if (location.isEmpty && (_lat != 0 || _lng != 0)) {
        try {
          final resolved = await _api.resolveLocationName(
            lat: _lat,
            long: _lng,
          );
          subCounty = resolved['subCounty']?.toString() ?? '';
          district = resolved['district']?.toString() ?? '';
          location =
              resolved['locationName']?.toString() ??
              resolved['formattedAddress']?.toString() ??
              (subCounty.isNotEmpty ? subCounty : district);
        } catch (_) {}
      }
      if (location.isEmpty) location = 'Kampala';

      if (_isEditing) {
        final id =
            (widget.property?['id'] ?? widget.property?['propertyId'])
                ?.toString() ??
            '';
        await _api.updateProperty(
          propertyId: id,
          updates: {
            'title': _titleCtrl.text.trim(),
            'description': _descriptionCtrl.text.trim(),
            'propertyType': _propertyType,
            'listingKind': _listingKind,
            if (bedrooms != null) 'bedrooms': bedrooms,
            if (bathrooms != null) 'bathrooms': bathrooms,
            if (measurement.isNotEmpty) 'measurement': measurement,
            if (areaSqm != null) 'areaSqm': areaSqm,
            'location': location,
            'lat': _lat,
            'lng': _lng,
            'imageUrl': imageUrls,
            'videoUrl': videoUrls,
            'price': price,
            if (fee != null) 'brokerBookingFee': fee,
            'isAvailable': _isAvailable,
            // Only send these when they have a value: the backend treats any
            // non-null as a real update, so '' would wipe the stored subcounty
            // and district every time a listing is edited without GPS.
            if (subCounty.isNotEmpty) 'subCounty': subCounty,
            if (district.isNotEmpty) 'district': district,
          },
        );
      } else {
        final created = await _api.createProperty(
          brokerCode: widget.brokerCode,
          title: _titleCtrl.text.trim(),
          description: _descriptionCtrl.text.trim(),
          propertyType: _propertyType,
          listingKind: _listingKind,
          bedrooms: bedrooms,
          bathrooms: bathrooms,
          measurement: measurement.isEmpty ? null : measurement,
          areaSqm: areaSqm,
          location: location,
          price: price,
          brokerBookingFee: fee,
          imageUrl: imageUrls,
          videoUrl: videoUrls,
          lat: _lat,
          lng: _lng,
          subCounty: subCounty.isEmpty ? null : subCounty,
          district: district.isEmpty ? null : district,
          maxProperties: _maxProperties,
        );
        // The backend always creates a listing as available, so honour the
        // "Visible to buyers" toggle by hiding it right after creation.
        if (!_isAvailable) {
          final newId =
              (created['id'] ?? created['propertyId'] ?? created['property']?['id'])
                  ?.toString() ??
              '';
          if (newId.isNotEmpty) {
            try {
              await _api.updateProperty(
                propertyId: newId,
                updates: {'isAvailable': false},
              );
            } catch (_) {}
          }
        }
      }

      if (!mounted) return;
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not save the property: $e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _uploading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    _titleCtrl.dispose();
    _descriptionCtrl.dispose();
    _locationCtrl.dispose();
    _priceCtrl.dispose();
    _feeCtrl.dispose();
    _bedroomsCtrl.dispose();
    _bathroomsCtrl.dispose();
    _measurementCtrl.dispose();
    _areaSqmCtrl.dispose();
    super.dispose();
  }
}

class MapPickerPage extends StatefulWidget {
  const MapPickerPage({super.key, required this.initialLat, required this.initialLng});

  final double initialLat;
  final double initialLng;

  @override
  State<MapPickerPage> createState() => _MapPickerPageState();
}

class _MapPickerPageState extends State<MapPickerPage> {
  static const LatLng _defaultCenter = LatLng(0.3476, 32.5825);

  GoogleMapController? _controller;
  late LatLng _center;
  late double _zoom;

  @override
  void initState() {
    super.initState();
    final hasPin = widget.initialLat != 0 && widget.initialLng != 0;
    _center = hasPin
        ? LatLng(widget.initialLat, widget.initialLng)
        : _defaultCenter;
    _zoom = hasPin ? 16 : 12;
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _onCameraMove(CameraPosition position) {
    _center = position.target;
    setState(() {});
  }

  Future<void> _useMyLocation() async {
    try {
      final service = device_location.Location();
      var permission = await service.hasPermission();
      if (permission == device_location.PermissionStatus.denied) {
        permission = await service.requestPermission();
      }
      if (permission != device_location.PermissionStatus.granted) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Location permission denied.')),
        );
        return;
      }
      final position = await service.getLocation();
      if (position.latitude == null || position.longitude == null) return;
      final target = LatLng(position.latitude!, position.longitude!);
      _center = target;
      await _controller?.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(target: target, zoom: 16),
        ),
      );
      if (!mounted) return;
      setState(() {});
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not read your location.')),
      );
    }
  }

  void _confirm() => Navigator.of(context).pop(_center);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appIvory,
      appBar: AppBar(
        backgroundColor: context.appIvory,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close),
        ),
        title: Text(
          'Pick location',
          style: TextStyle(color: context.appInk, fontWeight: FontWeight.w700),
        ),
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: GoogleMap(
              initialCameraPosition: CameraPosition(target: _center, zoom: _zoom),
              onMapCreated: (controller) => _controller = controller,
              onCameraMove: _onCameraMove,
              myLocationEnabled: false,
              myLocationButtonEnabled: false,
              zoomControlsEnabled: false,
              mapToolbarEnabled: false,
              compassEnabled: false,
            ),
          ),
          const Align(
            alignment: Alignment.center,
            child: Icon(
              Icons.location_pin,
              size: 48,
              color: Color(0xFF85621D),
              shadows: [Shadow(color: Colors.white38, blurRadius: 3)],
            ),
          ),
          Positioned(
            right: 16,
            bottom: 150,
            child: FloatingActionButton.small(
              heroTag: 'map_gps_fab',
              onPressed: _useMyLocation,
              backgroundColor: context.appPaper,
              foregroundColor: context.appGoldDeep,
              elevation: 2,
              child: const Icon(Icons.my_location),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: context.appPaper,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(20),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 18,
                      offset: const Offset(0, -4),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.touch_app_outlined, size: 16, color: context.appMuted),
                        const SizedBox(width: 6),
                        Text(
                          'Drag the map to move the pin',
                          style: TextStyle(fontSize: 13, color: context.appMuted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${_center.latitude.toStringAsFixed(5)}, ${_center.longitude.toStringAsFixed(5)}',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: context.appInk,
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _confirm,
                        style: FilledButton.styleFrom(
                          backgroundColor: context.appNight,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: const Icon(Icons.check),
                        label: const Text('Use this location'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ImagePreviewPage extends StatelessWidget {
  const _ImagePreviewPage({required this.url, this.bytes});

  final String url;
  final Uint8List? bytes;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('Photo preview'),
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close),
        ),
      ),
      body: InteractiveViewer(
        minScale: 0.8,
        maxScale: 5,
        child: Center(
          child: bytes != null
              ? Image.memory(bytes!, fit: BoxFit.contain)
              : Image.network(
                  url,
                  fit: BoxFit.contain,
                  loadingBuilder: (context, child, progress) {
                    if (progress == null) return child;
                    return const CircularProgressIndicator(
                      color: Colors.white70,
                    );
                  },
                  errorBuilder: (_, _, _) => const Padding(
                    padding: EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.image_not_supported_outlined,
                          color: Colors.white54,
                          size: 52,
                        ),
                        SizedBox(height: 12),
                        Text(
                          'This photo could not be loaded.',
                          style: TextStyle(color: Colors.white70),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class _VideoPreviewPage extends StatefulWidget {
  const _VideoPreviewPage({required this.url, this.file});

  final String url;
  final XFile? file;

  @override
  State<_VideoPreviewPage> createState() => _VideoPreviewPageState();
}

class _VideoPreviewPageState extends State<_VideoPreviewPage> {
  VideoPlayerController? _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initialise();
  }

  Future<void> _initialise() async {
    try {
      final file = widget.file;
      final controller = file != null
          ? localVideoController(file.path)
          : VideoPlayerController.networkUrl(Uri.parse(widget.url));
      _controller = controller;
      await controller.initialize();
      await controller.setLooping(true);
      if (!mounted) return;
      setState(() {});
      await controller.play();
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'This video could not be previewed.');
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('Video tour'),
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close),
        ),
      ),
      body: Center(
        child: controller != null && controller.value.isInitialized
            ? GestureDetector(
                onTap: () {
                  if (controller.value.isPlaying) {
                    controller.pause();
                  } else {
                    controller.play();
                  }
                  setState(() {});
                },
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    AspectRatio(
                      aspectRatio: controller.value.aspectRatio,
                      child: VideoPlayer(controller),
                    ),
                    if (!controller.value.isPlaying)
                      const Icon(
                        Icons.play_circle_fill,
                        color: Colors.white70,
                        size: 64,
                      ),
                  ],
                ),
              )
            : _error != null
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.videocam_off_outlined,
                      color: Colors.white54,
                      size: 52,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: const TextStyle(color: Colors.white70),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              )
            : const CircularProgressIndicator(color: Colors.white70),
      ),
    );
  }
}
