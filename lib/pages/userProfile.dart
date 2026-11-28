import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:zcanopy/pages/editProfile.dart';
import 'package:zcanopy/pages/help.dart';
import 'package:zcanopy/pages/itemDetails.dart';
import 'package:zcanopy/pages/my_bookings.dart';
import 'package:zcanopy/pages/settings.dart';
import 'package:zcanopy/services/auth_service.dart';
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
  List<Map<String, dynamic>> _saved = [];
  bool _loading = false;

  static const _ivoryL = Color(0xFFF7F2E9); static const _ivoryD = Color(0xFF12100D);
  static const _paperL = Color(0xFFFFFDF8); static const _paperD = Color(0xFF1C1915);
  static const _inkL = Color(0xFF1E1B16); static const _inkD = Color(0xFFF3ECE0);
  static const _mutedL = Color(0xFF6B6457); static const _mutedD = Color(0xFFA59C8C);
  static const _lineL = Color(0xFFE5DCCB); static const _lineD = Color(0xFF2E2922);
  static const _gold = Color(0xFFC9A24A); static const _goldDeepL = Color(0xFF85621D); static const _goldDeepD = Color(0xFFDCBB6E);
  static const _champagneL = Color(0xFFEFE4CC); static const _champagneD = Color(0xFF2A241C);
  static const _night = Color(0xFF1E1B16); static const _danger = Color(0xFFB45454);

  @override
  void initState() { super.initState(); _loadSaved(); }

  Map<String, dynamic> _normalizeSaved(Map<String, dynamic> raw) {
    final m = Map<String, dynamic>.from(raw);
    final prop = raw['property'] is Map ? Map<String, dynamic>.from(raw['property'] as Map) : null;
    final src = prop ?? m;
    // favorite entity fields -> property-like fields
    m['id'] = (src['id'] ?? src['propertyId'] ?? m['propertyId'] ?? m['id'] ?? '').toString();
    m['name'] = (src['name'] ?? src['title'] ?? src['propertyTitle'] ?? m['propertyTitle'] ?? m['name'] ?? m['title'] ?? 'Property').toString();
    m['title'] = m['name'];
    m['location'] = (src['location'] ?? src['propertyLocation'] ?? src['subCounty'] ?? m['propertyLocation'] ?? m['location'] ?? '').toString();
    m['subCounty'] = (src['subCounty'] ?? m['subCounty'] ?? '').toString();
    m['district'] = (src['district'] ?? m['district'] ?? '').toString();
    final img = src['imageUrl'] ?? src['image'] ?? src['photo'] ?? m['imageUrl'] ?? m['image'];
    if (img is List) {
      m['imageUrl'] = img;
      m['image'] = img.isNotEmpty ? img.first.toString() : '';
    } else {
      final s = (img ?? '').toString();
      m['image'] = s;
      m['imageUrl'] = s.isNotEmpty ? [s] : [];
    }
    m['price'] = src['price'] ?? m['price'];
    m['brokerCode'] = (src['brokerCode'] ?? m['brokerCode'] ?? '').toString();
    m['brokerName'] = (src['brokerName'] ?? m['brokerName'] ?? '').toString();
    return m;
  }

  Future<void> _loadSaved() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      if (AuthService.instance.isSignedIn) {
        final data = await _api.getFavorites(page: 1, limit: 20);
        final raw = data['favourites'] ?? data['favorites'] ?? data['properties'];
        final list = raw is List
            ? raw.whereType<Map>().map((e) => _normalizeSaved(Map<String, dynamic>.from(e))).toList()
            : <Map<String, dynamic>>[];
        if (mounted) setState(() => _saved = list);
      } else {
        final ids = (_db.get('savedProperties', defaultValue: <String>[]) as List).map((e) => e.toString()).toSet();
        final cached = (_db.get('cachedProperties', defaultValue: <dynamic>[]) as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e));
        final list = cached
            .where((p) => ids.contains((p['id'] ?? p['propertyId'] ?? '').toString()))
            .map(_normalizeSaved)
            .toList();
        if (mounted) setState(() => _saved = list);
      }
    } catch (_) {} finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signOut() async { await AuthService.instance.signOut(); if (mounted) setState(() {}); }

  Future<void> _edit() async {
    if (!await ensureSignedIn(context)) return;
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ProfilePageEdit()));
    if (mounted) setState(() {});
  }

  void _logoutDialog(bool dark) {
    final paper = dark ? _paperD : _paperL; final ink = dark ? _inkD : _inkL; final muted = dark ? _mutedD : _mutedL; final line = dark ? _lineD : _lineL;
    showDialog(context: context, builder: (ctx) => AlertDialog(
      backgroundColor: paper, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: line)),
      title: Text('Log out', style: GoogleFonts.playfairDisplay(color: ink, fontWeight: FontWeight.w600)),
      content: Text('You\'ll need to sign in again to access your account.', style: TextStyle(color: muted)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Cancel', style: TextStyle(color: muted))),
        FilledButton(style: FilledButton.styleFrom(backgroundColor: _danger, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))), onPressed: () { Navigator.pop(ctx); _signOut(); }, child: const Text('Log out')),
      ],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = dark ? _ivoryD : _ivoryL; final paper = dark ? _paperD : _paperL; final ink = dark ? _inkD : _inkL;
    final muted = dark ? _mutedD : _mutedL; final line = dark ? _lineD : _lineL; final goldDeep = dark ? _goldDeepD : _goldDeepL;
    final champagne = dark ? _champagneD : _champagneL;
    final signedIn = AuthService.instance.isSignedIn;
    final name = signedIn ? AuthService.instance.displayName : 'Guest';
    final email = signedIn ? (AuthService.instance.email ?? '') : '';
    final photo = _db.get('photoURL') as String?;
    final initials = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).take(2).map((e) => e[0].toUpperCase()).join();

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(child: CustomScrollView(slivers: [
        SliverPadding(padding: const EdgeInsets.fromLTRB(20, 56, 20, 40), sliver: SliverList(delegate: SliverChildListDelegate([
          if (!signedIn) ...[
            Text('Browsing as a guest', style: TextStyle(color: muted, fontSize: 13, fontWeight: FontWeight.w500)),
            const SizedBox(height: 8),
            Text('Sign in to save homes and book tours.', style: GoogleFonts.playfairDisplay(fontSize: 28, fontWeight: FontWeight.w500, height: 1.12, color: ink)),
            const SizedBox(height: 12),
            Text('Keep a shortlist across devices, unlock exact locations after booking, and message brokers directly.', style: TextStyle(color: muted, fontSize: 15, height: 1.5)),
            const SizedBox(height: 24),
            Row(children: [
              Expanded(child: SizedBox(height: 48, child: FilledButton(style: FilledButton.styleFrom(backgroundColor: ink, foregroundColor: bg, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))), onPressed: () async { await ensureSignedIn(context); if (mounted) { setState(() {}); _loadSaved(); } }, child: const Text('Sign in')))),
              const SizedBox(width: 8),
              Expanded(child: SizedBox(height: 48, child: OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: ink, side: BorderSide(color: line), backgroundColor: paper, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))), onPressed: () async { await ensureSignedIn(context); if (mounted) { setState(() {}); _loadSaved(); } }, child: const Text('Create account')))),
            ]),
          ] else ...[
            Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Container(width: 64, height: 64, decoration: BoxDecoration(color: _night, shape: BoxShape.circle, image: (photo != null && photo.isNotEmpty) ? DecorationImage(image: NetworkImage(photo), fit: BoxFit.cover) : null),
                child: (photo == null || photo.isEmpty) ? Center(child: Text(initials.isEmpty ? 'U' : initials, style: GoogleFonts.playfairDisplay(color: _gold, fontSize: 20, fontWeight: FontWeight.w600))) : null),
              const SizedBox(width: 16),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.playfairDisplay(fontSize: 24, fontWeight: FontWeight.w500, color: ink)),
                Text(email, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: muted, fontSize: 13)),
                const SizedBox(height: 6),
                Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2), decoration: BoxDecoration(color: champagne, borderRadius: BorderRadius.circular(999)), child: Text('Customer', style: TextStyle(color: goldDeep, fontSize: 11, fontWeight: FontWeight.w500))),
              ])),
              InkWell(onTap: _edit, borderRadius: BorderRadius.circular(999), child: Container(width: 40, height: 40, decoration: BoxDecoration(color: paper, shape: BoxShape.circle, border: Border.all(color: line)), child: Icon(Icons.edit_outlined, size: 16, color: ink))),
            ]),
            const SizedBox(height: 40),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Row(children: [Text('Saved homes', style: GoogleFonts.playfairDisplay(fontSize: 20, fontWeight: FontWeight.w500, color: ink)), if (_saved.isNotEmpty) Padding(padding: const EdgeInsets.only(left: 8), child: Text('${_saved.length}', style: TextStyle(color: muted, fontSize: 14)))]),
              if (_saved.isNotEmpty) GestureDetector(onTap: _loadSaved, child: Text('Refresh', style: TextStyle(color: goldDeep, fontSize: 13, fontWeight: FontWeight.w500))),
            ]),
            const SizedBox(height: 16),
            if (_loading)
              const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator(color: _gold)))
            else if (_saved.isEmpty)
              Container(padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32), decoration: BoxDecoration(border: Border.all(color: line, style: BorderStyle.solid), borderRadius: BorderRadius.circular(16)),
                child: Column(children: [
                  Icon(Icons.favorite_border, color: goldDeep, size: 20),
                  const SizedBox(height: 8),
                  Text('No saved homes yet', style: TextStyle(color: ink, fontSize: 15, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text('Tap the heart on any listing to keep it here.', textAlign: TextAlign.center, style: TextStyle(color: muted, fontSize: 13)),
                ]))
            else
              GridView.builder(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), itemCount: _saved.length > 4 ? 4 : _saved.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, childAspectRatio: 0.72, crossAxisSpacing: 16, mainAxisSpacing: 16),
                itemBuilder: (_, i) {
                  final p = _saved[i];
                  final img = (p['imageUrl'] is List && (p['imageUrl'] as List).isNotEmpty) ? (p['imageUrl'] as List).first.toString() : (p['image'] ?? p['photo'] ?? '').toString();
                  final title = (p['name'] ?? p['title'] ?? 'Property').toString();
                  final area = (p['location'] ?? p['subCounty'] ?? '').toString();
                  return GestureDetector(onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PropertyDetailsPage(property: p))), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: Stack(children: [
                      ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.network(img, width: double.infinity, height: double.infinity, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: champagne))),
                      Positioned(top: 8, right: 8, child: Container(width: 28, height: 28, decoration: BoxDecoration(color: paper.withValues(alpha: 0.9), shape: BoxShape.circle), child: const Icon(Icons.favorite, size: 14, color: _danger))),
                    ])),
                    const SizedBox(height: 8),
                    Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontSize: 14, fontWeight: FontWeight.w600, height: 1.25)),
                    const SizedBox(height: 2),
                    Row(children: [Icon(Icons.location_on_outlined, size: 12, color: muted), const SizedBox(width: 2), Expanded(child: Text(area, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: muted, fontSize: 12)))]),
                    Text(formatUgx(p['price']), style: TextStyle(color: ink, fontSize: 14, fontWeight: FontWeight.w600)),
                  ]));
                }),
          ],
          const SizedBox(height: 40),
          Text(signedIn ? 'Account' : 'App', style: GoogleFonts.playfairDisplay(fontSize: 20, fontWeight: FontWeight.w500, color: ink)),
          const SizedBox(height: 12),
          Container(decoration: BoxDecoration(color: paper, borderRadius: BorderRadius.circular(16), border: Border.all(color: line)), child: Column(children: [
            if (signedIn) _menuRow(Icons.calendar_today_outlined, 'My bookings', muted, ink, line, () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MyBookingsPage())), showBorder: true),
            if (signedIn) _menuRow(Icons.settings_outlined, 'Settings', muted, ink, line, () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsPage())), showBorder: true),
            _menuRow(Icons.help_outline_rounded, 'Help centre', muted, ink, line, () => Navigator.push(context, MaterialPageRoute(builder: (_) => HelpCenterPage())), showBorder: false),
          ])),
          if (signedIn) ...[
            const SizedBox(height: 24),
            TextButton.icon(onPressed: () => _logoutDialog(dark), icon: const Icon(Icons.logout_rounded, size: 16, color: _danger), label: const Text('Log out', style: TextStyle(color: _danger, fontWeight: FontWeight.w500)), style: TextButton.styleFrom(minimumSize: const Size.fromHeight(44))),
          ],
          const SizedBox(height: 24),
          Center(child: Text('Zcanopy v2.4.0', style: TextStyle(color: muted, fontSize: 11))),
        ]))),
      ])),
    );
  }

  Widget _menuRow(IconData icon, String label, Color muted, Color ink, Color line, VoidCallback onTap, {required bool showBorder}) {
    return InkWell(onTap: onTap, child: Container(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), decoration: BoxDecoration(border: showBorder ? Border(bottom: BorderSide(color: line)) : null), child: Row(children: [
      Icon(icon, size: 18, color: muted), const SizedBox(width: 12), Expanded(child: Text(label, style: TextStyle(color: ink, fontSize: 15))), Icon(Icons.chevron_right, size: 16, color: muted),
    ])));
  }
}
