import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'models.dart';

/// Schedules expiry reminders 30 days and 7 days before each
/// product's expiry date, at 09:00 Asia/Dubai (shop timezone).
class ExpiryNotifications {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static Future<void> init() async {
    if (_ready) return;
    tz_data.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation('Asia/Dubai'));
    } catch (_) {
      // Fall back to the device timezone.
    }
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );
    await _plugin.initialize(settings);
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();
    _ready = true;
  }

  static Future<void> reschedule(List<Product> products) async {
    try {
      await init();
      await _plugin.cancelAll();
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'expiry_alerts',
          'মেয়াদ সতর্কতা',
          channelDescription: 'পণ্যের মেয়াদ শেষ হওয়ার আগের সতর্কতা',
          importance: Importance.high,
          priority: Priority.high,
        ),
      );
      final now = tz.TZDateTime.now(tz.local);
      for (final p in products) {
        final expiry = p.expiry;
        if (expiry == null) continue;
        for (final daysBefore in [30, 7]) {
          final day = DateTime(expiry.year, expiry.month, expiry.day)
              .subtract(Duration(days: daysBefore));
          final when = tz.TZDateTime(
              tz.local, day.year, day.month, day.day, 9);
          if (!when.isAfter(now)) continue;
          final id = (p.id * 10 + (daysBefore == 30 ? 1 : 2)) & 0x7fffffff;
          await _plugin.zonedSchedule(
            id,
            'মেয়াদ শেষ হতে চলেছে',
            '${p.name} — আর $daysBefore দিন বাকি '
                '(${expiry.day}/${expiry.month}/${expiry.year})',
            when,
            details,
            androidScheduleMode:
                AndroidScheduleMode.inexactAllowWhileIdle,
          );
        }
      }
    } catch (_) {
      // Notifications are best-effort; the মেয়াদ tab still shows alerts.
    }
  }
}
