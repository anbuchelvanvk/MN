import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../core/services/push_notification_service.dart';
import '../../core/services/reminder_alarm_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/reminder_model.dart';
import '../../providers/ecosystem_provider.dart';

const _m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _w = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String reminderWhen(DateTime d) {
  final n = DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = day.difference(today).inDays;
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final t = '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour >= 12 ? 'PM' : 'AM'}';
  final label = diff == 0
      ? 'Today'
      : (diff == 1 ? 'Tomorrow' : (diff == -1 ? 'Yesterday' : '${_w[d.weekday - 1]}, ${d.day} ${_m[d.month - 1]}'));
  return '$label, $t';
}

/// Date then time pickers; null when cancelled.
Future<DateTime?> pickReminderTime(BuildContext context, {DateTime? initial}) async {
  final n = DateTime.now();
  final start = initial != null && initial.isAfter(n) ? initial : n.add(const Duration(minutes: 30));
  final day = await showDatePicker(
    context: context,
    initialDate: start,
    firstDate: DateTime(n.year, n.month, n.day),
    lastDate: DateTime(n.year + 1, n.month, n.day),
  );
  if (day == null || !context.mounted) return null;
  final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(start));
  if (t == null) return null;
  return DateTime(day.year, day.month, day.day, t.hour, t.minute);
}

/// "Reminder": set reminders for your to-dos or any work; at the time the
/// phone rings an alarm, shows a pop-up and gets a push.
class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key});

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  int _tab = 0; // upcoming, done

  void _msg(String text, {bool bad = false}) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text), backgroundColor: bad ? const Color(0xFFDC2626) : null));

  Future<void> _reset(EcosystemProvider eco, Reminder r) async {
    final at = await pickReminderTime(context, initial: r.at);
    if (at == null || !mounted) return;
    final err = eco.reminders.reset(r.id, at);
    _msg(err ?? 'Reminder set for ${reminderWhen(at)}.', bad: err != null);
  }

  Future<void> _delete(EcosystemProvider eco, Reminder r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this reminder?'),
        content: Text('"${r.title}" and its alarm are removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            key: const Key('reminder_delete_confirm'),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) eco.reminders.delete(r.id);
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final store = eco.reminders;
    final ringing = store.ringing;
    final list = _tab == 0 ? [...ringing, ...store.upcoming] : store.past;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Reminder', subtitle: 'An alarm at the time you choose'),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('reminder_new'),
        onPressed: () => showNewReminderSheet(context),
        icon: const Icon(Icons.add_alarm_rounded),
        label: const Text('New reminder'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          KitSegmented(
            options: [
              (Icons.alarm_rounded, 'Upcoming (${ringing.length + store.upcoming.length})'),
              (Icons.check_circle_rounded, 'Done (${store.past.length})'),
            ],
            selected: _tab,
            onSelected: (i) => setState(() => _tab = i),
          ),
          const SizedBox(height: 12),
          if (list.isEmpty)
            KitEmptyState(
              icon: Icons.alarm_add_rounded,
              title: _tab == 0 ? 'No reminders set' : 'Nothing done yet',
              message: 'Tap "New reminder" to be reminded of a to-do or any work at a set time.',
            ),
          for (final r in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: KitCard(
                key: Key('reminder_${r.id}'),
                borderColor: r.isDue() ? const Color(0xFFDC2626) : null,
                padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(r.isDue() ? Icons.alarm_on_rounded : (r.isDone ? Icons.alarm_off_rounded : Icons.alarm_rounded),
                            color: r.isDue() ? const Color(0xFFDC2626) : (r.isDone ? AppColors.textMuted : AppColors.primary)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(r.title, style: kitTitle(15)),
                              Text(
                                r.isDue() ? 'Ringing now · ${reminderWhen(r.at)}' : reminderWhen(r.at),
                                style: kitBody(12.5).copyWith(
                                    color: r.isDue() ? const Color(0xFFDC2626) : AppColors.textSecondary,
                                    fontWeight: FontWeight.w600),
                              ),
                              if (r.note.isNotEmpty) Text(r.note, style: kitBody(12.5)),
                              if (r.todoId.isNotEmpty) Text('For a to-do', style: kitBody(11.5)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 4,
                      children: [
                        if (r.isDue())
                          TextButton.icon(
                            key: Key('reminder_close_${r.id}'),
                            onPressed: () => store.close(r.id),
                            icon: const Icon(Icons.alarm_off_rounded, size: 18),
                            label: const Text('Close'),
                          ),
                        TextButton.icon(
                          key: Key('reminder_reset_${r.id}'),
                          onPressed: () => _reset(eco, r),
                          icon: const Icon(Icons.restart_alt_rounded, size: 18),
                          label: const Text('Reset'),
                        ),
                        TextButton.icon(
                          key: Key('reminder_delete_${r.id}'),
                          style: TextButton.styleFrom(foregroundColor: const Color(0xFFDC2626)),
                          onPressed: () => _delete(eco, r),
                          icon: const Icon(Icons.delete_outline_rounded, size: 18),
                          label: const Text('Delete'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Future<void> showNewReminderSheet(BuildContext context, {String? todoId, String? title}) {
  final eco = context.read<EcosystemProvider>();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => ChangeNotifierProvider.value(value: eco, child: _NewReminderSheet(todoId: todoId, title: title)),
  );
}

class _NewReminderSheet extends StatefulWidget {
  final String? todoId;
  final String? title;
  const _NewReminderSheet({this.todoId, this.title});

  @override
  State<_NewReminderSheet> createState() => _NewReminderSheetState();
}

class _NewReminderSheetState extends State<_NewReminderSheet> {
  late final TextEditingController _title = TextEditingController(text: widget.title ?? '');
  final _note = TextEditingController();
  late String _todoId = widget.todoId ?? '';
  DateTime? _at;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  void _quick(Duration d) => setState(() {
        _at = DateTime.now().add(d);
        _error = null;
      });

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final todos = eco.myWorkTasks.where((t) => !t.isCompleted).toList();
    final n = DateTime.now();
    final tomorrow10 = DateTime(n.year, n.month, n.day + 1, 10);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('New reminder', style: kitTitle(18)),
            const SizedBox(height: 12),
            if (todos.isNotEmpty) ...[
              DropdownButtonFormField<String>(
                key: const Key('reminder_todo'),
                isExpanded: true,
                value: _todoId.isEmpty ? '' : _todoId,
                decoration: const InputDecoration(labelText: 'For', border: OutlineInputBorder()),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Custom work (type below)')),
                  for (final t in todos)
                    DropdownMenuItem(value: t.id, child: Text('To-do: ${t.title}', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() {
                  _todoId = v ?? '';
                  final t = todos.where((x) => x.id == _todoId).firstOrNull;
                  if (t != null) _title.text = t.title;
                }),
              ),
              const SizedBox(height: 10),
            ],
            TextField(
              key: const Key('reminder_title'),
              controller: _title,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Remind me to…', border: OutlineInputBorder()),
              onChanged: (_) => setState(() => _error = null),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('reminder_note'),
              controller: _note,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Note (optional)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 6, runSpacing: 4, children: [
              ActionChip(key: const Key('reminder_in15'), label: const Text('In 15 min'), onPressed: () => _quick(const Duration(minutes: 15))),
              ActionChip(label: const Text('In 1 hour'), onPressed: () => _quick(const Duration(hours: 1))),
              ActionChip(label: const Text('Tomorrow 10 AM'), onPressed: () => setState(() => _at = tomorrow10)),
            ]),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('reminder_pick_time'),
              icon: const Icon(Icons.event_rounded),
              label: Text(_at == null ? 'Pick date & time' : reminderWhen(_at!)),
              onPressed: () async {
                final at = await pickReminderTime(context, initial: _at);
                if (at != null) setState(() => _at = at);
              },
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(_error!, style: const TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.w600)),
              ),
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const Key('reminder_save'),
              icon: const Icon(Icons.alarm_add_rounded),
              label: const Text('Set reminder'),
              onPressed: () {
                if (_at == null) {
                  setState(() => _error = 'Pick when to remind you.');
                  return;
                }
                final err = eco.reminders.add(title: _title.text, note: _note.text, todoId: _todoId, at: _at!);
                if (err != null) {
                  setState(() => _error = err);
                  return;
                }
                // Android: exact alarms need the person's OK once.
                ReminderAlarmService.askForExactAlarms();
                Navigator.pop(context);
                ScaffoldMessenger.maybeOf(context)
                    ?.showSnackBar(SnackBar(content: Text('Reminder set for ${reminderWhen(_at!)}.')));
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Full-screen alarm pop-up over the whole app when a reminder is due, with
/// Close, Reset and Delete. Placed above every page (in the app's builder).
class ReminderAlarmOverlay extends StatelessWidget {
  final Widget child;
  const ReminderAlarmOverlay({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    EcosystemProvider? eco;
    try {
      eco = context.watch<EcosystemProvider>();
    } catch (_) {}
    final ringing = eco?.reminders.ringing ?? const <Reminder>[];
    if (eco == null || ringing.isEmpty || !eco.isLoggedIn) return child;
    final r = ringing.first;
    return Stack(
      children: [
        child,
        Positioned.fill(
          child: Material(
            key: const Key('reminder_alarm_overlay'),
            color: Colors.black.withOpacity(0.55),
            child: SafeArea(
              child: Center(
                child: Container(
                  margin: const EdgeInsets.all(24),
                  padding: const EdgeInsets.fromLTRB(22, 24, 22, 16),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.alarm_on_rounded, size: 56, color: Color(0xFFDC2626)),
                      const SizedBox(height: 8),
                      Text('Reminder', style: GoogleFonts.outfit(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textMuted)),
                      const SizedBox(height: 4),
                      Text(r.title, textAlign: TextAlign.center, style: kitTitle(20)),
                      if (r.note.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(r.note, textAlign: TextAlign.center, style: kitBody(14)),
                      ],
                      const SizedBox(height: 6),
                      Text(reminderWhen(r.at), style: kitBody(13)),
                      if (ringing.length > 1)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text('+${ringing.length - 1} more', style: kitBody(12)),
                        ),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          key: const Key('alarm_close'),
                          style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFDC2626), padding: const EdgeInsets.symmetric(vertical: 14)),
                          onPressed: () => eco!.reminders.close(r.id),
                          icon: const Icon(Icons.alarm_off_rounded),
                          label: const Text('Close'),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              key: const Key('alarm_reset'),
                              onPressed: () async {
                                final nav = PushNotificationService.navigatorKey.currentContext;
                                if (nav == null) return;
                                final at = await pickReminderTime(nav, initial: DateTime.now().add(const Duration(minutes: 10)));
                                if (at != null) eco!.reminders.reset(r.id, at);
                              },
                              icon: const Icon(Icons.restart_alt_rounded),
                              label: const Text('Reset'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              key: const Key('alarm_delete'),
                              style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFDC2626)),
                              onPressed: () => eco!.reminders.delete(r.id),
                              icon: const Icon(Icons.delete_outline_rounded),
                              label: const Text('Delete'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
