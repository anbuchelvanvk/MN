import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../models/reminder_model.dart';

/// Rings a reminder on this phone at its time, even when the app is closed:
/// an alarm-style notification with the alarm sound, shown over the lock
/// screen, that keeps ringing until it is closed.
class ReminderAlarmService {
  ReminderAlarmService._();

  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  static bool _tzReady = false;

  /// Test hook: alarms "scheduled" here instead of on a phone.
  @visibleForTesting
  static final Map<int, DateTime> debugScheduled = {};

  static bool get _onPhone => !kIsWeb && (Platform.isAndroid || Platform.isIOS);
  static final bool _testing = !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  static void _initTz() {
    if (_tzReady) return;
    tzdata.initializeTimeZones();
    // The whole team works in India.
    tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
    _tzReady = true;
  }

  static const _channelId = 'mn_family_reminders';

  static NotificationDetails get _details => NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'Reminders (alarm)',
          channelDescription: 'Reminders you set: rings like an alarm until you close it',
          importance: Importance.max,
          priority: Priority.max,
          category: AndroidNotificationCategory.alarm,
          audioAttributesUsage: AudioAttributesUsage.alarm,
          sound: const UriAndroidNotificationSound('content://settings/system/alarm_alert'),
          playSound: true,
          enableVibration: true,
          vibrationPattern: Int64List.fromList([0, 800, 400, 800, 400, 800]),
          // No full-screen alarm: Google Play allows that only for calling
          // and alarm-clock apps. The alarm still rings until closed.
          visibility: NotificationVisibility.public,
          ongoing: true,
          autoCancel: false,
          // FLAG_INSISTENT: the sound repeats until the alarm is closed.
          additionalFlags: Int32List.fromList([4]),
          actions: const [
            AndroidNotificationAction('reminder_open', 'Open', showsUserInterface: true),
            AndroidNotificationAction('reminder_close', 'Close', cancelNotification: true),
          ],
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBanner: true,
          presentList: true,
          presentSound: true,
          presentBadge: true,
          interruptionLevel: InterruptionLevel.active,
        ),
      );

  /// Sets (or moves) this reminder's alarm. A reminder in the past or closed
  /// is only cancelled.
  static Future<void> schedule(Reminder r) async {
    await cancel(r);
    if (r.isDone || !r.at.isAfter(DateTime.now())) return;
    if (_testing || !_onPhone) {
      debugScheduled[r.alarmId] = r.at;
      return;
    }
    _initTz();
    final when = tz.TZDateTime.from(r.at, tz.local);
    final body = r.note.isEmpty ? 'Reminder' : r.note;
    for (final mode in [
      AndroidScheduleMode.alarmClock,
      AndroidScheduleMode.exactAllowWhileIdle,
      AndroidScheduleMode.inexactAllowWhileIdle,
    ]) {
      try {
        await _plugin.zonedSchedule(
          r.alarmId,
          '⏰ ${r.title}',
          body,
          when,
          _details,
          androidScheduleMode: mode,
          uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
          payload: 'reminder:${r.id}',
        );
        return;
      } catch (e) {
        // Exact alarms not allowed on this phone: try the next, softer mode.
        debugPrint('Reminder alarm ($mode): $e');
      }
    }
  }

  /// Stops the alarm (and its sound) on this phone.
  static Future<void> cancel(Reminder r) async {
    debugScheduled.remove(r.alarmId);
    if (_testing || !_onPhone) return;
    try {
      await _plugin.cancel(r.alarmId);
    } catch (_) {}
  }

  /// Android 12+: exact alarms need the person's OK once (opens settings).
  static Future<void> askForExactAlarms() async {
    if (_testing || kIsWeb || !Platform.isAndroid) return;
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestExactAlarmsPermission();
    } catch (_) {}
  }
}
