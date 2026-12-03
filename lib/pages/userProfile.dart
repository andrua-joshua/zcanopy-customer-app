import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:zcanopy/pages/broker_bookings.dart';
import 'package:zcanopy/pages/editProfile.dart';
import 'package:zcanopy/pages/help.dart';
import 'package:zcanopy/pages/my_bookings.dart';
import 'package:zcanopy/pages/settings.dart';
import 'package:zcanopy/pages/subscriptionsPage.dart';
import 'package:zcanopy/pages/wallet.dart';
import 'package:zcanopy/services/auth_service.dart';
import 'package:zcanopy/services/broker_session.dart';
import 'package:zcanopy/services/gateway_api.dart';
import 'package:zcanopy/utils/auth_gate.dart';
import 'package:zcanopy/utils/currency.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _db = Hive.box('myStore');
  final _api = GatewayApi();
  String? _balance;
  bool _loading = false;
  bool _brokerChecked = false;

  static const _ivoryL = Color(0xFFF7F2E9);
  static const _ivoryD = Color(0xFF12100D);
  static const _paperL = Color(0xFFFFFDF8);
  static const _paperD = Color(0xFF1C1915);
  static const _inkL = Color(0xFF1E1B16);
  static const _inkD = Color(0xFFF3ECE0);
  static const _mutedL = Color(0xFF6B6457);
  static const _mutedD = Color(0xFFA59C8C);
  static const _lineL = Color(0xFFE5DCCB);
  static const _lineD = Color(0xFF2E2922);
  static const _gold = Color(0xFFC9A24A);
  static const _goldDeepL = Color(0xFF85621D);
  static const _goldDeepD = Color(0xFFDCBB6E);
  static const _champagneL = Color(0xFFEFE4CC);
  static const _champagneD = Color(0xFF2A241C);
  static const _night = Color(0xFF1E1B16);
  static const _danger = Color(0xFFB45454);

  @override
  void initState() {
    super.initState();
    AuthService.instance.addListener(_onAuthChanged);
    _loadWallet();
  }

  @override
  void dispose() {
    AuthService.instance.removeListener(_onAuthChanged);
    super.dispose();
  }

  void _onAuthChanged() {
    if (!mounted) return;
    if (!AuthService.instance.isSignedIn) _brokerChecked = false;
    setState(() => _balance = null);
    _loadWallet();
  }

  Future<void> _loadWallet() async {
    if (AuthService.instance.isSignedIn &&
        (!_brokerChecked || BrokerSession.instance.needsRefresh)) {
      _brokerChecked = true;
      await AuthService.instance.refreshBrokerSession();
    }
    final broker = BrokerSession.instance.hasBrokerAccount;
    if (!broker && !AuthService.instance.isSignedIn) return;
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final data = broker
          ? await _api.getBrokerWallet()
          : await _api.getCustomerWallet();
      final wallet = data['wallet'] is Map
          ? Map<String, dynamic>.from(data['wallet'] as Map)
          : data;
      final raw =
          wallet['balance'] ??
          wallet['availableBalance'] ??
          wallet['walletBalance'] ??
          data['balance'] ??
          0;
      if (mounted) setState(() => _balance = raw.toString());
    } catch (_) {
      if (mounted) setState(() => _balance = null);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signOut() async {
    await AuthService.instance.signOut();
    await BrokerSession.instance.signOut();
    if (mounted) setState(() {});
  }

  Future<void> _edit() async {
    if (!await ensureSignedIn(context)) return;
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ProfilePageEdit()),
    );
    if (mounted) setState(() {});
  }

  void _logoutDialog(bool dark) {
    final paper = dark ? _paperD : _paperL;
    final ink = dark ? _inkD : _inkL;
    final muted = dark ? _mutedD : _mutedL;
    final line = dark ? _lineD : _lineL;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: paper,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: line),
        ),
        title: Text(
          'Log out',
          style: GoogleFonts.playfairDisplay(
            color: ink,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: Text(
          'You\'ll need to sign in again to access your account.',
          style: TextStyle(color: muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: TextStyle(color: muted)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _danger,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              _signOut();
            },
            child: const Text('Log out'),
          ),
        ],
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
    final line = dark ? _lineD : _lineL;
    final goldDeep = dark ? _goldDeepD : _goldDeepL;
    final champagne = dark ? _champagneD : _champagneL;
    final broker = BrokerSession.instance.hasBrokerAccount;
    final signedIn = AuthService.instance.isSignedIn || broker;
    final name = broker
        ? BrokerSession.instance.displayName
        : signedIn
        ? AuthService.instance.displayName
        : 'Guest';
    final email = broker
        ? (BrokerSession.instance.email ?? '')
        : signedIn
        ? (AuthService.instance.email ?? '')
        : '';
    final photo = _db.get('photoURL') as String?;
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((e) => e.isNotEmpty)
        .take(2)
        .map((e) => e[0].toUpperCase())
        .join();

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 56, 20, 40),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  if (!signedIn) ...[
                    Text(
                      'Browsing as a guest',
                      style: TextStyle(
                        color: muted,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Sign in to save homes and book tours.',
                      style: GoogleFonts.playfairDisplay(
                        fontSize: 28,
                        fontWeight: FontWeight.w500,
                        height: 1.12,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Keep a shortlist across devices, unlock exact locations after booking, and message brokers directly.',
                      style: TextStyle(color: muted, fontSize: 15, height: 1.5),
                    ),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 48,
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: ink,
                                foregroundColor: bg,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              onPressed: () async {
                                await ensureSignedIn(context);
                                if (mounted) {
                                  setState(() {});
                                  _loadWallet();
                                }
                              },
                              child: const Text('Sign in'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: SizedBox(
                            height: 48,
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: ink,
                                side: BorderSide(color: line),
                                backgroundColor: paper,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              onPressed: () async {
                                await ensureSignedIn(context);
                                if (mounted) {
                                  setState(() {});
                                  _loadWallet();
                                }
                              },
                              child: const Text('Create account'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: _night,
                            shape: BoxShape.circle,
                            image: (photo != null && photo.isNotEmpty)
                                ? DecorationImage(
                                    image: NetworkImage(photo),
                                    fit: BoxFit.cover,
                                  )
                                : null,
                          ),
                          child: (photo == null || photo.isEmpty)
                              ? Center(
                                  child: Text(
                                    initials.isEmpty ? 'U' : initials,
                                    style: GoogleFonts.playfairDisplay(
                                      color: _gold,
                                      fontSize: 20,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                )
                              : null,
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.playfairDisplay(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w500,
                                  color: ink,
                                ),
                              ),
                              Text(
                                email,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: muted, fontSize: 13),
                              ),
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: champagne,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  broker ? 'Broker' : 'Customer',
                                  style: TextStyle(
                                    color: goldDeep,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!broker)
                          InkWell(
                            onTap: _edit,
                            borderRadius: BorderRadius.circular(999),
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: paper,
                                shape: BoxShape.circle,
                                border: Border.all(color: line),
                              ),
                              child: Icon(
                                Icons.edit_outlined,
                                size: 16,
                                color: ink,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 40),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Wallet & account',
                          style: GoogleFonts.playfairDisplay(
                            fontSize: 20,
                            fontWeight: FontWeight.w500,
                            color: ink,
                          ),
                        ),
                        GestureDetector(
                          onTap: _loadWallet,
                          child: Text(
                            'Refresh',
                            style: TextStyle(
                              color: goldDeep,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: paper,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: line),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: champagne,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  Icons.account_balance_wallet_outlined,
                                  size: 18,
                                  color: goldDeep,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  broker ? 'Broker wallet' : 'My wallet',
                                  style: TextStyle(color: muted, fontSize: 13),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          if (_loading)
                            const SizedBox(
                              height: 30,
                              child: Center(
                                child: CircularProgressIndicator(color: _gold),
                              ),
                            )
                          else
                            Text(
                              _balance == null
                                  ? '—'
                                  : formatUgx(
                                      num.tryParse(_balance ?? '') ?? 0,
                                    ),
                              style: GoogleFonts.playfairDisplay(
                                fontSize: 28,
                                fontWeight: FontWeight.w600,
                                color: ink,
                              ),
                            ),
                          const SizedBox(height: 6),
                          Text(
                            'Available balance',
                            style: TextStyle(color: muted, fontSize: 12),
                          ),
                          const SizedBox(height: 18),
                          SizedBox(
                            height: 42,
                            child: FilledButton(
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => WalletPage(broker: broker),
                                ),
                              ),
                              style: FilledButton.styleFrom(
                                backgroundColor: ink,
                                foregroundColor: bg,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: const Text('View wallet details'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 40),
                  Text(
                    signedIn ? 'Account' : 'App',
                    style: GoogleFonts.playfairDisplay(
                      fontSize: 20,
                      fontWeight: FontWeight.w500,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    decoration: BoxDecoration(
                      color: paper,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: line),
                    ),
                    child: Column(
                      children: [
                        if (signedIn)
                          _menuRow(
                            Icons.account_balance_wallet_outlined,
                            broker ? 'Wallet & escrow' : 'My wallet',
                            muted,
                            ink,
                            line,
                            () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => WalletPage(broker: broker),
                              ),
                            ),
                            showBorder: true,
                          ),
                        if (broker)
                          _menuRow(
                            Icons.calendar_month_outlined,
                            'Broker bookings',
                            muted,
                            ink,
                            line,
                            () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const BrokerBookingsPage(),
                              ),
                            ),
                            showBorder: true,
                          ),
                        if (broker)
                          _menuRow(
                            Icons.workspace_premium_outlined,
                            'Subscriptions',
                            muted,
                            ink,
                            line,
                            () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const SubscriptionPage(),
                              ),
                            ),
                            showBorder: true,
                          ),
                        if (signedIn && !broker)
                          _menuRow(
                            Icons.calendar_today_outlined,
                            'My bookings',
                            muted,
                            ink,
                            line,
                            () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const MyBookingsPage(),
                              ),
                            ),
                            showBorder: true,
                          ),
                        if (signedIn)
                          _menuRow(
                            Icons.settings_outlined,
                            'Settings',
                            muted,
                            ink,
                            line,
                            () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const SettingsPage(),
                              ),
                            ),
                            showBorder: true,
                          ),
                        _menuRow(
                          Icons.help_outline_rounded,
                          'Help centre',
                          muted,
                          ink,
                          line,
                          () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => HelpCenterPage()),
                          ),
                          showBorder: false,
                        ),
                      ],
                    ),
                  ),
                  if (signedIn) ...[
                    const SizedBox(height: 24),
                    TextButton.icon(
                      onPressed: () => _logoutDialog(dark),
                      icon: const Icon(
                        Icons.logout_rounded,
                        size: 16,
                        color: _danger,
                      ),
                      label: const Text(
                        'Log out',
                        style: TextStyle(
                          color: _danger,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      style: TextButton.styleFrom(
                        minimumSize: const Size.fromHeight(44),
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Center(
                    child: Text(
                      'Zcanopy v2.4.0',
                      style: TextStyle(color: muted, fontSize: 11),
                    ),
                  ),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _menuRow(
    IconData icon,
    String label,
    Color muted,
    Color ink,
    Color line,
    VoidCallback onTap, {
    required bool showBorder,
  }) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          border: showBorder ? Border(bottom: BorderSide(color: line)) : null,
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: muted),
            const SizedBox(width: 12),
            Expanded(
              child: Text(label, style: TextStyle(color: ink, fontSize: 15)),
            ),
            Icon(Icons.chevron_right, size: 16, color: muted),
          ],
        ),
      ),
    );
  }
}
