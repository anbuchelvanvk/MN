import '../../core/widgets/work_dept.dart';
import 'package:flutter/material.dart';
import '../workflows/workflow_screens.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/add_todo_dialog.dart';
import '../../core/widgets/carry_note.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../providers/ecosystem_provider.dart';
import '../../core/widgets/task_action_dialogs.dart';
import '../../core/widgets/todo_actions.dart';

/// The signed-in person's whole to-do list (every task, with its time),
/// shown on the Work page and on every role's own tab.
class MyTodoListCard extends StatelessWidget {
  const MyTodoListCard({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<EcosystemProvider>();
    // People in more than one department: the one they are working in.
    final tasks = List.of(provider.myWorkTasks);
    // Pending first, then by time of day; completed at the end
    int minutes(String due) {
      final t = EcosystemProvider.parseTaskDue(due, now: DateTime(2000, 1, 1));
      return t == null ? 24 * 60 : t.hour * 60 + t.minute;
    }

    tasks.sort((a, b) {
      final da = a.status == 'completed' ? 1 : 0;
      final db = b.status == 'completed' ? 1 : 0;
      if (da != db) return da.compareTo(db);
      return minutes(a.due).compareTo(minutes(b.due));
    });
    // Connected to-do steps that are mine now count as pending too.
    final pending = tasks.where((t) => t.status != 'completed').length + provider.myWorkflowActions.length;
    final completed = tasks.where((t) => t.status == 'completed').length;


    return KitCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const KitIcon(Icons.checklist_rounded, Color(0xFFD97706)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('To-Do list', style: kitTitle(16)),
                    Text('$pending pending · $completed done', style: kitBody(12.5)),
                  ],
                ),
              ),
              KitChipButton(
                buttonKey: const Key('work_add_todo'),
                label: 'Add One',
                icon: Icons.add_rounded,
                onTap: () => showAddPersonalTodoDialog(context, provider),
              ),
            ],
          ),
          if (provider.worksInManyDepts) ...[
            const SizedBox(height: 8),
            const WorkDeptChip(),
          ],
          const SizedBox(height: 10),
          // Steps of connected to-dos (workflows) waiting for me.
          const MyConnectedTodos(),
          if (tasks.isEmpty && provider.myWorkflowActions.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text('Nothing on your list yet.', textAlign: TextAlign.center, style: kitBody(13)),
            ),
          for (final task in tasks)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Material(
                color: task.status == 'completed' ? const Color(0xFFF0FDF4) : AppColors.surfaceAlt,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  // Act on the to-do right here: complete it (or undo).
                  key: ValueKey('work_todo_${task.id}'),
                  onTap: () => TaskActionDialogs.handleTaskTap(context, provider, task),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(
                            task.status == 'completed'
                                ? Icons.check_circle_rounded
                                : (task.isWaitingPostponed ? Icons.schedule_rounded : Icons.radio_button_unchecked),
                            size: 20,
                            color: task.status == 'completed'
                                ? const Color(0xFF10B981)
                                : (task.isWaitingPostponed ? const Color(0xFF6366F1) : const Color(0xFFD97706)),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                task.title,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.outfit(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: task.isWaitingPostponed ? AppColors.textSecondary : AppColors.textDark,
                                  decoration: task.status == 'completed' ? TextDecoration.lineThrough : null,
                                ),
                              ),
                              TodoMetaLine(task, fontSize: 12),
                              TodoCreatedLine(task),
                              TaskDescription(task, fontSize: 13, maxLines: 3),
                              CarryNote(task, fontSize: 12),
                              MissNote(task, fontSize: 12),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
