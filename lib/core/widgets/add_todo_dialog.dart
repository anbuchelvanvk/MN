import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/task_model.dart';
import '../../providers/ecosystem_provider.dart';
import '../theme/app_colors.dart';

/// The one "Add To-Do" dialog used everywhere in the app (home page, My Tasks).
/// Collects a title, an optional description, the day and time it is due,
/// whether it repeats every day, and its priority.
Future<void> showAddPersonalTodoDialog(
  BuildContext context,
  EcosystemProvider eco, {
  String? empId,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _AddTodoDialog(eco: eco, empId: empId ?? eco.activeEmpId, hostContext: context),
  );
}

class _AddTodoDialog extends StatefulWidget {
  final EcosystemProvider eco;
  final String empId;
  final BuildContext hostContext;
  const _AddTodoDialog({required this.eco, required this.empId, required this.hostContext});

  @override
  State<_AddTodoDialog> createState() => _AddTodoDialogState();
}

class _AddTodoDialogState extends State<_AddTodoDialog> {
  static const _priorities = ['Standard', 'High', 'Critical SLA'];
  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  TimeOfDay _due = const TimeOfDay(hour: 18, minute: 0);
  DateTime _date = TaskItem.planningDay();
  bool _daily = false;
  String _priority = 'Standard';
  String? _error;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  String get _dateLabel {
    final n = DateTime.now();
    bool same(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
    final base = '${_date.day} ${_months[_date.month - 1]}';
    if (same(_date, n)) return 'Today, $base';
    if (same(_date, n.add(const Duration(days: 1)))) return 'Tomorrow, $base';
    return '$base ${_date.year}';
  }

  Future<void> _pickDate() async {
    final n = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: TaskItem.planningDay(n),
      lastDate: DateTime(n.year + 1, n.month, n.day),
    );
    if (picked != null) setState(() => _date = picked);
  }

  String _fmt(TimeOfDay t) {
    final h = t.hourOfPeriod == 0 ? 12 : t.hourOfPeriod;
    final m = t.minute.toString().padLeft(2, '0');
    return '${h.toString().padLeft(2, '0')}:$m ${t.period == DayPeriod.am ? 'AM' : 'PM'}';
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _due);
    if (picked != null) setState(() => _due = picked);
  }

  void _save() {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Please enter what needs to be done');
      return;
    }
    widget.eco.addEmployeePersonalTodo(
      empId: widget.empId,
      title: title,
      description: _descCtrl.text,
      dueTime: _fmt(_due),
      priority: _priority,
      forDay: _date,
      daily: _daily,
    );
    Navigator.pop(context);
    ScaffoldMessenger.maybeOf(widget.hostContext)?.showSnackBar(
      SnackBar(
        backgroundColor: const Color(0xFF059669),
        content: Text(_daily
            ? 'Daily to-do "$title" added for ${_fmt(_due)} every day.'
            : 'To-do "$title" added for ${_dateLabel.split(',').first}, ${_fmt(_due)}.'),
      ),
    );
  }

  Widget _pickerTile({required Key key, required IconData icon, required String text, VoidCallback? onTap}) => Material(
        key: key,
        color: onTap == null ? const Color(0xFFF3F4F6) : const Color(0xFFFDFAFC),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Ink(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.line),
            ),
            child: Row(
              children: [
                Icon(icon, size: 19, color: AppColors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.outfit(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textDark),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          text,
          style: GoogleFonts.outfit(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: AppColors.textSecondary,
          ),
        ),
      );

  Widget _priorityButton(String p) {
    final selected = _priority == p;
    final color = switch (p) {
      'High' => const Color(0xFFD97706),
      'Critical SLA' => AppColors.ragRed,
      _ => AppColors.primary,
    };
    return Material(
      color: selected ? color : Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _priority = p),
        child: Ink(
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? color : AppColors.line),
          ),
          child: Center(
            child: Text(
              p == 'Critical SLA' ? 'Critical' : p,
              maxLines: 1,
              style: GoogleFonts.outfit(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : AppColors.textDark,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 6),
      contentPadding: const EdgeInsets.fromLTRB(22, 8, 22, 4),
      actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      title: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              gradient: AppColors.primaryGradient,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.add_task_rounded, color: Colors.white, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'New to-do',
              style: GoogleFonts.outfit(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: AppColors.textDark,
              ),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // People in more than one department: where this to-do goes.
            if (widget.eco.worksInManyDepts) ...[
              Text('For ${widget.eco.workingDept}', key: const ValueKey('add_todo_dept'),
                  style: GoogleFonts.outfit(fontSize: 12.5, fontWeight: FontWeight.w700, color: const Color(0xFF6D28D9))),
              const SizedBox(height: 8),
            ],
            _label('What needs to be done?'),
            TextField(
              key: const ValueKey('add_todo_title'),
              controller: _titleCtrl,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _save(),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              decoration: InputDecoration(
                hintText: 'e.g. Call customer, post reel',
                errorText: _error,
              ),
            ),
            const SizedBox(height: 16),
            _label('Description (optional)'),
            TextField(
              key: const ValueKey('add_todo_description'),
              controller: _descCtrl,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(hintText: 'Any details: which product, customer, link...'),
            ),
            const SizedBox(height: 16),
            _label(_daily ? 'Starts' : 'Date / time'),
            Row(
              children: [
                Expanded(
                  child: _pickerTile(
                    key: const ValueKey('add_todo_date'),
                    icon: Icons.event_rounded,
                    text: _daily ? 'Every day' : _dateLabel,
                    onTap: _daily ? null : _pickDate,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _pickerTile(
                    key: const ValueKey('add_todo_time'),
                    icon: Icons.schedule_rounded,
                    text: _fmt(_due),
                    onTap: _pickTime,
                  ),
                ),
              ],
            ),
            if (DateTime.now().hour >= TaskItem.reportHour && !_daily)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  "Today's 9 PM report has gone out, so new to-dos start from tomorrow.",
                  key: const ValueKey('add_todo_after9'),
                  style: GoogleFonts.outfit(fontSize: 12, color: const Color(0xFFB45309)),
                ),
              ),
            const SizedBox(height: 6),
            CheckboxListTile(
              key: const ValueKey('add_todo_daily'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _daily,
              activeColor: AppColors.primary,
              onChanged: (v) => setState(() => _daily = v ?? false),
              title: Text('Do this every day?',
                  style: GoogleFonts.outfit(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textDark)),
              subtitle: Text(
                _daily ? 'Comes back on your list every day at this time.' : 'Only for ${_dateLabel.split(',').first.toLowerCase()}.',
                style: GoogleFonts.outfit(fontSize: 12.5, color: AppColors.textMuted),
              ),
            ),
            const SizedBox(height: 8),
            _label('Priority'),
            Row(
              children: [
                for (int i = 0; i < _priorities.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(child: _priorityButton(_priorities[i])),
                ],
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          style: TextButton.styleFrom(foregroundColor: AppColors.textMuted),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Add To-Do')),
      ],
    );
  }
}
