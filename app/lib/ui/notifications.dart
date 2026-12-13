import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../core/clock.dart';
import '../l10n/strings.dart';
import '../services/services.dart';

/// Local booking reminders (Android and Windows). Everything is on the
/// device; nothing is sent over the internet. Not available on Linux.
class Reminders {
  Reminders._();
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static bool get supported => Platform.isAndroid || Platform.isWindows;

  static Future<void> init() async {
    if (_ready || !supported) return;
    tzdata.initializeTimeZones();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        windows: WindowsInitializationSettings(
            appName: 'Zahi Karigar Pro', appUserModelId: 'ZahiTech.ZahiKarigarPro', guid: '6f1c2b0e-8d3a-4b7e-9c51-2a7d4e0f9b13'),
      ),
    );
    if (Platform.isAndroid) {
      await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
    }
    _ready = true;
  }

  /// Shows a notification now (online order alerts).
  static Future<void> showNow(int id, String title, String body) async {
    if (!supported) return;
    try {
      await init();
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails('market', 'Online orders', importance: Importance.high, priority: Priority.high),
          windows: WindowsNotificationDetails(),
        ),
      );
    } catch (_) {
      // A missed alert must never stop the app.
    }
  }

  static int _id(String bookingId) => bookingId.hashCode & 0x7fffffff;

  /// Cancels all reminders and schedules the scheduled bookings of the next 7 days.
  static Future<int> reschedule(Services s) async {
    if (!supported) return 0;
    try {
      await init();
      await _plugin.cancelAll();
      final today = s.ctx.clock.today();
      final rows = await s.bookings.range(today, addDays(today, 7));
      var n = 0;
      final now = DateTime.now();
      for (final b in rows) {
        if (b['status'] != 'scheduled') continue;
        final mins = (b['reminder_minutes'] as int?) ?? 0;
        if (mins <= 0) continue;
        final start = DateTime.parse(b['start_at'] as String); // local wall time
        final at = start.subtract(Duration(minutes: mins));
        if (!at.isAfter(now)) continue;
        await _plugin.zonedSchedule(
          id: _id(b['id'] as String),
          scheduledDate: tz.TZDateTime.from(at, tz.UTC),
          title: '${tr('Booking at')} ${(b['start_at'] as String).substring(11, 16)}',
          body: [b['title'], b['customer_name'], b['location']].whereType<String>().join(' · '),
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails('bookings', 'Booking reminders', importance: Importance.high, priority: Priority.high),
            windows: WindowsNotificationDetails(),
          ),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
        n++;
      }
      return n;
    } catch (_) {
      // Reminders are a convenience; never block the user's work.
      return 0;
    }
  }
}

Future<void> rescheduleReminders(Services s) => Reminders.reschedule(s);
