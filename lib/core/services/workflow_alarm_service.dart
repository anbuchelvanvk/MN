import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// One alarm for a connected to-do: rings 5 minutes before [dueAt].
class WorkflowAlarm {
  /// 'wf:<workflowId>:<step>:<empId>' (a person's part) or 'wfdue:<workflowId>'.
  final String key;
  final String workflowId;
  final DateTime dueAt;
  final String title;
  final String body;

  /// The page the alarm opens (see NoticeLinks), e.g. `blockers`; by default
  /// the connected to-do.
  final String? link;
  const WorkflowAlarm({
    required this.key,
    required this.workflowId,
    required this.dueAt,
    required this.title,
    required this.body,
    this.link,
  });

  String get target => link ?? 'workflow:$workflowId';

  DateTime get ringAt => dueAt.subtract(WorkflowAlarmService.lead);

  /// Stable notification id for [key].
  static int idFor(String key) {
    var h = 0x811C9DC5;
    for (final c in key.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0x7FFFFFFF;
    }
    return h;
  }

  int get id => idFor(key);
}

/// Alarms for connected to-dos on this phone: 5 minutes before a target time
/// that is not done yet. "Remind me in 5 min" rings it again 5 minutes later;
/// once the part is done the alarm is cancelled and does not come back.
class WorkflowAlarmService {
  WorkflowAlarmService._();

  static const lead = Duration(minutes: 5);
  static const snoozeFor = Duration(minutes: 5);
  static const snoozeAction = 'wf_snooze';
  static const openAction = 'wf_open';
  static const _prefsKey = 'workflow_alarm_keys';
  static const _channelId = 'mn_family_todo_alarms';

  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  static bool _tzReady = false;

  /// Test hook: alarms "scheduled" here (key -> ring time) instead of on a phone.
  @visibleForTesting
  static final Map<String, DateTime> debugScheduled = {};

  static bool get _onPhone => !kIsWeb && (Platform.isAndroid || Platform.isIOS);
  static final bool _testing = !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  /// What this phone has scheduled (key -> ring time), so each alarm is set
  /// once and cancelled when no longer needed, also after the app restarts.
  static Map<String, DateTime>? _known;

  static void _initTz() {
    if (_tzReady) return;
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
    _tzReady = true;
  }

  static NotificationDetails get _details => NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'Connected to-do alarms',
          channelDescription: 'Rings 5 minutes before your connected to-do target time',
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
          styleInformation: const BigTextStyleInformation(''),
          // FLAG_INSISTENT: the sound repeats until a button is pressed.
          additionalFlags: Int32List.fromList([4]),
          actions: const [
            AndroidNotificationAction(snoozeAction, 'Remind me in 5 min', cancelNotification: true),
            AndroidNotificationAction(openAction, 'Open', showsUserInterface: true, cancelNotification: true),
            AndroidNotificationAction('wf_dismiss', 'Dismiss', cancelNotification: true),
          ],
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBanner: true,
          presentList: true,
          presentSound: true,
          interruptionLevel: InterruptionLevel.timeSensitive,
        ),
      );

  static String payloadFor(WorkflowAlarm a) =>
      jsonEncode({'k': 'wfalarm', 'key': a.key, 'w': a.workflowId, 'l': a.target, 't': a.title, 'b': a.body});

  /// The workflow id in an alarm's payload, or null when it is not one.
  static String? workflowIdOf(String? payload) {
    final m = _decode(payload);
    return m == null ? null : '${m['w'] ?? ''}';
  }

  /// The page an alarm opens (e.g. `workflow:WF-1` or `blockers`), or null.
  static String? linkOf(String? payload) {
    final m = _decode(payload);
    if (m == null) return null;
    final l = '${m['l'] ?? ''}';
    return l.isNotEmpty ? l : 'workflow:${m['w'] ?? ''}';
  }

  static Map<String, dynamic>? _decode(String? payload) {
    if (payload == null || !payload.startsWith('{')) return null;
    try {
      final m = jsonDecode(payload);
      return m is Map<String, dynamic> && m['k'] == 'wfalarm' ? m : null;
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, DateTime>> _load() async {
    if (_known != null) return _known!;
    final known = <String, DateTime>{};
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null) {
        (jsonDecode(raw) as Map).forEach((k, v) {
          final d = DateTime.tryParse('$v');
          if (d != null) known['$k'] = d;
        });
      }
    } catch (_) {}
    return _known = known;
  }

  static Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode({for (final e in _known!.entries) e.key: e.value.toIso8601String()}));
    } catch (_) {}
  }

  /// Makes this phone's alarms match [wanted]: new or moved targets are set,
  /// finished or removed ones are cancelled. An alarm whose ring time has
  /// passed is left alone (it rang, or was snoozed).
  static Future<void> sync(List<WorkflowAlarm> wanted, {DateTime? now}) async {
    final known = await _load();
    final n = now ?? DateTime.now();
    final keys = {for (final a in wanted) a.key};
    var changed = false;
    for (final k in known.keys.toList()) {
      if (!keys.contains(k)) {
        await _cancel(k);
        known.remove(k);
        changed = true;
      }
    }
    for (final a in wanted) {
      if (!a.dueAt.isAfter(n)) continue; // already due: nothing to warn about
      // Set less than 5 minutes ahead: ring in a moment instead.
      final ring = a.ringAt.isAfter(n) ? a.ringAt : n.add(const Duration(seconds: 5));
      final before = known[a.key];
      // Already set for this time; or inside the last 5 minutes, where it has
      // rung (or been snoozed) already.
      if (before != null && (before == a.ringAt || !a.ringAt.isAfter(n))) continue;
      await _schedule(a, ring);
      known[a.key] = ring;
      changed = true;
    }
    if (changed) await _save();
  }

  /// Cancels every alarm this phone set (signing out).
  static Future<void> cancelAll() async {
    final known = await _load();
    for (final k in known.keys.toList()) {
      await _cancel(k);
    }
    known.clear();
    await _save();
  }

  static Future<void> _cancel(String key) async {
    debugScheduled.remove(key);
    if (_testing || !_onPhone) return;
    try {
      await _plugin.cancel(WorkflowAlarm.idFor(key));
    } catch (_) {}
  }

  static Future<void> _schedule(WorkflowAlarm a, DateTime ring) async {
    if (_testing || !_onPhone) {
      debugScheduled[a.key] = ring;
      return;
    }
    await _zoned(a.id, a.title, a.body, ring, payloadFor(a));
  }

  static Future<void> _zoned(int id, String title, String body, DateTime at, String payload) async {
    _initTz();
    final when = tz.TZDateTime.from(at, tz.local);
    for (final mode in [
      AndroidScheduleMode.alarmClock,
      AndroidScheduleMode.exactAllowWhileIdle,
      AndroidScheduleMode.inexactAllowWhileIdle,
    ]) {
      try {
        await _plugin.zonedSchedule(
          id,
          title,
          body,
          when,
          _details,
          androidScheduleMode: mode,
          uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
          payload: payload,
        );
        return;
      } catch (e) {
        debugPrint('To-do alarm ($mode): $e');
      }
    }
  }

  /// "Remind me in 5 min": rings the same alarm again 5 minutes from now.
  /// Returns true when [response] was an alarm's snooze button.
  static Future<bool> handleAction(NotificationResponse response, {DateTime? now}) async {
    if (response.actionId != snoozeAction) return false;
    final m = _decode(response.payload);
    if (m == null) return false;
    final key = '${m['key'] ?? ''}';
    final at = (now ?? DateTime.now()).add(snoozeFor);
    final title = '${m['t'] ?? 'Connected to-do'}';
    final body = '${m['b'] ?? ''}';
    if (_testing || !_onPhone) {
      debugScheduled[key] = at;
    } else {
      await _zoned(WorkflowAlarm.idFor(key), title.startsWith('🔁') ? title : '🔁 $title', body, at, response.payload!);
    }
    final known = await _load();
    known[key] = at;
    await _save();
    return true;
  }
}

/// Runs when an alarm button is pressed while the app is closed.
@pragma('vm:entry-point')
Future<void> workflowAlarmBackgroundAction(NotificationResponse response) async {
  if (response.actionId != WorkflowAlarmService.snoozeAction) return;
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  try {
    await FlutterLocalNotificationsPlugin().initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      ),
    );
  } catch (_) {}
  await WorkflowAlarmService.handleAction(response);
}
