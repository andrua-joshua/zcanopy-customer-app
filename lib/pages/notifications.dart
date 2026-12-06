import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:zcanopy/pages/bookings.dart';
import 'package:zcanopy/pages/itemDetails.dart';
import 'package:zcanopy/pages/payments.dart';
import 'package:zcanopy/pages/sell.dart';
import 'package:zcanopy/services/auth_service.dart';
import 'package:zcanopy/services/gateway_api.dart';
import 'package:zcanopy/services/notification_inbox.dart';
import 'package:zcanopy/services/push_service.dart';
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
    // Guests have a device-scoped inbox too — match alerts queued while browsing
    // anonymously are claimed on sign-in, but they must still be readable before
    // that. Gating this on isSignedIn hid every alert from a signed-out visitor.
    _getNotif(refresh: true);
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
    // Sign-in and sign-out both change which rows the server returns, so
    // re-read rather than clearing the list.
    setState(() => _error = null);
    _getNotif(refresh: true);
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
      fetched = fetched
          .map((item) => {...item, 'rawCreatedAt': item['createdAt'] ?? ''})
          .toList();
      final serverUnread = response['unreadCount'];
      if (serverUnread is num) {
        UnreadBadge.instance.setValue(serverUnread.toInt());
      }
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
          if (_unreadCount > 0)
            IconButton(
              tooltip: 'Mark all as read',
              icon: Icon(Icons.done_all, color: context.appGoldDeep),
              onPressed: _markAllAsRead,
            ),
          IconButton(
            tooltip: 'Refresh',
            icon: Icon(Icons.refresh, color: context.appMuted),
            onPressed: _refresh,
          ),
        ],
      ),
      body: RefreshIndicator(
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
                      itemCount: _rows.length + (_isLoadingMore ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == 0) return _buildInboxHeader();
                        if (_isLoadingMore && index == _rows.length) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 18),
                            child: Center(
                              child: CircularProgressIndicator(
                                color: context.appGold,
                              ),
                            ),
                          );
                        }
                        final row = _rows[index - 1];
                        if (row['header'] == true) {
                          return _buildSectionHeader(row['label']?.toString() ?? '');
                        }
                        return _buildNotificationItem(
                          row['notification'] as Map<String, dynamic>,
                        );
                      },
                    ),
            ),
    );
  }

  /// Groups the inbox by day so match alerts sit under a dated heading instead
  /// of running into one long list.
  List<Map<String, dynamic>> get _rows {
    final rows = <Map<String, dynamic>>[];
    String? lastLabel;
    for (final notification in _notifications) {
      final label = _sectionLabel(notification['rawCreatedAt']?.toString());
      if (label != lastLabel) {
        rows.add({'header': true, 'label': label});
        lastLabel = label;
      }
      rows.add({'header': false, 'notification': notification});
    }
    return rows;
  }

  String _sectionLabel(String? raw) {
    final parsed = raw == null ? null : DateTime.tryParse(raw)?.toLocal();
    if (parsed == null) return 'Updates';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(parsed.year, parsed.month, parsed.day);
    final diff = today.difference(day).inDays;
    if (diff <= 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    if (diff < 7) return 'This week';
    if (diff < 30) return 'Earlier this month';
    return '${day.day}/${day.month}/${day.year}';
  }

  Widget _buildSectionHeader(String label) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, top: 14, bottom: 8),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          fontSize: 11,
          letterSpacing: 1.1,
          fontWeight: FontWeight.w700,
          color: context.appMuted,
        ),
      ),
    );
  }

  Widget _buildInboxHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!AuthService.instance.isSignedIn)
            GestureDetector(
              onTap: _signIn,
              child: Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: context.appChampagne,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, size: 16, color: context.appGoldDeep),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Signed out — sign in to keep these alerts on every device.',
                        style: TextStyle(fontSize: 12, color: context.appGoldDeep),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Row(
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
        ],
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

  /// Rows whose tap goes to a real screen; everything else opens the sheet, and
  /// says so so the tap is discoverable.
  bool _opensScreen(Map<String, dynamic> notification) {
    if ((notification['propertyId']?.toString() ?? '').isNotEmpty) return true;
    const routed = {
      'booking',
      'payment',
      'transaction',
      'propertyUpload',
      'propertyRemoved',
      'new_property',
    };
    return routed.contains(notification['type']?.toString());
  }

  Widget _buildNotificationItem(Map<String, dynamic> notification) {
    final read = notification['read'] == true;
    final icon = _notificationIcon(notification['type']?.toString());
    final imageUrl = notification['imageUrl']?.toString() ?? '';
    final propertyId = notification['propertyId']?.toString() ?? '';
    final score = notification['score'];

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: context.appCardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: read ? context.appLine : context.appGoldDeep.withValues(alpha: 0.45),
        ),
      ),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        // Property alerts show the listing photo; everything else keeps the
        // icon treatment so the two read differently at a glance.
        leading: imageUrl.isNotEmpty
            ? ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 52,
                  height: 52,
                  child: Image.network(
                    imageUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) => _leadingIcon(icon),
                    loadingBuilder: (context, child, progress) => progress == null
                        ? child
                        : Container(
                            color: context.appChampagne,
                            alignment: Alignment.center,
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: context.appGold,
                              ),
                            ),
                          ),
                  ),
                ),
              )
            : _leadingIcon(icon),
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                notification['message']?.toString() ?? '',
                style: TextStyle(fontSize: 13, color: context.appMuted),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (propertyId.isNotEmpty && score is num && score > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: context.appChampagne,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '${score.round()}/100 match',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: context.appGoldDeep,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(Icons.chevron_right_rounded,
                          size: 16, color: context.appMuted),
                    ],
                  ),
                ),
            ],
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
            if (!_opensScreen(notification)) ...[
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Details',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: context.appGoldDeep,
                    ),
                  ),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 14,
                    color: context.appGoldDeep,
                  ),
                ],
              ),
            ],
          ],
        ),
        onTap: () => _onNotificationTap(notification),
      ),
    );
  }

  Widget _leadingIcon(IconData icon) {
    return Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: context.appChampagne,
        shape: BoxShape.circle,
      ),
      child: Icon(icon, color: context.appGoldDeep, size: 20),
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
      case 'property_match':
      case 'demand_opportunity':
        return Icons.auto_awesome_outlined;
      default:
        return Icons.notifications_none;
    }
  }

  void _onNotificationTap(Map<String, dynamic> notification) {
    if (notification['read'] != true) {
      setState(() => notification['read'] = true);
      _persistNotifications();
      // Persisted server side too: without this the row came back unread after a
      // reload, and the badge never cleared.
      final id = notification['id']?.toString() ?? '';
      if (id.isNotEmpty) {
        _api.markNotificationsRead(ids: [id]).catchError((_) => <String, dynamic>{});
      }
      UnreadBadge.instance.setValue(
        NotificationsPage.countUnreadNotifications(_notifications),
      );
    }

    // A property alert opens the listing it is about.
    final propertyId = notification['propertyId']?.toString() ?? '';
    if (propertyId.isNotEmpty) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PropertyDetailsPage(
            itemID: propertyId,
            revealContact: false,
          ),
        ),
      );
      return;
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
        // No dedicated screen for this kind of alert (announcements, demand
        // opportunities, generic system messages) — show the whole thing here
        // instead of swallowing the tap.
        _showDetailsSheet(notification);
    }
  }

  /// Opens the full notification: untruncated text, the image at a usable size
  /// and any match reasoning, in a sheet the user dismisses where they are.
  void _showDetailsSheet(Map<String, dynamic> notification) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => _NotificationDetailsSheet(notification: notification),
    );
  }

  void _markAllAsRead() {
    setState(() {
      for (final notification in _notifications) {
        notification['read'] = true;
      }
    });
    _persistNotifications();
    UnreadBadge.instance.setValue(0);
    _api
        .markNotificationsRead(all: true)
        .catchError((_) => <String, dynamic>{});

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

/// Full content of a notification that has no dedicated screen of its own.
class _NotificationDetailsSheet extends StatelessWidget {
  const _NotificationDetailsSheet({required this.notification});

  final Map<String, dynamic> notification;

  @override
  Widget build(BuildContext context) {
    final title = notification['title']?.toString() ?? '';
    final message = (notification['message'] ?? notification['body'])?.toString() ?? '';
    final time = notification['time']?.toString() ?? '';
    final imageUrl = notification['imageUrl']?.toString() ?? '';
    final propertyId = notification['propertyId']?.toString() ?? '';
    final reason = notification['reason']?.toString() ?? '';
    final score = notification['score'] is num ? (notification['score'] as num) : null;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.82,
        ),
        decoration: BoxDecoration(
          color: context.appCardColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(bottom: BorderSide(color: context.appLine)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: context.appLine,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: context.appChampagne,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            _typeIcon(notification['type']?.toString()),
                            color: context.appGoldDeep,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title.isEmpty ? 'Notification' : title,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: context.appInk,
                                ),
                              ),
                              if (time.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    time,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: context.appMuted,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(context),
                          icon: Icon(Icons.close, color: context.appMuted),
                        ),
                      ],
                    ),
                    if (imageUrl.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Image.network(
                          imageUrl,
                          height: 190,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) =>
                              const SizedBox.shrink(),
                        ),
                      ),
                    ],
                    if (message.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(
                        message,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.45,
                          color: context.appInk,
                        ),
                      ),
                    ],
                    if (score != null || reason.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (score != null && score > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: context.appChampagne,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                '${score.round()}/100 match',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: context.appGoldDeep,
                                ),
                              ),
                            ),
                          if (reason.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: context.appSageSoft,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                reason,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: context.appSage,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                    if (propertyId.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: () {
                            Navigator.pop(context);
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => PropertyDetailsPage(
                                  itemID: propertyId,
                                  revealContact: false,
                                ),
                              ),
                            );
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: context.appGoldDeep,
                            foregroundColor: context.appPaper,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(24),
                            ),
                          ),
                          child: const Text('View property'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _typeIcon(String? type) {
    switch (type) {
      case 'booking':
        return Icons.calendar_month_outlined;
      case 'payment':
      case 'transaction':
        return Icons.account_balance_wallet_outlined;
      case 'property_match':
      case 'demand_opportunity':
        return Icons.auto_awesome_outlined;
      case 'propertyUpload':
      case 'propertyRemoved':
      case 'new_property':
        return Icons.home_outlined;
      default:
        return Icons.notifications_none;
    }
  }
}
