import 'package:flutter/material.dart';
import 'package:zcanopy/services/broker_session.dart';
import 'package:zcanopy/services/gateway_api.dart';
import 'package:zcanopy/utils/currency.dart';
import 'package:zcanopy/utils/theme_extensions.dart';

class WalletPage extends StatefulWidget {
  const WalletPage({super.key, this.broker = false});

  final bool broker;

  @override
  State<WalletPage> createState() => _WalletPageState();
}

class _WalletPageState extends State<WalletPage> {
  final GatewayApi _api = GatewayApi();

  bool _loading = true;
  String? _error;
  Map<String, dynamic> _wallet = {};
  Map<String, dynamic> _heldWallet = {};
  List<Map<String, dynamic>> _transactions = [];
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
      final results = widget.broker
          ? await Future.wait([
              _api.getBrokerWallet(),
              _api.getBrokerWalletTransactions(page: 1, limit: 30),
              _api.getBrokerBookings(page: 1, limit: 50),
              Future.value(<String, dynamic>{}),
            ])
          : await Future.wait([
              _api.getCustomerWallet(),
              _api.getTransactions(page: 1, limit: 30),
              _api.getWebCustomerBookings(page: 1, limit: 50),
              Future.value(<String, dynamic>{}),
            ]);

      final wallet = results[0] as Map<String, dynamic>;
      final walletData = wallet['wallet'] is Map
          ? Map<String, dynamic>.from(wallet['wallet'] as Map)
          : wallet;
      final transactionResponse = results[1] as Map<String, dynamic>;
      final bookingResponse = results[2] as Map<String, dynamic>;
      final transactions = _asList(transactionResponse['transactions'] ??
          transactionResponse['data']);
      final bookings = _asList(bookingResponse['bookings'] ??
          bookingResponse['data'] ??
          bookingResponse['items']);

      if (!mounted) return;
      setState(() {
        if (widget.broker) {
          _wallet = walletData;
          _heldWallet = walletData;
        } else {
          _wallet = walletData;
          _heldWallet = {};
        }
        _transactions = transactions;
        _bookings = bookings.where((item) {
          final escrowEnabled = item['escrowEnabled'];
          final amount = _numOf(item['escrowAmount'] ?? item['amount']);
          return escrowEnabled == true || amount > 0;
        }).toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is ApiException ? e.message : 'Could not load your wallet';
        _loading = false;
      });
    }
  }

  List<Map<String, dynamic>> _asList(dynamic value) {
    if (value is! List) return <Map<String, dynamic>>[];
    return value
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  num _numOf(dynamic value) {
    if (value is num) return value;
    return num.tryParse(value?.toString() ?? '') ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    final balance = _numOf(_wallet['balance']);
    final held = _numOf(_heldWallet['heldBalance']);
    final currency = (_wallet['currency'] ?? 'UGX').toString();

    return Scaffold(
      backgroundColor: context.appIvory,
      appBar: AppBar(
        backgroundColor: context.appIvory,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: Text(
          widget.broker ? 'Broker wallet' : 'My wallet',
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
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: context.appNight,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.broker ? 'Available to withdraw' : 'Wallet balance',
                          style: const TextStyle(
                            color: Color(0xFFC9A24A),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${formatUgx(balance)} $currency',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (widget.broker) ...[
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.lock_outline,
                                    size: 16, color: context.appGold),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Held in escrow: ${formatUgx(held)} $currency',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton.icon(
                              onPressed: _showWithdrawDialog,
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFFC9A24A),
                                foregroundColor: const Color(0xFF1E1B16),
                              ),
                              icon: const Icon(Icons.payments_outlined),
                              label: const Text('Withdraw'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 14),
                    Text(
                      _error!,
                      style: TextStyle(color: Colors.red.shade600, fontSize: 13),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Text(
                    widget.broker ? 'Escrow bookings' : 'Escrow bookings',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: context.appInk,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (_bookings.isEmpty)
                    _emptyCard('No active escrow bookings.')
                  else
                    ..._bookings.map(_buildBooking),
                  const SizedBox(height: 24),
                  Text(
                    'Recent transactions',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: context.appInk,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (_transactions.isEmpty)
                    _emptyCard('No transactions yet.')
                  else
                    ..._transactions.take(20).map(_buildTransaction),
                ],
              ),
            ),
    );
  }

  Widget _emptyCard(String text) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.appPaper,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.appLine),
      ),
      child: Text(text, style: TextStyle(color: context.appMuted, fontSize: 13)),
    );
  }

  Widget _buildBooking(Map<String, dynamic> booking) {
    final code = (booking['bookingCode'] ?? booking['transactionCode'] ?? booking['id'])
            ?.toString() ??
        '';
    final title =
        (booking['propertyTitle'] ?? booking['houseName'] ?? 'Property').toString();
    final amount = _numOf(booking['escrowAmount'] ?? booking['amount']);
    final released = booking['fundsReleased'] == true;
    final reversed = booking['fundsReversed'] == true;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.appPaper,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.appLine),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.appInk,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${formatUgx(amount)} held · $code',
                  style: TextStyle(color: context.appMuted, fontSize: 12),
                ),
                Text(
                  released ? 'Released' : reversed ? 'Reversed' : 'Held until inspection',
                  style: TextStyle(
                    color: released ? context.appSage : context.appGoldDeep,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (!widget.broker && !released && !reversed && code.isNotEmpty)
            TextButton(
              onPressed: () async {
                try {
                  await _api.releaseBookingFunds(bookingCode: code);
                  await _load();
                } catch (e) {
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(e is ApiException
                          ? e.message
                          : 'Could not release funds'),
                    ),
                  );
                }
              },
              child: Text('Release',
                  style: TextStyle(color: context.appGoldDeep)),
            ),
        ],
      ),
    );
  }

  Widget _buildTransaction(Map<String, dynamic> transaction) {
    final amount = _numOf(transaction['amount']);
    final status =
        (transaction['paymentStatus'] ?? transaction['status'] ?? 'completed')
            .toString();
    final reference = (transaction['transactionCode'] ??
            transaction['referenceNumber'] ??
            transaction['id'] ??
            '')
        .toString();
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: context.appPaper,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.appLine),
      ),
      child: Row(
        children: [
          Icon(Icons.receipt_long_outlined, color: context.appGoldDeep, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  reference.isEmpty ? 'Transaction' : reference,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.appInk,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  status,
                  style: TextStyle(color: context.appMuted, fontSize: 11),
                ),
              ],
            ),
          ),
          Text(
            formatUgx(amount),
            style: TextStyle(
              color: context.appInk,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showWithdrawDialog() async {
    final amountCtrl = TextEditingController();
    final phoneCtrl = TextEditingController(text: BrokerSession.instance.phoneNumber);
    final otpCtrl = TextEditingController();
    String provider = 'MTN';
    String? error;
    bool busy = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: context.appPaper,
          title: Text('Withdraw funds',
              style: TextStyle(color: context.appInk)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Amount'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Phone number'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: provider,
                  decoration: const InputDecoration(labelText: 'Provider'),
                  items: const [
                    DropdownMenuItem(value: 'MTN', child: Text('MTN MoMo')),
                    DropdownMenuItem(value: 'AIRTEL', child: Text('Airtel Money')),
                  ],
                  onChanged: (value) {
                    if (value != null) setDialogState(() => provider = value);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: otpCtrl,
                  decoration: const InputDecoration(labelText: 'OTP'),
                ),
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(error!, style: TextStyle(color: Colors.red.shade600)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () async {
                      setDialogState(() {
                        busy = true;
                        error = null;
                      });
                      try {
                        await _api.requestBrokerWithdrawalOtp();
                        setDialogState(() {
                          busy = false;
                          error = 'OTP requested. Enter it to withdraw.';
                        });
                      } catch (e) {
                        setDialogState(() {
                          busy = false;
                          error = e is ApiException ? e.message : 'OTP failed';
                        });
                      }
                    },
              child: const Text('Request OTP'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      final amount =
                          num.tryParse(amountCtrl.text.replaceAll(',', '')) ?? 0;
                      if (amount <= 0 || phoneCtrl.text.trim().isEmpty) {
                        setDialogState(() => error = 'Enter an amount and phone');
                        return;
                      }
                      setDialogState(() {
                        busy = true;
                        error = null;
                      });
                      try {
                        await _api.withdrawBrokerFunds(
                          amount: amount,
                          phoneNumber: phoneCtrl.text,
                          provider: provider,
                          otp: otpCtrl.text.isEmpty ? null : otpCtrl.text,
                        );
                        if (!mounted) return;
                        Navigator.pop(dialogContext);
                        await _load();
                      } catch (e) {
                        setDialogState(() {
                          busy = false;
                          error = e is ApiException ? e.message : 'Withdrawal failed';
                        });
                      }
                    },
              child: const Text('Withdraw'),
            ),
          ],
        ),
      ),
    );
  }
}
