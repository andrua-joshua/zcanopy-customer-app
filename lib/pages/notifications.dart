import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:zcanopy/pages/bookings.dart';
import 'package:zcanopy/pages/payments.dart';
import 'package:zcanopy/pages/sell.dart';
import 'package:zcanopy/services/auth_service.dart';
import 'package:zcanopy/services/gateway_api.dart';
import 'package:zcanopy/services/notification_inbox.dart';
import 'package:zcanopy/utils/auth_gate.dart';
import 'package:zcanopy/utils/property_normalizer.dart';
import 'package:zcanopy/utils/theme_extensions.dart';

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});

  static int countUnreadNotifications(
    List<Map<String, dynamic>> notifications,
  ) {
    return notifications
        .where((notification) => !(notification['read'] ?? false))
        .length;
  }

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  final ScrollController _scrollController = ScrollController();
  StreamSubscription<BoxEvent>? _inboxSubscription;
  final Box box = Hive.box('notifications');
  final GatewayApi _api = GatewayApi();

  List<Map<String, dynamic>> _notifications = [];
  int _page = 1;
  int _total = 0;
  bool _hasMore = true;
  bool _isLoading = true;
  bool _isLoadingMore = false;
  String? _error;

  int get _unreadCount =>
      NotificationsPage.countUnreadNotifications(_notifications);

  @override
  void initState() {
    super.initState();
    AuthService.instance.addListener(_onAuthChanged);
    _inboxSubscription = box.watch(key: NotificationInbox.itemsKey).listen((_) {
      _onInboxChanged();
    });
    _loadCached();
    if (AuthService.instance.isSignedIn) {
      _getNotif(refresh: true);
    } else {
      _isLoading = false;
    }
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    AuthService.instance.removeListener(_onAuthChanged);
    _inboxSubscription?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  void _onAuthChanged() {
    if (!mounted) return;
    if (AuthService.instance.isSignedIn) {
      setState(() => _error = null);
      _getNotif(refresh: true);
      return;
    }
    setState(() {
      _notifications = const [];
      _page = 1;
      _total = 0;
      _hasMore = true;
      _isLoading = false;
      _isLoadingMore = false;
      _error = null;
    });
  }

  void _onInboxChanged() {
    if (!mounted) return;
    setState(_loadCached);
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 240 &&
        !_isLoadingMore &&
        _hasMore &&
        AuthService.instance.isSignedIn) {
      _getNotif();
    }
  }

  void _loadCached() {
    _notifications = NotificationInbox.read();
    _total = _notifications.length;
    _hasMore = true;
  }

  Future<void> _signIn() async {
    if (!await ensureSignedIn(context)) return;
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    await _getNotif(refresh: true);
  }

  Future<void> _getNotif({bool refresh = false}) async {
    if (!AuthService.instance.isSignedIn) return;
    if (_isLoadingMore || (!refresh && !_hasMore)) return;

    setState(() {
      if (refresh) {
        _isLoading = true;
        _page = 1;
        _hasMore = true;
        _error = null;
      } else {
        _isLoadingMore = true;
      }
    });

    try {
      final response = await _api.getNotifications(page: _page, limit: 20);
      var fetched = normalizeNotifications(response['notifications']);
      fetched = _preserveLocalReadState(fetched);

      if (mounted) {
        setState(() {
          if (refresh) {
            _notifications = fetched;
          } else {
            final existingIds = _notifications
                .map((item) => item['id']?.toString())
                .where((id) => id != null && id.isNotEmpty)
                .toSet();
            _notifications.addAll(
              fetched.where((item) {
                final id = item['id']?.toString();
                return id == null || id.isEmpty || !existingIds.contains(id);
              }),
            );
            _page++;
          }
          _total = (response['total'] ?? _notifications.length) is num
              ? (response['total'] as num).toInt()
              : _notifications.length;
          _hasMore = _notifications.length < _total && fetched.isNotEmpty;
        });
        await _persistNotifications();
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not load notifications');
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isLoadingMore = false;
        });
      }
    }
  }

  List<Map<String, dynamic>> _preserveLocalReadState(
    List<Map<String, dynamic>> fetched,
  ) {
    if (_notifications.isEmpty) return fetched;
    final localById = <String, Map<String, dynamic>>{};
    for (final item in _notifications) {
      final id = item['id']?.toString();
      if (id != null && id.isNotEmpty) localById[id] = item;
    }
    return fetched.map((item) {
      final id = item['id']?.toString();
      final local = id == null ? null : localById[id];
      if (local == null) return item;
      return {...item, 'read': local['read'] ?? item['read']};
    }).toList();
  }

  Future<void> _persistNotifications() async {
    await box.put('items', _notifications);
  }

  Future<void> _refresh() async {
    await _getNotif(refresh: true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appScaffoldColor,
      appBar: AppBar(
        centerTitle: false,
        title: Text(
          'Notifications',
          style: TextStyle(
            color: context.appInk,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        backgroundColor: context.appPaper,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        actions: [
          if (AuthService.instance.isSignedIn && _unreadCount > 0)
            IconButton(
              tooltip: 'Mark all as read',
              icon: Icon(Icons.done_all, color: context.appGoldDeep),
              onPressed: _markAllAsRead,
            ),
          IconButton(
            tooltip: 'Refresh',
            icon: Icon(Icons.refresh, color: context.appMuted),
            onPressed: () {
              if (AuthService.instance.isSignedIn) {
                _refresh();
              } else {
                _signIn();
              }
            },
          ),
        ],
      ),
      body: !AuthService.instance.isSignedIn
          ? _buildSignInState()
          : RefreshIndicator(
              onRefresh: _refresh,
              color: context.appGold,
              child: _isLoading && _notifications.isEmpty
                  ? Center(
                      child: CircularProgressIndicator(color: context.appGold),
                    )
                  : _notifications.isEmpty
                  ? _buildEmptyState()
                  : ListView.builder(
                      controller: _scrollController,
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                      itemCount:
                          _notifications.length + (_isLoadingMore ? 2 : 1),
                      itemBuilder: (context, index) {
                        if (index == 0) return _buildInboxHeader();
                        if (index == _notifications.length + 1) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 18),
                            child: Center(
                              child: CircularProgressIndicator(
                                color: context.appGold,
                              ),
                            ),
                          );
                        }
                        return _buildNotificationItem(
                          _notifications[index - 1],
                        );
                      },
                    ),
            ),
    );
  }

  Widget _buildInboxHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _unreadCount > 0 ? '$_unreadCount unread' : 'All caught up',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: context.appInk,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _unreadCount > 0
                      ? 'Tap an update to read it'
                      : 'Your latest updates appear here',
                  style: TextStyle(fontSize: 13, color: context.appMuted),
                ),
              ],
            ),
          ),
          if (_error != null)
            Icon(Icons.cloud_off_outlined, color: context.appMuted, size: 20),
        ],
      ),
    );
  }

  Widget _buildSignInState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: context.appChampagne,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.notifications_none,
                size: 56,
                color: context.appGoldDeep,
              ),
            ),
            const SizedBox(height: 22),
            Text(
              'Sign in to see notifications',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: context.appInk,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 10),
            Text(
              'Booking updates, payment receipts and account alerts appear here.',
              style: TextStyle(fontSize: 14, color: context.appMuted),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 22),
            FilledButton(
              onPressed: _signIn,
              style: FilledButton.styleFrom(
                backgroundColor: context.appGoldDeep,
                foregroundColor: context.appNight,
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 14,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
              ),
              child: const Text('Sign in'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        SizedBox(height: MediaQuery.of(context).size.height * 0.22),
        Icon(Icons.mark_email_read_outlined, size: 72, color: context.appLine),
        const SizedBox(height: 18),
        Text(
          'No notifications yet',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: context.appInk,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          "We'll notify you when there's something new",
          style: TextStyle(fontSize: 14, color: context.appMuted),
          textAlign: TextAlign.center,
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 18),
            child: Text(
              _error!,
              style: TextStyle(fontSize: 12, color: context.appMuted),
              textAlign: TextAlign.center,
            ),
          ),
      ],
    );
  }

  Widget _buildNotificationItem(Map<String, dynamic> notification) {
    final read = notification['read'] == true;
    final icon = _notificationIcon(notification['type']?.toString());
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: context.appCardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.appLine),
      ),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        leading: Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: context.appChampagne,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: context.appGoldDeep, size: 20),
        ),
        title: Text(
          notification['title']?.toString() ?? '',
          style: TextStyle(
            fontSize: 14,
            fontWeight: read ? FontWeight.w500 : FontWeight.w700,
            color: context.appInk,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Text(
            notification['message']?.toString() ?? '',
            style: TextStyle(fontSize: 13, color: context.appMuted),
          ),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (!read)
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: context.appGoldDeep,
                  shape: BoxShape.circle,
                ),
              ),
            const SizedBox(height: 6),
            Text(
              notification['time']?.toString() ?? '',
              style: TextStyle(fontSize: 10, color: context.appMuted),
            ),
          ],
        ),
        onTap: () => _onNotificationTap(notification),
      ),
    );
  }

  IconData _notificationIcon(String? type) {
    switch (type) {
      case 'booking':
        return Icons.calendar_month_outlined;
      case 'payment':
      case 'transaction':
        return Icons.account_balance_wallet_outlined;
      case 'propertyUpload':
      case 'new_property':
      case 'propertyRemoved':
        return Icons.home_outlined;
      default:
        return Icons.notifications_none;
    }
  }

  void _onNotificationTap(Map<String, dynamic> notification) {
    if (notification['read'] != true) {
      setState(() => notification['read'] = true);
      _persistNotifications();
    }

    switch (notification['type']) {
      case 'booking':
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => BookingsPage()),
        );
        break;
      case 'payment':
      case 'transaction':
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => PaymentsPage()),
        );
        break;
      case 'propertyUpload':
      case 'propertyRemoved':
      case 'new_property':
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const SellPage()),
        );
        break;
      default:
        break;
    }
  }

  void _markAllAsRead() {
    setState(() {
      for (final notification in _notifications) {
        notification['read'] = true;
      }
    });
    _persistNotifications();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('All notifications marked as read'),
        backgroundColor: context.appNight,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }
}
