import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/services/reminder_alarm_service.dart';
import '../models/reminder_model.dart';
import '../services/firebase_employee_service.dart';
import 'ecosystem_provider.dart';

/// The signed-in person's reminders (collection `reminders`, only theirs),
/// with this phone's alarms kept in step. Owned by [EcosystemProvider]
/// (`eco.reminders`).
class ReminderStore extends ChangeNotifier {
  ReminderStore(this.eco);

  final EcosystemProvider eco;
  final FirebaseEmployeeService _svc = FirebaseEmployeeService();
  StreamSubscription? _sub;
  Timer? _ticker;
  List<Reminder> _items = [];
  static int _seq = 0;

  String get _me => eco.currentEmployee.id;

  /// Every reminder, soonest first.
  List<Reminder> get all => List.unmodifiable(_items..sort((a, b) => a.at.compareTo(b.at)));
  List<Reminder> get upcoming => all.where((r) => !r.isDone && !r.isDue()).toList();
  List<Reminder> get past => all.where((r) => r.isDone).toList().reversed.toList();

  /// Went off and not closed yet: shown in the alarm pop-up.
  List<Reminder> get ringing => all.where((r) => r.isDue()).toList();

  void subscribe() {
    cancel();
    final me = _me;
    if (me.isEmpty) return;
    try {
      _sub = _svc.streamWhere('reminders', 'empId', me).listen((rows) {
        _items = [for (final r in rows) Reminder.fromMap(r)];
        // Reminders set on another phone ring here too.
        for (final r in _items) {
          ReminderAlarmService.schedule(r);
        }
        checkDue();
        notifyListeners();
      }, onError: (e) => debugPrint('Reminders stream note: $e'));
    } catch (e) {
      debugPrint('Reminders stream error: $e');
    }
    _ticker = Timer.periodic(const Duration(seconds: 15), (_) => checkDue());
  }

  void cancel() {
    _sub?.cancel();
    _sub = null;
    _ticker?.cancel();
    _ticker = null;
  }

  /// Marks reminders whose time has come as ringing (the pop-up shows them).
  void checkDue() {
    var changed = false;
    for (var i = 0; i < _items.length; i++) {
      final r = _items[i];
      if (r.isScheduled && r.isDue()) {
        _items[i] = r.copyWith(status: 'ringing');
        _save(_items[i]);
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  // Merge, so the server's "already pushed" mark is kept.
  void _save(Reminder r) => _svc.saveDoc('reminders', r.id, r.toMap(), merge: true, what: 'reminder');

  /// Adds a reminder. Returns an error, or null when set.
  String? add({required String title, String note = '', String todoId = '', required DateTime at}) {
    if (title.trim().isEmpty) return 'Write what to remind you about.';
    if (!at.isAfter(DateTime.now())) return 'Pick a time in the future.';
    final r = Reminder(
      id: 'REM-${DateTime.now().millisecondsSinceEpoch}-${(_seq++).toRadixString(36)}',
      empId: _me,
      title: title.trim(),
      note: note.trim(),
      todoId: todoId,
      at: at,
      createdAt: DateTime.now(),
    );
    _items.add(r);
    notifyListeners();
    _save(r);
    ReminderAlarmService.schedule(r);
    return null;
  }

  Reminder? byId(String id) => _items.where((r) => r.id == id).firstOrNull;

  /// Close: stops the alarm and keeps it in the list as done.
  void close(String id) {
    final i = _items.indexWhere((r) => r.id == id);
    if (i == -1) return;
    _items[i] = _items[i].copyWith(status: 'done');
    ReminderAlarmService.cancel(_items[i]);
    notifyListeners();
    _save(_items[i]);
  }

  /// Delete: removes it (and its alarm) for good.
  void delete(String id) {
    final r = byId(id);
    if (r == null) return;
    _items.removeWhere((x) => x.id == id);
    ReminderAlarmService.cancel(r);
    notifyListeners();
    _svc.deleteDoc('reminders', id, what: 'reminder');
  }

  /// Reset: rings again at a new time (also for one already done).
  String? reset(String id, DateTime at, {String? title, String? note}) {
    final i = _items.indexWhere((r) => r.id == id);
    if (i == -1) return 'Reminder not found.';
    if (!at.isAfter(DateTime.now())) return 'Pick a time in the future.';
    if (title != null && title.trim().isEmpty) return 'Write what to remind you about.';
    _items[i] = _items[i].copyWith(at: at, status: 'scheduled', title: title?.trim(), note: note?.trim());
    notifyListeners();
    _save(_items[i]);
    ReminderAlarmService.schedule(_items[i]);
    return null;
  }

  /// For tests: put a reminder in as if it came from the server.
  @visibleForTesting
  void debugPut(Reminder r) {
    _items.removeWhere((x) => x.id == r.id);
    _items.add(r);
    notifyListeners();
  }
}
