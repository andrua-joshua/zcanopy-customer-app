import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:zcanopy/services/auth_service.dart';
import 'package:zcanopy/services/gateway_api.dart';
import 'package:zcanopy/utils/theme_extensions.dart';

class HelpCenterPage extends StatefulWidget {
  const HelpCenterPage({super.key});

  @override
  State<HelpCenterPage> createState() => _HelpCenterPageState();
}

class _HelpCenterPageState extends State<HelpCenterPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _formKey = GlobalKey<FormState>();
  final _searchCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _subjectCtrl = TextEditingController();
  final _messageCtrl = TextEditingController();

  String _category = 'All';
  String _query = '';
  bool _isSending = false;

  static const List<String> _categories = [
    'All',
    'General',
    'Browsing',
    'Bookings',
    'Payments',
    'Account',
  ];

  static const List<Map<String, String>> _faqs = [
    {
      'category': 'General',
      'question': 'What is ZCanopy?',
      'answer':
          'ZCanopy helps you discover verified properties with video tours, '
              'book viewings and connect with trusted brokers — all in one place.',
    },
    {
      'category': 'General',
      'question': 'How do I get started?',
      'answer':
          'Browse the home screen or reels to explore listings. Sign in to save '
              'favourites, book tours and manage your activity.',
    },
    {
      'category': 'Browsing',
      'question': 'How do I search and filter properties?',
      'answer':
          'Use the search bar to look for a location or keyword, then open '
              'guided filters to narrow results by type, price and area.',
    },
    {
      'category': 'Browsing',
      'question': 'What are video tours?',
      'answer':
          'Video tours let you preview a property before booking. Swipe through '
              'the reels tab to watch short walkthroughs of available listings.',
    },
    {
      'category': 'Bookings',
      'question': 'How do I book a viewing?',
      'answer':
          'Open a property, choose your preferred date, and confirm the booking. '
              'You will find all your upcoming tours under My Bookings.',
    },
    {
      'category': 'Bookings',
      'question': 'How do I cancel a booking?',
      'answer':
          'Go to My Bookings, select the tour you want to cancel and follow the '
              'prompts. Refunds, where applicable, are handled per the listing terms.',
    },
    {
      'category': 'Payments',
      'question': 'How do I make a payment?',
      'answer':
          'Payments are made securely inside the app using your preferred '
              'mobile money or card method at checkout.',
    },
    {
      'category': 'Payments',
      'question': 'What is the tour booking fee?',
      'answer':
          'Some listings charge a small fee to confirm a viewing. The exact '
              'amount is shown before you complete a booking.',
    },
    {
      'category': 'Account',
      'question': 'How do I edit my profile?',
      'answer':
          'Open your profile and tap Edit profile to update your name, email and '
              'phone number.',
    },
    {
      'category': 'Account',
      'question': 'How do I delete my account?',
      'answer':
          'Send us a message using the Contact us tab and our support team will '
              'help you close your account.',
    },
  ];

  List<Map<String, String>> get _filteredFaqs {
    final query = _query.trim().toLowerCase();
    return _faqs.where((faq) {
      final matchesCategory = _category == 'All' || faq['category'] == _category;
      if (!matchesCategory) return false;
      if (query.isEmpty) return true;
      final haystack =
          '${faq['question']} ${faq['answer']}'.toLowerCase();
      return haystack.contains(query);
    }).toList();
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _prefillFromSession();
  }

  void _prefillFromSession() {
    final auth = AuthService.instance;
    if (!auth.isSignedIn) return;
    final name = auth.displayName;
    if (name.isNotEmpty && name != 'Guest User') _nameCtrl.text = name;
    _emailCtrl.text = auth.email ?? '';
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchCtrl.dispose();
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _subjectCtrl.dispose();
    _messageCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendMessage() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _isSending = true);

    final store = Hive.box('myStore');
    final subject = _subjectCtrl.text.trim();
    final message = _messageCtrl.text.trim();
    final content = subject.isEmpty
        ? message
        : '$subject\n$message';

    try {
      await GatewayApi().submitFeedback(
        email: _emailCtrl.text.trim(),
        phone:
            AuthService.instance.phoneNumber ??
                store.get('phoneNumber')?.toString() ??
                '',
        content: content,
      );
      if (!mounted) return;
      _nameCtrl.clear();
      _subjectCtrl.clear();
      _messageCtrl.clear();
      _prefillFromSession();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text("Message sent. We'll get back to you shortly."),
          backgroundColor: context.appSage,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: context.appNight,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Could not send. Please try again.'),
          backgroundColor: context.appNight,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appIvory,
      appBar: AppBar(
        backgroundColor: context.appIvory,
        foregroundColor: context.appInk,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Help Center',
          style: TextStyle(
            color: context.appInk,
            fontWeight: FontWeight.w600,
          ),
        ),
        bottom: TabBar(
          controller: _tabController,
          dividerColor: Colors.transparent,
          indicatorColor: context.appGoldDeep,
          indicatorWeight: 2.5,
          labelColor: context.appInk,
          unselectedLabelColor: context.appMuted,
          labelStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
          tabs: const [
            Tab(text: 'FAQ'),
            Tab(text: 'Contact us'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [_buildFaqTab(), _buildContactTab()],
      ),
    );
  }

  Widget _buildFaqTab() {
    final results = _filteredFaqs;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (value) => setState(() => _query = value),
            style: TextStyle(color: context.appInk),
            decoration: InputDecoration(
              hintText: 'Search help topics',
              hintStyle: TextStyle(color: context.appMuted),
              prefixIcon: Icon(
                Icons.search,
                color: context.appGoldDeep,
              ),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      icon: Icon(Icons.close, color: context.appMuted),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _query = '');
                      },
                    ),
              filled: true,
              fillColor: context.appPaper,
              contentPadding: const EdgeInsets.symmetric(vertical: 4),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: context.appLine),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: context.appLine),
              ),
            ),
          ),
        ),
        SizedBox(
          height: 48,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            itemCount: _categories.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final category = _categories[index];
              final selected = _category == category;
              return ChoiceChip(
                label: Text(category),
                selected: selected,
                onSelected: (_) => setState(() => _category = category),
                labelStyle: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: selected ? context.appPaper : context.appMuted,
                ),
                backgroundColor: context.appPaper,
                selectedColor: context.appNight,
                side: BorderSide(
                  color: selected ? context.appNight : context.appLine,
                ),
                showCheckmark: false,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              );
            },
          ),
        ),
        Expanded(
          child: results.isEmpty
              ? _buildEmptyState()
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  itemCount: results.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) =>
                      _buildFaqCard(results[index]),
                ),
        ),
      ],
    );
  }

  Widget _buildFaqCard(Map<String, String> faq) {
    return Container(
      decoration: BoxDecoration(
        color: context.appPaper,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.appLine),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          iconColor: context.appGoldDeep,
          collapsedIconColor: context.appMuted,
          title: Text(
            faq['question']!,
            style: TextStyle(
              color: context.appInk,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                faq['answer']!,
                style: TextStyle(
                  color: context.appMuted,
                  fontSize: 13.5,
                  height: 1.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.search_off_rounded,
              size: 46,
              color: context.appLine,
            ),
            const SizedBox(height: 12),
            Text(
              'No matching answers',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: context.appInk,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Try a different keyword, or reach out on the Contact us tab.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: context.appMuted),
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () {
                _searchCtrl.clear();
                setState(() {
                  _query = '';
                  _category = 'All';
                });
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: context.appGoldDeep,
                side: BorderSide(color: context.appLine),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text('Reset filters'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContactTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: context.appChampagne,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.appGoldDeep.withValues(alpha: 0.2)),
          ),
          child: Row(
            children: [
              Container(
                height: 42,
                width: 42,
                decoration: BoxDecoration(
                  color: context.appPaper,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.support_agent_rounded,
                  color: context.appGoldDeep,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'We’re here to help',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: context.appInk,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Send us a message and our team will get back to you soon.',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: context.appMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Form(
          key: _formKey,
          child: Column(
            children: [
              _contactField(
                controller: _nameCtrl,
                label: 'Your name',
                icon: Icons.person_outline,
                validator: (value) =>
                    value == null || value.trim().isEmpty
                        ? 'Enter your name'
                        : null,
              ),
              const SizedBox(height: 12),
              _contactField(
                controller: _emailCtrl,
                label: 'Email address',
                icon: Icons.email_outlined,
                keyboard: TextInputType.emailAddress,
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (text.isEmpty) return 'Enter your email';
                  if (!text.contains('@')) return 'Enter a valid email';
                  return null;
                },
              ),
              const SizedBox(height: 12),
              _contactField(
                controller: _subjectCtrl,
                label: 'Subject',
                icon: Icons.tag_outlined,
                validator: (value) =>
                    value == null || value.trim().isEmpty
                        ? 'Enter a subject'
                        : null,
              ),
              const SizedBox(height: 12),
              _contactField(
                controller: _messageCtrl,
                label: 'Message',
                icon: Icons.chat_bubble_outline,
                maxLines: 5,
                validator: (value) =>
                    value == null || value.trim().isEmpty
                        ? 'Enter your message'
                        : null,
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _isSending ? null : _sendMessage,
                  style: FilledButton.styleFrom(
                    backgroundColor: context.appNight,
                    foregroundColor: context.appGold,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: _isSending
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.send_rounded, size: 18),
                  label: Text(_isSending ? 'Sending…' : 'Send message'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _contactField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    TextInputType? keyboard,
    int maxLines = 1,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboard,
      maxLines: maxLines,
      validator: validator,
      style: TextStyle(color: context.appInk),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: context.appGoldDeep),
        filled: true,
        fillColor: context.appPaper,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: context.appLine),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: context.appLine),
        ),
        errorStyle: TextStyle(fontSize: 11, color: Colors.red.shade600),
      ),
    );
  }
}
