import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../models/task_model.dart';
import '../../providers/ecosystem_provider.dart';
import '../theme/app_colors.dart';
import 'add_todo_dialog.dart';
import 'undo_snack.dart';

/// "Created 28 Nov 2026" under a to-do.
class TodoCreatedLine extends StatelessWidget {
  final TaskItem task;
  final double fontSize;
  const TodoCreatedLine(this.task, {super.key, this.fontSize = 12});

  @override
  Widget build(BuildContext context) {
    final on = context.read<EcosystemProvider>().todoCreatedOn(task);
    if (on == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        'Created ${TaskItem.dayLabel(on)}',
        key: ValueKey('created_${task.id}'),
        style: GoogleFonts.outfit(fontSize: fontSize, color: const Color(0xFF64748B)),
      ),
    );
  }
}

/// Edit and Delete for the to-do that was tapped, with the day it was made.
/// A to-do that counts on the scorecard says why it cannot be deleted.
///
/// Sits inside the box that opens on a tap; both buttons close that box first.
class TodoActionBar extends StatelessWidget {
  final EcosystemProvider eco;
  final TaskItem task;
  const TodoActionBar({super.key, required this.eco, required this.task});

  @override
  Widget build(BuildContext context) {
    final created = eco.todoCreatedOn(task);
    final canEdit = eco.todoEditBlock(task) == null;
    final keep = eco.todoDeleteBlock(task);

    // Closes the box, then carries on from the page under it.
    void closeThen(void Function(BuildContext page) next) {
      final nav = Navigator.of(context);
      nav.pop();
      next(nav.context);
    }

    Widget button(String key, String label, IconData icon, Color c, void Function(BuildContext page) next) =>
        OutlinedButton.icon(
          key: Key(key),
          style: OutlinedButton.styleFrom(
            foregroundColor: c,
            side: BorderSide(color: c.withOpacity(0.45)),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            minimumSize: const Size(0, 36),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          icon: Icon(icon, size: 16),
          label: Text(label),
          onPressed: () => closeThen(next),
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // One line, so the box's main button stays on screen on small phones
        // (with very large text the buttons go under the date).
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 6,
          children: [
            if (created != null)
              Text(
                'Created ${TaskItem.dayLabel(created)}',
                key: const Key('todo_created'),
                style: GoogleFonts.outfit(fontSize: 13, color: AppColors.textSecondary),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (canEdit)
                  button('todo_edit', 'Edit', Icons.edit_outlined, AppColors.primary,
                      (page) => showEditTodoDialog(page, eco, task)),
                if (keep == null)
                  button('todo_delete', 'Delete', Icons.delete_outline_rounded, AppColors.ragRed,
                      (page) => confirmDeleteTodo(page, eco, task)),
              ],
            ),
          ],
        ),
        if (keep != null) ...[
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.lock_outline_rounded, size: 16, color: AppColors.textMuted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  keep,
                  key: const Key('todo_delete_locked'),
                  style: GoogleFonts.outfit(fontSize: 13, color: AppColors.textSecondary, height: 1.3),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Asks, then deletes [task]; it can be put back with Undo for a few seconds.
Future<void> confirmDeleteTodo(BuildContext context, EcosystemProvider eco, TaskItem task) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Delete this to-do?'),
      content: Text('"${task.title}" is removed from the list. You can undo this for a few seconds.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(
          key: const Key('todo_delete_confirm'),
          style: FilledButton.styleFrom(backgroundColor: AppColors.ragRed),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  if (eco.deletePersonalTodo(task.id)) showUndoSnack(context, 'To-do deleted', eco.restoreLastDeletedTodo);
}
