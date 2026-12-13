import 'dart:async';

import '../core/permissions.dart';
import '../l10n/strings.dart';
import '../services/marketplace_service.dart';
import '../services/services.dart';
import 'notifications.dart';

/// Alerts for the optional online orders. While the app is open (or still
/// running in the background) it asks the online server every two minutes
/// whether a customer sent a request, accepted a rate, cancelled or wrote a
/// message, and shows a phone notification. Nothing runs until an online
/// account is connected, and the owner can turn it off on the Online orders
/// screen. When Android closes the app, checks stop until it is opened again.
class MarketAlerts {
  final Services s;
  final Future<void> Function(int id, String title, String body) show;
  final void Function(int waiting) onChange;
  MarketAlerts(this.s, {Future<void> Function(int, String, String)? show, required this.onChange})
      : show = show ?? Reminders.showNow;

  static const every = Duration(minutes: 2);
  Timer? _timer;
  bool _busy = false;
  int waiting = 0;

  /// One change in words: "New online request ZK-1001".
  static String text(Map<String, dynamic> item) {
    final no = '${item['booking_no'] ?? ''}';
    if (item['kind'] == 'message') return '${tr('New message on')} $no';
    switch (item['action']) {
      case 'request':
        return '${tr('New online request')} $no';
      case 'counter':
        return '$no: ${tr('Customer offered a new rate')}';
      case 'accept_quote':
        return '$no: ${tr('Customer accepted your rate')}';
      case 'cancel':
        return '$no: ${tr('Customer cancelled')}';
      default:
        return '$no: ${tr('Updated')}';
    }
  }

  /// Checks once. Returns how many changes were found (0 when offline).
  Future<int> poll() async {
    if (_busy) return 0;
    _busy = true;
    try {
      final session = s.ctx.session;
      if (session == null || !session.can(Perm.jobsView)) return 0;
      if (!await s.marketplace.isConnected() || !await s.marketplace.alertsEnabled()) return 0;
      final u = await s.marketplace.checkUpdates();
      if (u.waiting != waiting) {
        waiting = u.waiting;
        onChange(waiting);
      }
      if (u.items.isEmpty) return 0;
      final title = u.items.length == 1 ? text(u.items.first) : '${u.items.length} ${tr('updates on online orders')}';
      final body = u.items.length == 1 ? tr('Zahi Karigar online orders') : u.items.take(3).map(text).join('\n');
      await show(0x5a4b0001, title, body);
      onChange(waiting);
      return u.items.length;
    } on MarketplaceException {
      return 0; // offline or the login ended: try again next time
    } catch (_) {
      return 0; // alerts are a convenience; never get in the way
    } finally {
      _busy = false;
    }
  }

  /// Starts the two-minute checks (Android and Windows only, where phone or
  /// desktop notifications can show).
  void start() {
    stop();
    if (!Reminders.supported) return;
    unawaited(poll());
    _timer = Timer.periodic(every, (_) => unawaited(poll()));
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
