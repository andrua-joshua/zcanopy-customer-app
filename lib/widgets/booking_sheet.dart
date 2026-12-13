import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:zcanopy/pages/my_bookings.dart';
import 'package:zcanopy/utils/currency.dart';
import 'package:zcanopy/utils/phone.dart';
import 'package:zcanopy/utils/theme_extensions.dart';

class BookingSheetResult {
  const BookingSheetResult({
    required this.success,
    this.bookingCode = '',
    this.message = '',
  });

  final bool success;
  final String bookingCode;
  final String message;
}

/// Stepped booking flow in a single scroll-controlled bottom sheet:
/// 1. Your details → 2. Tour schedule → 3. Review & pay → processing → done.
///
/// Mirrors the backend contract `POST /api/customer/bookings` (CreateCustomerBooking):
/// the broker's tour fee is charged to the customer's phone through a Mobile
/// Money prompt and held in escrow for one day (auto-refund if it lapses).
class BookingSheet {
  static Future<BookingSheetResult?> show(
    BuildContext context, {
    required Map<String, dynamic> property,
    String? initialName,
    String? initialPhone,
    String? initialEmail,
    required Future<BookingSheetResult> Function({
      required String name,
      required String phone,
      required String email,
      required String dateIso,
      required double amount,
    }) onSubmit,
  }) {
    return showModalBottomSheet<BookingSheetResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _BookingFlow(
        property: property,
        initialName: initialName,
        initialPhone: initialPhone,
        initialEmail: initialEmail,
        onSubmit: onSubmit,
      ),
    );
  }
}

enum _Stage { details, schedule, review, processing, done }

const List<String> _stageTitles = ['Your details', 'Tour schedule', 'Review & pay'];

class _TimeSlot {
  const _TimeSlot(this.label, this.icon, this.hour);
  final String label;
  final IconData icon;
  final int hour;
}

const List<_TimeSlot> _slots = [
  _TimeSlot('Morning', Icons.wb_sunny_outlined, 10),
  _TimeSlot('Midday', Icons.wb_twilight_outlined, 13),
  _TimeSlot('Evening', Icons.nightlight_outlined, 16),
];

class _BookingFlow extends StatefulWidget {
  const _BookingFlow({
    required this.property,
    required this.initialName,
    required this.initialPhone,
    required this.initialEmail,
    required this.onSubmit,
  });

  final Map<String, dynamic> property;
  final String? initialName;
  final String? initialPhone;
  final String? initialEmail;
  final Future<BookingSheetResult> Function({
    required String name,
    required String phone,
    required String email,
    required String dateIso,
    required double amount,
  }) onSubmit;

  @override
  State<_BookingFlow> createState() => _BookingFlowState();
}

class _BookingFlowState extends State<_BookingFlow> {
  final _detailsForm = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _emailCtrl;

  _Stage _stage = _Stage.details;
  int _slotIndex = 0;
  DateTime _day = DateTime.now();
  String? _error;
  BookingSheetResult? _result;

  double get _fee {
    final raw = widget.property['bookingFee'];
    return raw is num
        ? raw.toDouble()
        : double.tryParse(raw?.toString() ?? '') ?? 0;
  }

  String get _propertyName =>
      widget.property['name']?.toString() ?? 'Property';

  @override
  void initState() {
    super.initState();
    final name = [
      widget.initialName ?? '',
    ].where((p) => p.trim().isNotEmpty).join(' ').trim();
    _nameCtrl = TextEditingController(text: name);
    _phoneCtrl = TextEditingController(
      text: normalizeUgandaPhone(widget.initialPhone) ?? widget.initialPhone ?? '',
    );
    _emailCtrl = TextEditingController(text: widget.initialEmail ?? '');
    final now = DateTime.now();
    if (now.hour >= 16) {
      _slotIndex = 2;
    } else if (now.hour >= 12) {
      _slotIndex = 1;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    super.dispose();
  }

  String get _dateIso {
    final slot = _slots[_slotIndex];
    return DateTime(_day.year, _day.month, _day.day, slot.hour).toIso8601String();
  }

  void _go(_Stage stage, {String? error}) {
    FocusScope.of(context).unfocus();
    setState(() {
      _stage = stage;
      _error = error;
    });
  }

  void _back() {
    if (_stage == _Stage.review) {
      _go(_Stage.schedule);
    } else if (_stage == _Stage.schedule) {
      _go(_Stage.details);
    } else {
      Navigator.pop(context);
    }
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: now,
      lastDate: now.add(const Duration(days: 30)),
      helpText: 'Choose a viewing day',
    );
    if (picked == null) return;
    final day = DateTime(picked.year, picked.month, picked.day);
    setState(() {
      _day = day;
      if (day.isAtSameMomentAs(DateTime(now.year, now.month, now.day)) &&
          now.hour >= 16) {
        _slotIndex = 2;
      }
    });
  }

  Future<void> _submit() async {
    _go(_Stage.processing);
    final result = await widget.onSubmit(
      name: _nameCtrl.text.trim(),
      phone: normalizeUgandaPhone(_phoneCtrl.text) ?? _phoneCtrl.text.trim(),
      email: _emailCtrl.text.trim(),
      dateIso: _dateIso,
      amount: _fee,
    );
    if (!mounted) return;
    if (result.success) {
      setState(() {
        _result = result;
        _stage = _Stage.done;
        _error = null;
      });
    } else {
      _go(_Stage.review, error: result.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _stage != _Stage.processing,
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.92,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: context.appPaper,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(top: BorderSide(color: context.appLine)),
            ),
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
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
                const SizedBox(height: 14),
                if (_stage == _Stage.done)
                  _buildDone()
                else
                  _buildHeader(),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(top: 16),
                    child: switch (_stage) {
                      _Stage.details => _buildDetails(),
                      _Stage.schedule => _buildSchedule(),
                      _Stage.review => _buildReview(),
                      _Stage.processing => _buildProcessing(),
                      _Stage.done => const SizedBox.shrink(),
                    },
                  ),
                ),
                if (_stage != _Stage.done && _stage != _Stage.processing)
                  _buildActions(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  int get _stageIndex => switch (_stage) {
    _Stage.details => 0,
    _Stage.schedule => 1,
    _Stage.review || _Stage.processing => 2,
    _Stage.done => 3,
  };

  Widget _buildHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (_stageIndex > 0)
              IconButton(
                onPressed: _back,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                icon: Icon(Icons.arrow_back_rounded, color: context.appInk),
              ),
            if (_stageIndex > 0) const SizedBox(width: 8),
            Expanded(
              child: Text(
                _stage == _Stage.processing
                    ? 'Confirm your booking'
                    : _stageTitles[_stageIndex],
                style: GoogleFonts.playfairDisplay(
                  color: context.appInk,
                  fontSize: 21,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            IconButton(
              onPressed: () => Navigator.pop(context),
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.close_rounded, color: context.appMuted),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: List.generate(3, (i) {
            final active = i <= _stageIndex;
            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: i < 2 ? 6 : 0),
                child: Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: active ? context.appGoldDeep : context.appLine,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            );
          }),
        ),
      ],
    );
  }

  Widget _errorBanner() {
    if (_error == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.red.shade200),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 18, color: Colors.red.shade700),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _error!,
              style: TextStyle(color: Colors.red.shade900, fontSize: 13, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDecoration(String label, IconData icon, {String? helper}) {
    return InputDecoration(
      labelText: label,
      helperText: helper,
      helperMaxLines: 2,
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
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: context.appGoldDeep),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Colors.redAccent),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Colors.redAccent),
      ),
    );
  }

  Widget _buildDetails() {
    return Form(
      key: _detailsForm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _summaryCard(compact: true),
          const SizedBox(height: 18),
          TextFormField(
            controller: _nameCtrl,
            textCapitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.name],
            validator: (value) {
              final text = value?.trim() ?? '';
              if (text.isEmpty) return 'Enter your full name — brokers see it on the booking.';
              if (text.length < 2) return 'That name looks too short.';
              return null;
            },
            decoration: _inputDecoration('Full name', Icons.person_outline),
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _phoneCtrl,
            keyboardType: TextInputType.phone,
            autofillHints: const [AutofillHints.telephoneNumber],
            validator: (value) {
              if (normalizeUgandaPhone(value) == null) {
                return 'Enter a valid number, e.g. 0701234567 or +256701234567.';
              }
              return null;
            },
            onChanged: (value) {
              final normalized = normalizeUgandaPhone(value);
              if (normalized != null &&
                  !value.trim().startsWith('+') &&
                  value.trim().length >= 9) {
                _phoneCtrl.value = TextEditingValue(
                  text: normalized,
                  selection: TextSelection.collapsed(offset: normalized.length),
                );
              }
            },
            decoration: _inputDecoration(
              'Mobile money number',
              Icons.phone_outlined,
              helper: 'The tour fee is charged to this number via an MTN prompt.',
            ),
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _emailCtrl,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            validator: (value) {
              final text = value?.trim() ?? '';
              if (text.isEmpty) return null;
              if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(text)) {
                return 'Enter a valid email or leave it blank.';
              }
              return null;
            },
            decoration: _inputDecoration(
              'Email (optional)',
              Icons.mail_outline,
              helper: 'For your booking confirmation receipt.',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSchedule() {
    final now = DateTime.now();
    final isToday = _day.year == now.year && _day.month == now.month && _day.day == now.day;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'When do you want to view $_propertyName?',
          style: TextStyle(
            color: context.appInk,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Your broker will confirm the exact meeting point with you.',
          style: TextStyle(color: context.appMuted, fontSize: 13),
        ),
        const SizedBox(height: 16),
        InkWell(
          onTap: _pickDay,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: context.appIvory,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: context.appLine),
            ),
            child: Row(
              children: [
                Icon(Icons.calendar_month_outlined, color: context.appGoldDeep),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    formatTourDate(_day),
                    style: TextStyle(
                      color: context.appInk,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(Icons.edit_calendar_outlined, color: context.appMuted),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: List.generate(_slots.length, (i) {
            final slot = _slots[i];
            final selected = i == _slotIndex;
            final disabled = isToday &&
                slot.hour <= now.hour &&
                !(slot.hour == 16 && now.hour < 16);
            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: i < _slots.length - 1 ? 10 : 0),
                child: InkWell(
                  onTap: disabled ? null : () => setState(() => _slotIndex = i),
                  borderRadius: BorderRadius.circular(14),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
                    decoration: BoxDecoration(
                      color: selected ? context.appChampagne : context.appIvory,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: selected ? context.appGoldDeep : context.appLine,
                        width: selected ? 1.4 : 1,
                      ),
                    ),
                    child: Column(
                      children: [
                        Icon(
                          slot.icon,
                          size: 20,
                          color: disabled
                              ? context.appLine
                              : (selected ? context.appGoldDeep : context.appMuted),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          slot.label,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                            color: disabled
                                ? context.appLine
                                : (selected ? context.appInk : context.appMuted),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 8),
        Text(
          'Pick a slot around your visit. Mornings fill up first with site visits.',
          style: TextStyle(color: context.appMuted, fontSize: 12),
        ),
      ],
    );
  }

  Widget _summaryCard({bool compact = false}) {
    final price = widget.property['price'];
    final priceNum = price is num
        ? price.toDouble()
        : double.tryParse(price?.toString() ?? '');
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.appIvory,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.appLine),
      ),
      child: Column(
        children: [
          _row('Property', _propertyName),
          if (!compact && widget.property['type'] != null)
            _row('Type', widget.property['type'].toString()),
          if (!compact && widget.property['location'] != null)
            _row('Location', widget.property['location'].toString()),
          if (!compact && priceNum != null && priceNum > 0)
            _row('Asking price', formatUgx(priceNum)),
          if (widget.property['brokerName'] != null)
            _row('Broker', widget.property['brokerName'].toString()),
          _row(
            'Tour booking fee',
            formatUgx(_fee),
            emphasize: true,
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value, {bool emphasize = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 116,
            child: Text(
              label,
              style: TextStyle(color: context.appMuted, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: emphasize ? context.appGoldDeep : context.appInk,
                fontSize: emphasize ? 15 : 13.5,
                fontWeight: emphasize ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReview() {
    final slot = _slots[_slotIndex];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _errorBanner(),
        _summaryCard(),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.appIvory,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.appLine),
          ),
          child: Column(
            children: [
              _row('Tour date', '${formatTourDate(_day)}, ${slot.label} (~${slot.hour}:00)'),
              _row('Booked by', _nameCtrl.text.trim()),
              _row(
                'Charged to',
                normalizeUgandaPhone(_phoneCtrl.text) ?? _phoneCtrl.text.trim(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _infoNote(
          Icons.lock_outline,
          'Escrow protection: ${formatUgx(_fee)} is charged to your Mobile Money and '
              'held by ZCanopy — not the broker. It is refunded automatically if the '
              'escrow window lapses without a viewing.',
        ),
        const SizedBox(height: 8),
        _infoNote(
          Icons.smartphone_outlined,
          'Approve the MTN Mobile Money prompt on ${normalizeUgandaPhone(_phoneCtrl.text) ?? _phoneCtrl.text.trim()} '
              'to complete your booking.',
        ),
      ],
    );
  }

  Widget _infoNote(IconData icon, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 17, color: context.appSage),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(color: context.appMuted, fontSize: 12.5, height: 1.4),
          ),
        ),
      ],
    );
  }

  Widget _buildProcessing() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Column(
        children: [
          SizedBox(
            width: 44,
            height: 44,
            child: CircularProgressIndicator(color: context.appGoldDeep, strokeWidth: 3),
          ),
          const SizedBox(height: 20),
          Text(
            'Waiting for your approval',
            style: TextStyle(
              color: context.appInk,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Check your phone for an MTN Mobile Money prompt of ${formatUgx(_fee)} '
                'and enter your PIN.\nThis can take up to 2 minutes — keep this screen open.',
            textAlign: TextAlign.center,
            style: TextStyle(color: context.appMuted, fontSize: 13, height: 1.45),
          ),
        ],
      ),
    );
  }

  Widget _buildDone() {
    final result = _result;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 6),
        CircleAvatar(
          radius: 30,
          backgroundColor: context.appSageSoft,
          child: Icon(Icons.check_circle_outline, size: 34, color: context.appSage),
        ),
        const SizedBox(height: 16),
        Text(
          'Booking confirmed',
          textAlign: TextAlign.center,
          style: GoogleFonts.playfairDisplay(
            color: context.appInk,
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Your ${formatUgx(_fee)} tour fee is held securely. '
              'The broker has been notified and will contact you.',
          textAlign: TextAlign.center,
          style: TextStyle(color: context.appMuted, fontSize: 13, height: 1.4),
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: context.appChampagne,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.appGoldDeep.withOpacity(0.35)),
          ),
          child: Column(
            children: [
              Text(
                'BOOKING CODE',
                style: TextStyle(
                  color: context.appGoldDeep,
                  fontSize: 11,
                  letterSpacing: 1.4,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                (result?.bookingCode.isNotEmpty ?? false) ? result!.bookingCode : '—',
                style: GoogleFonts.playfairDisplay(
                  color: context.appInk,
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Show this code at your tour · ${formatTourDate(_day)}, ${_slots[_slotIndex].label}',
                textAlign: TextAlign.center,
                style: TextStyle(color: context.appMuted, fontSize: 12),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: () {
            Navigator.pop(context, result);
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const MyBookingsPage()),
            );
          },
          icon: const Icon(Icons.receipt_long_outlined, size: 18),
          label: const Text('View my bookings'),
          style: FilledButton.styleFrom(
            backgroundColor: context.appNight,
            foregroundColor: context.appPaper,
            minimumSize: const Size(0, 50),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: () => Navigator.pop(context, result),
          child: Text(
            'Done',
            style: TextStyle(color: context.appGoldDeep, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }

  Widget _buildActions() {
    final dark = _stage == _Stage.review;
    return Column(
      children: [
        const SizedBox(height: 16),
        SizedBox(
          height: 52,
          child: FilledButton(
            onPressed: () {
              if (_stage == _Stage.details) {
                if (!(_detailsForm.currentState?.validate() ?? false)) return;
                _go(_Stage.schedule);
                return;
              }
              if (_stage == _Stage.schedule) {
                _go(_Stage.review);
                return;
              }
              _submit();
            },
            style: FilledButton.styleFrom(
              backgroundColor: dark ? context.appNight : context.appGoldDeep,
              foregroundColor: dark ? context.appPaper : Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: Text(
              _stage == _Stage.review
                  ? 'Confirm & pay ${formatUgx(_fee)}'
                  : 'Continue',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ),
        ),
        if (_stage != _Stage.details)
          TextButton(
            onPressed: _back,
            child: Text('Go back', style: TextStyle(color: context.appMuted)),
          ),
      ],
    );
  }
}

/// Formats a tour day for the booking sheet copy.
String formatTourDate(DateTime day) {
  const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final today = DateTime.now();
  final diff = day.difference(DateTime(today.year, today.month, today.day)).inDays;
  final prefix = switch (diff) {
    0 => 'Today',
    1 => 'Tomorrow',
    _ => weekdays[day.weekday - 1],
  };
  return '$prefix, ${day.day} ${months[day.month - 1]}';
}
