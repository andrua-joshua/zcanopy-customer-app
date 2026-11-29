import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:location/location.dart' as device_location;
import 'package:zcanopy/services/auth_service.dart';
import 'package:zcanopy/services/broker_session.dart';
import 'package:zcanopy/services/gateway_api.dart';
import 'package:zcanopy/utils/auth_gate.dart';
import 'package:zcanopy/utils/currency.dart';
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
  bool _busy = false;
  List<Map<String, dynamic>> _properties = [];
  Map<String, dynamic> _limits = const {};
  String _tier = 'Prop';

  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _emailCodeCtrl = TextEditingController();
  final TextEditingController _phoneCodeCtrl = TextEditingController();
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
  String _selectedTier = 'Free';
  List<String> _operatingAreas = const <String>[];
  List<XFile> _kycFiles = const <XFile>[];

  bool get _isBroker => BrokerSession.instance.isSignedIn;
  bool get _isCustomerUpgrade =>
      !_isBroker && AuthService.instance.isSignedIn;

  @override
  void initState() {
    super.initState();
    if (_isBroker) {
      _loadBrokerData();
    } else {
      _prefillFromCustomer();
      _loading = false;
    }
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
    final code = BrokerSession.instance.code ?? _store.get('brokerCode')?.toString() ?? '';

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
      final details = results.length > 1
          ? results[1]
          : <String, dynamic>{};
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
      body: SafeArea(
        child: _isBroker ? _buildBrokerDashboard() : _buildBecomeBrokerFlow(),
      ),
    );
  }

  Widget _buildBecomeBrokerFlow() {
    if (_showUpgradeOverview) return _buildUpgradeOverview();
    final steps = [
      'Your details',
      'Business areas',
      'Verify',
      'KYC',
      'Plan',
    ];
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
            style: TextStyle(fontSize: 14, color: context.appMuted, height: 1.5),
          ),
          const SizedBox(height: 24),
          Row(
            children: List.generate(steps.length, (index) {
              final done = index < _step;
              final active = index == _step;
              return Expanded(
                child: Container(
                  margin: EdgeInsets.only(right: index == steps.length - 1 ? 0 : 6),
                  height: 4,
                  decoration: BoxDecoration(
                    color: done || active ? context.appGoldDeep : context.appLine,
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
              'body': 'We use your ZCanopy details. No new account and no second sign-in.',
            },
            {
              'title': 'Add broker details',
              'body': 'Tell us your business name and the areas where you operate.',
            },
            {
              'title': 'Verify and complete KYC',
              'body': 'Confirm your email and phone, then add your verification document.',
            },
            {
              'title': 'Start on the Free tier',
              'body': 'You will be placed on Free automatically and can compare other tiers before finishing.',
            },
          ]
        : <Map<String, String>>[
            {
              'title': 'Sign in first',
              'body': 'Use your existing ZCanopy account. This keeps your saved homes and bookings in one place.',
            },
            {
              'title': 'Upgrade in place',
              'body': 'Your account becomes a broker account. You will not create another account or sign in twice.',
            },
            {
              'title': 'Set up selling',
              'body': 'Add your business details, operating areas and verification documents.',
            },
            {
              'title': 'Choose how to grow',
              'body': 'Start free, then compare the remaining subscription tiers.',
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
            style: TextStyle(fontSize: 14, color: context.appMuted, height: 1.5),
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
                  padding: EdgeInsets.only(bottom: index == steps.length - 1 ? 0 : 18),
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
                  Icon(Icons.verified_outlined, size: 18, color: context.appGoldDeep),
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
                  Icon(Icons.info_outline, size: 18, color: context.appGoldDeep),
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
                  onDeleted: () =>
                      setState(() => _operatingAreas = _operatingAreas.where((e) => e != area).toList()),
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
          DropdownMenuItem(value: 'Driving licence', child: Text('Driving licence')),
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
        label: Text('Add document photo', style: TextStyle(color: context.appInk)),
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: context.appLine),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          padding: const EdgeInsets.symmetric(vertical: 14),
        ),
      ),
      if (_kycFiles.isNotEmpty) ...[
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _kycFiles
              .map((file) => Chip(label: Text(file.name, overflow: TextOverflow.ellipsis)))
              .toList(),
        ),
      ],
    ];
  }

  List<Widget> _buildPlanStep() {
    final plans = <Map<String, String>>[
      {
        'name': 'Free',
        'price': 'UGX 0',
        'body': 'Active by default while you upgrade. Essential broker tools.',
      },
      {
        'name': 'Growth',
        'price': 'Monthly',
        'body': 'More listings, promoted placements and booking insights.',
      },
      {
        'name': 'Pro',
        'price': 'Monthly',
        'body': 'Maximum listings, priority visibility and advanced reporting.',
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
        'Your account starts on Free. Pick another tier if you want more visibility.',
        style: TextStyle(fontSize: 13, color: context.appMuted),
      ),
      const SizedBox(height: 16),
      ...plans.map((plan) {
        final selected = _selectedTier == plan['name'];
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: GestureDetector(
            onTap: () => setState(() => _selectedTier = plan['name'] ?? 'Free'),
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
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          plan['name'] ?? '',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: context.appInk,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          plan['body'] ?? '',
                          style: TextStyle(fontSize: 12, color: context.appMuted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        plan['price'] ?? '',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: context.appInk,
                        ),
                      ),
                      if (selected)
                        Icon(Icons.check_circle, size: 18, color: context.appGoldDeep),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      }).toList(),
      const SizedBox(height: 6),
      Text(
        'Broker upgrade tools are being connected. Your upgrade will be saved with the tier you choose.',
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
      _field(controller: _nameCtrl, label: 'Full name', icon: Icons.person_outline),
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

  List<Widget> _buildSetupStep() {
    return [
      Text(
        'Secure your broker account',
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: context.appInk,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        'Your broker code is $_brokerCode. Keep it safe.',
        style: TextStyle(fontSize: 13, color: context.appMuted),
      ),
      const SizedBox(height: 18),
      _field(
        controller: _brandCtrl,
        label: 'Business or brand name',
        icon: Icons.business_outlined,
      ),
      const SizedBox(height: 12),
      _field(
        controller: _passwordCtrl,
        label: 'Password',
        icon: Icons.lock_outline,
        obscure: true,
      ),
    ];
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
    if (uploadUrl.isEmpty || publicUrl.isEmpty) {
      throw ApiException(0, 'Upload service returned an invalid response');
    }
    final bytes = await file.readAsBytes();
    final response = await http.put(
      Uri.parse(uploadUrl),
      headers: {'Content-Type': contentType},
      body: bytes,
    ).timeout(const Duration(seconds: 60));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, 'Upload failed');
    }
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
            _notice = 'Broker profile details saved for this upgrade.';
          });
          return;
        }
        if (_operatingAreas.isEmpty || _brandCtrl.text.trim().isEmpty) {
          throw 'Add at least one area and a business name.';
        }
        setState(() => _step = 2);
        return;
      }

      if (_step == 2) {
        if (_emailCodeCtrl.text.trim().length < 4 ||
            _phoneCodeCtrl.text.trim().length < 4) {
          throw 'Enter both verification codes.';
        }
        if (_isCustomerUpgrade) {
          if (!mounted) return;
          setState(() {
            _step = 3;
            _notice = 'Contacts confirmed. Add your KYC details.';
          });
          return;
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
        );
        await BrokerSession.instance.applySetup(
          result,
          phoneNumber: _phoneCtrl.text.trim(),
        );
        if (mounted) await _loadBrokerData();
        if (!mounted) return;
        setState(() {
          _brokerCode = (result['brokerCode'] ?? '').toString();
          _notice = 'Broker account created. Listing tools are now unlocked.';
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
              title: Text('Broker sign in', style: TextStyle(color: context.appInk)),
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
                              error = e is ApiException ? e.message : e.toString();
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

  Widget _buildBrokerDashboard() {
    final maxProperties = _limits['maxProperties'];
    return RefreshIndicator(
      onRefresh: _loadBrokerData,
      color: context.appGoldDeep,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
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
              ),
              IconButton(
                tooltip: 'Broker sign out',
                onPressed: () async {
                  await BrokerSession.instance.signOut();
                  if (!mounted) return;
                  setState(() => _properties = []);
                },
                icon: Icon(Icons.logout_outlined, color: context.appMuted),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: context.appNight,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$_tier plan',
                        style: const TextStyle(
                          color: Color(0xFFC9A24A),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${_properties.length}${maxProperties == null ? '' : ' / $maxProperties'} properties listed',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => _openEditor(null),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFC9A24A),
                    foregroundColor: const Color(0xFF1E1B16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text('Add property'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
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
                  Icon(Icons.apartment_outlined,
                      size: 58, color: context.appLine),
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
    final location =
        (property['location'] ?? property['subCounty'] ?? '').toString();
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
                        child: Icon(Icons.home_outlined,
                            color: context.appGoldDeep),
                      ),
                    )
                  : Container(
                      width: 78,
                      height: 78,
                      color: context.appChampagne,
                      child:
                          Icon(Icons.home_outlined, color: context.appGoldDeep),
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
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: available ? context.appSageSoft : context.appChampagne,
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
                      icon: Icon(Icons.edit_outlined,
                          size: 18, color: context.appMuted),
                      onPressed: () => _openEditor(property),
                    ),
                    IconButton(
                      icon: Icon(Icons.delete_outline,
                          size: 18, color: Colors.red.shade500),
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
    final images = _stringList(property['imageUrl'] ??
        property['images'] ??
        property['mainImage'] ??
        property['image']);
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
          brokerCode: BrokerSession.instance.code ?? _store.get('brokerCode')?.toString() ?? '',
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
        title: Text('Delete property?', style: TextStyle(color: context.appInk)),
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
        _properties.removeWhere((item) =>
            (item['id'] ?? item['propertyId'])?.toString() == id);
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e is ApiException ? e.message : 'Could not delete property'),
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
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  late final TextEditingController _titleCtrl;
  late final TextEditingController _descriptionCtrl;
  late final TextEditingController _locationCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _feeCtrl;
  late final TextEditingController _bedroomsCtrl;
  late final TextEditingController _bathroomsCtrl;
  late final TextEditingController _measurementCtrl;
  late final TextEditingController _areaSqmCtrl;

  static const List<String> _types = [
    'Bungalow',
    'Townhouse',
    'Apartment',
    'Condominium',
    'Studio',
    'Single Room',
    'Double Room',
    'Self-contained',
    'Plot of Land',
    'Shop Unit',
  ];

  String _propertyType = 'Bungalow';
  String _listingKind = 'rent';
  List<String> _imageUrls = [];
  List<String> _videoUrls = [];
  double _lat = 0;
  double _lng = 0;
  bool _isAvailable = true;
  bool _busy = false;
  bool _uploading = false;
  String? _error;

  bool get _isEditing => widget.property != null;

  @override
  void initState() {
    super.initState();
    final property = widget.property ?? const <String, dynamic>{};
    _titleCtrl = TextEditingController(
        text: (property['title'] ?? property['name'] ?? '').toString());
    _descriptionCtrl =
        TextEditingController(text: (property['description'] ?? '').toString());
    _locationCtrl =
        TextEditingController(text: (property['location'] ?? '').toString());
    _priceCtrl = TextEditingController(
        text: (property['price'] ?? property['amount'] ?? '').toString());
    _feeCtrl = TextEditingController(
        text: (property['brokerBookingFee'] ?? '').toString());
    _bedroomsCtrl = TextEditingController(
        text: property['bedrooms']?.toString() ?? '');
    _bathroomsCtrl = TextEditingController(
        text: property['bathrooms']?.toString() ?? '');
    _measurementCtrl = TextEditingController(
        text: (property['measurement'] ?? '').toString());
    _areaSqmCtrl = TextEditingController(
        text: property['areaSqm']?.toString() ?? '');
    final rawListingKind = (property['listingKind'] ?? property['operation'])
            ?.toString()
            .toLowerCase() ??
        'rent';
    _listingKind = rawListingKind == 'sale' ? 'sale' : 'rent';
    _propertyType = _types.contains(property['propertyType'])
        ? property['propertyType'].toString()
        : 'Bungalow';
    _imageUrls = _stringList(property['imageUrl'] ??
        property['images'] ??
        property['mainImage'] ??
        property['image']);
    _videoUrls =
        _stringList(property['videoUrl'] ?? property['videos'] ?? property['video']);
    _lat = _toDouble(property['lat'] ?? property['latitude']) ?? 0;
    _lng = _toDouble(property['lng'] ?? property['longitude']) ?? 0;
    _isAvailable = property['isAvailable'] != false;
    _getCurrentCoordinates();
  }

  Future<void> _getCurrentCoordinates() async {
    if (_lat != 0 && _lng != 0) return;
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
      if (position.latitude == null || position.longitude == null) return;
      if (!mounted) return;
      setState(() {
        _lat = position.latitude!;
        _lng = position.longitude!;
      });
    } catch (_) {}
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
        title: Text(
          _isEditing ? 'Edit property' : 'Add property',
          style: TextStyle(color: context.appInk, fontWeight: FontWeight.w700),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
          children: [
            _input(_titleCtrl, 'Property title', Icons.home_outlined),
            const SizedBox(height: 12),
            _input(_descriptionCtrl, 'Description', Icons.description_outlined,
                maxLines: 4),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _propertyType,
              decoration: InputDecoration(
                labelText: 'Property type',
                prefixIcon: Icon(Icons.category_outlined,
                    color: context.appGoldDeep),
                filled: true,
                fillColor: context.appPaper,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              items: _types
                  .map((type) => DropdownMenuItem(value: type, child: Text(type)))
                  .toList(),
              onChanged: (value) {
                if (value != null) setState(() => _propertyType = value);
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _listingKind,
              decoration: InputDecoration(
                labelText: 'Listing type',
                prefixIcon: Icon(Icons.timeline_outlined,
                    color: context.appGoldDeep),
                filled: true,
                fillColor: context.appPaper,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              items: const [
                DropdownMenuItem(value: 'rent', child: Text('For rent')),
                DropdownMenuItem(value: 'sale', child: Text('For sale')),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _listingKind = value);
              },
            ),
            const SizedBox(height: 12),
            _input(_locationCtrl, 'Location', Icons.location_on_outlined),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _input(
                    _bedroomsCtrl,
                    'Bedrooms',
                    Icons.bed_outlined,
                    keyboard: TextInputType.number,
                    requiredField: false,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _input(
                    _bathroomsCtrl,
                    'Bathrooms',
                    Icons.bathtub_outlined,
                    keyboard: TextInputType.number,
                    requiredField: false,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _input(
              _measurementCtrl,
              'Measurement (optional)',
              Icons.straighten_outlined,
              requiredField: false,
            ),
            const SizedBox(height: 12),
            _input(
              _areaSqmCtrl,
              'Area in square metres (optional)',
              Icons.square_foot_outlined,
              keyboard: TextInputType.number,
              requiredField: false,
            ),
            const SizedBox(height: 12),
            _input(
              _priceCtrl,
              _listingKind == 'sale' ? 'Sale price (UGX)' : 'Monthly price (UGX)',
              Icons.attach_money,
              keyboard: TextInputType.number,
            ),
            const SizedBox(height: 12),
            _input(_feeCtrl, 'Tour booking fee (UGX)', Icons.receipt_long_outlined,
                keyboard: TextInputType.number),
            const SizedBox(height: 18),
            _mediaPicker(
              title: 'Photos',
              count: _imageUrls.length,
              icon: Icons.photo_library_outlined,
              onPressed: _pickImages,
            ),
            if (_imageUrls.isNotEmpty)
              SizedBox(
                height: 82,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _imageUrls.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) => Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(
                          _imageUrls[index],
                          width: 82,
                          height: 82,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                            width: 82,
                            height: 82,
                            color: context.appChampagne,
                          ),
                        ),
                      ),
                      Positioned(
                        top: 2,
                        right: 2,
                        child: InkWell(
                          onTap: () =>
                              setState(() => _imageUrls.removeAt(index)),
                          child: const CircleAvatar(
                            radius: 11,
                            backgroundColor: Colors.black54,
                            child: Icon(Icons.close, size: 13, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 10),
            _mediaPicker(
              title: 'Video tour',
              count: _videoUrls.length,
              icon: Icons.videocam_outlined,
              onPressed: _pickVideo,
            ),
            if (_videoUrls.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${_videoUrls.length} video uploaded',
                  style: TextStyle(fontSize: 12, color: context.appMuted),
                ),
              ),
            const SizedBox(height: 16),
            SwitchListTile(
              value: _isAvailable,
              onChanged: (value) => setState(() => _isAvailable = value),
              title: Text('Visible to buyers',
                  style: TextStyle(color: context.appInk)),
              subtitle: Text(
                'Turn off to hide this listing from search.',
                style: TextStyle(color: context.appMuted, fontSize: 12),
              ),
              activeThumbColor: context.appGoldDeep,
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  _error!,
                  style: TextStyle(color: Colors.red.shade600, fontSize: 13),
                ),
              ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _busy ? null : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: context.appNight,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 15),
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
                    : Text(_isEditing ? 'Save changes' : 'Publish property'),
              ),
            ),
          ],
        ),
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
  }) {
    return TextFormField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboard,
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
        prefixIcon: Icon(icon, color: context.appGoldDeep),
        filled: true,
        fillColor: context.appPaper,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: context.appLine),
        ),
      ),
    );
  }

  Widget _mediaPicker({
    required String title,
    required int count,
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    return OutlinedButton.icon(
      onPressed: _uploading ? null : onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
        side: BorderSide(color: context.appLine),
        foregroundColor: context.appInk,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      icon: Icon(icon, color: context.appGoldDeep),
      label: Text(_uploading ? 'Uploading…' : '$title ($count)'),
    );
  }

  Future<void> _pickImages() async {
    final files = await _picker.pickMultiImage();
    if (files.isEmpty) return;
    setState(() => _uploading = true);
    try {
      for (final file in files) {
        final url = await _uploadFile(file);
        if (!mounted) return;
        setState(() => _imageUrls.add(url));
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not upload photos');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _pickVideo() async {
    final file = await _picker.pickVideo(source: ImageSource.gallery);
    if (file == null) return;
    setState(() => _uploading = true);
    try {
      final url = await _uploadFile(file);
      if (!mounted) return;
      setState(() => _videoUrls = [url]);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not upload video');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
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
    if (uploadUrl.isEmpty || publicUrl.isEmpty) {
      throw ApiException(0, 'Upload service returned an invalid response');
    }
    final bytes = await file.readAsBytes();
    final response = await http.put(
      Uri.parse(uploadUrl),
      headers: {'Content-Type': contentType},
      body: bytes,
    ).timeout(const Duration(seconds: 60));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, 'Upload failed');
    }
    return publicUrl;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final price = num.tryParse(_priceCtrl.text.trim().replaceAll(',', '')) ?? 0;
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
          final resolved = await _api.resolveLocationName(lat: _lat, long: _lng);
          subCounty = resolved['subCounty']?.toString() ?? '';
          district = resolved['district']?.toString() ?? '';
          location = resolved['locationName']?.toString() ??
              resolved['formattedAddress']?.toString() ??
              (subCounty.isNotEmpty ? subCounty : district);
        } catch (_) {}
      }
      if (location.isEmpty) location = 'Kampala';

      if (_isEditing) {
        final id = (widget.property?['id'] ?? widget.property?['propertyId'])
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
            'imageUrl': _imageUrls,
            'videoUrl': _videoUrls,
            'price': price,
            if (fee != null) 'brokerBookingFee': fee,
            'isAvailable': _isAvailable,
            'subCounty': subCounty,
            'district': district,
          },
        );
      } else {
        await _api.createProperty(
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
          imageUrl: _imageUrls,
          videoUrl: _videoUrls,
          lat: _lat,
          lng: _lng,
          subCounty: subCounty.isEmpty ? null : subCounty,
          district: district.isEmpty ? null : district,
        );
      }

      if (!mounted) return;
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not save the property');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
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
