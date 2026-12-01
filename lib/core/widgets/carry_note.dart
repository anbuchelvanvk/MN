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
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.history_rounded, size: fontSize + 2, color: const Color(0xFFB45309)),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              note,
              key: ValueKey('carry_${task.id}'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.outfit(
                fontSize: fontSize,
                fontStyle: FontStyle.italic,
                fontWeight: FontWeight.w500,
                color: const Color(0xFFB45309),
              ),
            ),
          ),
        ],
      ),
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

/// "Not completed on 1 Dec: (reason) · moved to 3 Dec" under a to-do, so the
/// person, their team lead and the CEO all see why.
class MissNote extends StatelessWidget {
  final TaskItem task;
  final double fontSize;
  const MissNote(this.task, {super.key, this.fontSize = 11});

  static const _m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static String _day(String key) {
    final d = DateTime.tryParse(key);
    return d == null ? key : '${d.day} ${_m[d.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    final miss = task.lastMiss;
    if (miss == null || task.isCompleted) return const SizedBox.shrink();
    final moved = (miss['to'] ?? '').isNotEmpty && !task.isDefaultSop ? ' · moved to ${_day(miss['to']!)}' : '';
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.event_busy_rounded, size: fontSize + 2, color: const Color(0xFFDC2626)),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              'Not completed on ${_day(miss['on'] ?? '')}: ${miss['reason'] ?? ''}$moved',
              key: ValueKey('miss_${task.id}'),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.outfit(fontSize: fontSize, fontWeight: FontWeight.w500, color: const Color(0xFFB91C1C)),
            ),
          ),
        ],
      ),
    );
  }
}
