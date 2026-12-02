import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/task_model.dart';

/// Small note under a to-do that was not finished on its day and moved to
/// today, e.g. "Moved from yesterday's to-do · not completed yesterday".
class CarryNote extends StatelessWidget {
  final TaskItem task;
  final double fontSize;
  const CarryNote(this.task, {super.key, this.fontSize = 11});

  @override
  Widget build(BuildContext context) {
    final note = task.carryNote();
    if (note == null) return const SizedBox.shrink();
    return _NoteBox(
      icon: Icons.history_rounded,
      color: const Color(0xFFB45309),
      bg: const Color(0xFFFFFBEB),
      head: note,
      fontSize: fontSize,
      textKey: ValueKey('carry_${task.id}'),
    );
  }
}

/// The optional description under a to-do's title.
class TaskDescription extends StatelessWidget {
  final TaskItem task;
  final double fontSize;
  final int maxLines;
  const TaskDescription(this.task, {super.key, this.fontSize = 12, this.maxLines = 3});

  @override
  Widget build(BuildContext context) {
    final d = task.description?.trim() ?? '';
    if (d.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        d,
        key: ValueKey('desc_${task.id}'),
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.outfit(fontSize: fontSize, color: const Color(0xFF64748B), height: 1.3),
      ),
    );
  }
}

/// A full-width tinted note under a to-do (postponed, moved, reasons).
class _NoteBox extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color bg;
  final String head;
  final String? body;
  final double fontSize;
  final Key? textKey;
  const _NoteBox({
    required this.icon,
    required this.color,
    required this.bg,
    required this.head,
    this.body,
    required this.fontSize,
    this.textKey,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: fontSize + 3, color: color),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: head, style: const TextStyle(fontWeight: FontWeight.w700)),
                if ((body ?? '').isNotEmpty) TextSpan(text: String.fromCharCode(10) + body!),
              ]),
              key: textKey,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.outfit(fontSize: fontSize, color: color, height: 1.3),
            ),
          ),
        ],
      ),
    );
  }
}

/// Time, "Daily" and the to-do's list in one quiet line under the title,
/// e.g. "10:00 AM · Daily · Personal".
class TodoMetaLine extends StatelessWidget {
  final TaskItem task;
  final double fontSize;
  const TodoMetaLine(this.task, {super.key, this.fontSize = 11.5});

  @override
  Widget build(BuildContext context) {
    var cat = task.category.trim();
    if (cat.startsWith('Daily: ')) cat = cat.substring(7);
    if (cat.startsWith('Daily:')) cat = cat.substring(6).trim();
    final parts = <String>[
      if (task.due.trim().isNotEmpty) task.due.trim(),
      if (task.isDefaultSop) 'Daily',
      if (!task.isWaitingPostponed && task.futureDayLabel() != null) task.futureDayLabel()!,
      if (cat.isNotEmpty && task.copyOf == null && cat.toLowerCase() != 'daily') cat,
      if (task.groupIds.length > 1) 'Group of ${task.groupIds.length}',
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        children: [
          Icon(Icons.schedule_rounded, size: fontSize + 1, color: const Color(0xFF94A3B8)),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              parts.join('  ·  '),
              key: ValueKey('meta_${task.id}'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.outfit(fontSize: fontSize, fontWeight: FontWeight.w600, color: const Color(0xFF64748B)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Why a to-do was not completed and where it went, so the person, their
/// team lead and the CEO all see it:
/// - waiting: "Postponed to tomorrow"
/// - its day came: "Postponed from yesterday"
/// - brought back: "Brought back to today"
/// - an every-day to-do's undone copy: "Yesterday's pending"
class MissNote extends StatelessWidget {
  final TaskItem task;
  final double fontSize;
  const MissNote(this.task, {super.key, this.fontSize = 11});

  static const _m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static String _day(String key) {
    final d = DateTime.tryParse(key);
    return d == null ? key : '${d.day} ${_m[d.month - 1]}';
  }

  /// "today", "yesterday", "tomorrow" or "1 Dec".
  static String rel(String key, [DateTime? now]) {
    final d = DateTime.tryParse(key);
    if (d == null) return key;
    final n = now ?? DateTime.now();
    final diff = DateTime(d.year, d.month, d.day).difference(DateTime(n.year, n.month, n.day)).inDays;
    if (diff == 0) return 'today';
    if (diff == -1) return 'yesterday';
    if (diff == 1) return 'tomorrow';
    return _day(key);
  }

  /// The note's headline, or null when nothing is shown.
  static String? headline(TaskItem task, [DateTime? now]) {
    final miss = task.lastMiss;
    if (miss == null || task.isCompleted) return null;
    final today = TaskItem.dayKey(now ?? DateTime.now());
    final on = miss['on'] ?? '';
    final to = miss['to'] ?? '';
    final preponed = (miss['preponed'] ?? '').isNotEmpty;
    if (task.isDefaultSop) {
      // On later days the every-day to-do is simply today's work.
      if (on != today) return null;
      if (preponed) return 'Brought back to today';
      return 'Not completed today · pending moved to ${rel(to, now)}';
    }
    if (preponed) return 'Brought back to today (was postponed to ${rel(to, now)})';
    if (task.isWaitingPostponed) {
      return task.copyOf != null
          ? 'Pending from ${rel(on, now)} · set for ${rel(to, now)}'
          : 'Postponed to ${rel(to, now)}';
    }
    if (task.copyOf != null) {
      return rel(on, now) == 'yesterday' ? "Yesterday's pending" : 'Pending from ${_day(on)}';
    }
    return 'Postponed from ${rel(on, now)}';
  }

  @override
  Widget build(BuildContext context) {
    final head = headline(task);
    if (head == null) return const SizedBox.shrink();
    final miss = task.lastMiss!;
    final preponed = (miss['preponed'] ?? '').isNotEmpty;
    final waiting = task.isWaitingPostponed;
    final (icon, color, bg) = preponed
        ? (Icons.today_rounded, const Color(0xFF047857), const Color(0xFFECFDF5))
        : waiting
            ? (Icons.schedule_rounded, const Color(0xFF4338CA), const Color(0xFFEEF2FF))
            : (Icons.history_rounded, const Color(0xFFB45309), const Color(0xFFFFFBEB));
    final reason = (miss['reason'] ?? '').trim();
    return _NoteBox(
      icon: icon,
      color: color,
      bg: bg,
      head: head,
      body: reason.isEmpty ? null : 'Reason: $reason',
      fontSize: fontSize,
      textKey: ValueKey('miss_${task.id}'),
    );
  }
}
