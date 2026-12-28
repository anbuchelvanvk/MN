import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import '../theme/app_colors.dart';
import '../../models/employee_model.dart';
import '../../models/task_model.dart';
import '../../providers/ecosystem_provider.dart';
import '../../services/image_optimization_service.dart';
import 'assign_tasks_to_others_modal.dart';
import 'score_duty_sheet.dart';
import 'todo_actions.dart';
import '../../providers/konar_store.dart';
import '../../views/orders/online_orders_handler_screen.dart';

/// Unified To-Do Task Completion & Reversion Controller for All Roles
class TaskActionDialogs {
  /// Show completion modal with required comment box and optional image proof attachment
  static void showCompletionModal(
    BuildContext context,
    EcosystemProvider eco,
    TaskItem task,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _TaskCompletionModal(eco: eco, task: task),
    );
  }

  /// "Not completed": a reason (required) and the day it is postponed to,
  /// which the person must pick (no default). Returns true when saved.
  static Future<bool> showNotCompleted(BuildContext context, EcosystemProvider eco, TaskItem task) async {
    final reason = TextEditingController();
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day).add(const Duration(days: 1));
    DateTime? moveTo;
    String? error;
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    String label(DateTime d) => '${d == tomorrow ? 'Tomorrow' : wd[d.weekday - 1]}, ${d.day} ${m[d.month - 1]}';
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          Widget quick(String key, String text, DateTime d) {
            final on = moveTo == d;
            return ChoiceChip(
              key: Key(key),
              label: Text(text),
              selected: on,
              onSelected: (_) => set(() {
                moveTo = d;
                error = null;
              }),
            );
          }

          final picked = moveTo != null && moveTo != tomorrow && moveTo != tomorrow.add(const Duration(days: 1));
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Not completed: postpone',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.textDark)),
                  const SizedBox(height: 4),
                  Text(task.title, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                  const SizedBox(height: 14),
                  TextField(
                    key: const Key('not_completed_reason'),
                    controller: reason,
                    autofocus: true,
                    minLines: 2,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) => set(() => error = null),
                    decoration: const InputDecoration(
                      labelText: 'Why was it not completed? (required)',
                      hintText: 'e.g. Model was not available, shoot moved',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text('Postpone to (pick a day)', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      quick('postpone_tomorrow', label(tomorrow), tomorrow),
                      quick('postpone_day_after', label(tomorrow.add(const Duration(days: 1))),
                          tomorrow.add(const Duration(days: 1))),
                      ActionChip(
                        key: const Key('not_completed_date'),
                        avatar: const Icon(Icons.event_rounded, size: 16),
                        label: Text(picked ? label(moveTo!) : 'Other day'),
                        backgroundColor: picked ? const Color(0xFFE0E7FF) : null,
                        onPressed: () async {
                          final p = await showDatePicker(
                            context: ctx,
                            initialDate: moveTo ?? tomorrow,
                            firstDate: tomorrow,
                            lastDate: tomorrow.add(const Duration(days: 365)),
                          );
                          if (p != null) {
                            set(() {
                              moveTo = DateTime(p.year, p.month, p.day);
                              error = null;
                            });
                          }
                        },
                      ),
                    ],
                  ),
                  if (task.isDefaultSop) ...[
                    const SizedBox(height: 8),
                    const Text(
                        'This is an every-day to-do: it still comes on your list every day. Today\'s one goes to the day you pick as a pending to-do.',
                        style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                  ],
                  const SizedBox(height: 8),
                  const Text('Your team lead and the CEO can see the reason. Until that day it is locked; you can bring it back to today any time.',
                      style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(error!, key: const Key('not_completed_error'),
                        style: const TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.w600)),
                  ],
                  const SizedBox(height: 14),
                  FilledButton(
                    key: const Key('not_completed_save'),
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
                    onPressed: () {
                      final err = eco.markTaskNotCompleted(task.id, reason: reason.text, moveTo: moveTo);
                      if (err != null) {
                        set(() => error = err);
                        return;
                      }
                      Navigator.pop(ctx, true);
                    },
                    child: Text(moveTo == null ? 'Postpone' : 'Postpone to ${label(moveTo!)}'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (ok == true && context.mounted && moveTo != null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('Postponed to ${label(moveTo!)}. Reason saved.')),
      );
    }
    return ok == true;
  }

  /// A postponed to-do: it cannot be completed until its day, but it can be
  /// brought back to today ("Prepone to today") and then completed.
  static Future<void> showPostponed(BuildContext context, EcosystemProvider eco, TaskItem task) async {
    final miss = task.lastMiss ?? const <String, String>{};
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    String day(String? k) {
      final d = DateTime.tryParse(k ?? '');
      return d == null ? '' : '${d.day} ${m[d.month - 1]}';
    }

    final preponed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      // Scrolls when large phone text makes it taller than the sheet allows.
      builder: (ctx) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.schedule_rounded, color: Color(0xFF4F46E5)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Postponed to ${day(miss['to'])}',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.textDark)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(task.title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textDark)),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFEEF2FF), borderRadius: BorderRadius.circular(12)),
              child: Text(
                'Not completed on ${day(miss['on'])}${(miss['at'] ?? '').isEmpty ? '' : ' (${miss['at']})'}.\nReason: ${miss['reason'] ?? ''}',
                style: const TextStyle(fontSize: 13, color: Color(0xFF3730A3), height: 1.35),
              ),
            ),
            const SizedBox(height: 10),
            const Text('It cannot be completed until that day. Bring it back to today to complete it now.',
                style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
            const SizedBox(height: 12),
            TodoActionBar(eco: eco, task: task),
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const Key('prepone_today'),
              icon: const Icon(Icons.today_rounded),
              onPressed: () {
                final err = eco.preponeTask(task.id);
                if (err != null) {
                  ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(SnackBar(content: Text(err)));
                  return;
                }
                Navigator.pop(ctx, true);
              },
              label: const Text('Prepone to today'),
            ),
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep it postponed')),
          ],
        ),
      ),
    );
    if (preponed == true && context.mounted) {
      final fresh = eco.tasks.where((x) => x.id == task.id).firstOrNull;
      if (fresh != null && !fresh.isCompleted) showCompletionModal(context, eco, fresh);
    }
  }

  /// Show uncheck / revert warning dialog for completed tasks
  static void showRevertDialog(
    BuildContext context,
    EcosystemProvider eco,
    TaskItem task,
  ) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.burgundyCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: AppColors.sandGold, width: 1.2),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: const Color(0xFFEF4444).withOpacity(0.18),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.warning_amber_rounded, color: Color(0xFFEF4444), size: 20),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Mark Unfinished?',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textDark),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Are you sure you want to revert this completed to-do back to unfinished work?',
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary, height: 1.35),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.magentaSubtle,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.magentaBorder),
              ),
              child: Text(
                task.title,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textDark,
                  decoration: TextDecoration.lineThrough,
                ),
              ),
            ),
            const SizedBox(height: 10),
            TodoActionBar(eco: eco, task: task),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            ),
            onPressed: () {
              eco.revertTask(task.id);
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Marked unfinished: "${task.title}"'),
                  backgroundColor: AppColors.ragRed,
                ),
              );
            },
            child: const Text('Mark Unfinished', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          ),
        ],
      ),
    );
  }

  /// Handle tap on any to-do task:
  /// - If supervisory inspection (HR, TL, CEO inspecting staff tasks): show inspection modal with SLA, remarks, absent status & reassign action
  /// - If completed own task: show warning dialog to uncheck / mark as unfinished work
  /// - If not completed own task: show completion modal with optional image proof & submit button
  static const orderTodoPrefix = 'task_order_';

  static void handleTaskTap(
    BuildContext context,
    EcosystemProvider eco,
    TaskItem task, [
    Employee? emp,
  ]) {
    // An online order's to-do is done on the order page (its checklist), so
    // tapping it opens that order instead of asking to mark it complete.
    if (task.id.startsWith(orderTodoPrefix)) {
      final orderId = task.id.substring(orderTodoPrefix.length);
      if (eco.onlineOrders.any((o) => o.orderId == orderId)) {
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => OnlineOrdersHandlerScreen(initialOrderId: orderId)),
        );
        return;
      }
    }
    final isSupervisory = eco.activeRole == 'hr' || eco.activeRole == 'ceo' || eco.activeRole == 'dept_head';
    final isOwnTask = task.empId == eco.currentEmployee.id;
    if (isSupervisory && !isOwnTask) {
      showTaskInspectionModal(context, eco, task, emp);
      return;
    }

    // A scorecard duty (stories, push notifications, campaigns ...) opens
    // its counter: add each one done, even past the day's target.
    if (isOwnTask && KonarStore.scoreDutyOf(task.id) != null) {
      showScoreDutySheet(context, eco, task);
      return;
    }
    if (task.isCompleted) {
      showRevertDialog(context, eco, task);
    } else if (task.isWaitingPostponed && task.misses.isNotEmpty) {
      showPostponed(context, eco, task);
    } else {
      showCompletionModal(context, eco, task);
    }
  }

  /// Unified inspection modal for HR, CEO, and TL when reviewing staff tasks.
  /// Shows task update / status, completion proof & remarks, due date & SLA,
  /// assignee status with prominent "ABSENT TODAY" badge, and instant Reassign CTA.
  static void showTaskInspectionModal(
    BuildContext context,
    EcosystemProvider eco,
    TaskItem task, [
    Employee? employee,
  ]) {
    final emp = employee ??
        eco.employees.firstWhere(
          (e) => e.id == task.empId,
          orElse: () => eco.currentEmployee,
        );
    final isAbsent = eco.isEmployeeAbsent(emp.id);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (bottomSheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Container(
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppColors.magentaSubtle,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(Icons.assignment_outlined, color: AppColors.magentaPrimary, size: 20),
                            ),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                'Task Details & Oversight',
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.outfit(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textDark,
                                ),
                              ),
                            ),
                          ],
                        )),
                        IconButton(
                          tooltip: 'Close',
                          icon: const Icon(Icons.close, color: AppColors.textMuted),
                          onPressed: () => Navigator.pop(bottomSheetCtx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Task Title & Category Card
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: AppColors.magentaSubtle,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  task.category,
                                  style: GoogleFonts.outfit(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.magentaPrimary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: task.priority == 'Critical SLA'
                                      ? const Color(0xFFFEE2E2)
                                      : const Color(0xFFEFF6FF),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  task.priority,
                                  style: GoogleFonts.outfit(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.bold,
                                    color: task.priority == 'Critical SLA'
                                        ? const Color(0xFFDC2626)
                                        : const Color(0xFF2563EB),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            task.title,
                            style: GoogleFonts.outfit(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textDark,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Status and Update Card
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: task.isCompleted
                            ? const Color(0xFFECFDF5)
                            : (task.isPostponed ? const Color(0xFFFEF2F2) : const Color(0xFFFFFBEB)),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: task.isCompleted
                              ? const Color(0xFFA7F3D0)
                              : (task.isPostponed ? const Color(0xFFFECACA) : const Color(0xFFFDE68A)),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                task.isCompleted
                                    ? Icons.check_circle_rounded
                                    : (task.isPostponed ? Icons.schedule_rounded : Icons.pending_rounded),
                                size: 18,
                                color: task.isCompleted
                                    ? const Color(0xFF059669)
                                    : (task.isPostponed ? const Color(0xFFDC2626) : const Color(0xFFD97706)),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                task.isCompleted
                                    ? 'STATUS: COMPLETED'
                                    : (task.isPostponed ? 'STATUS: POSTPONED' : 'STATUS: PENDING'),
                                style: GoogleFonts.outfit(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: task.isCompleted
                                      ? const Color(0xFF059669)
                                      : (task.isPostponed ? const Color(0xFFDC2626) : const Color(0xFFD97706)),
                                ),
                              ),
                            ],
                          ),
                          if (task.proof?.content != null && task.proof!.content.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              '${emp.name.split(' ').first}\'s note${task.proof!.timestamp.isEmpty ? '' : ' (${task.proof!.timestamp})'}: ${task.proof!.content}',
                              style: GoogleFonts.outfit(fontSize: 12, color: AppColors.textDark),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Due Date & Time Details
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Due Time & SLA:', style: GoogleFonts.outfit(fontSize: 12.5, color: AppColors.textMuted)),
                                const SizedBox(height: 2),
                                Text(task.due, style: GoogleFonts.outfit(fontSize: 12.5, fontWeight: FontWeight.bold, color: AppColors.textDark)),
                              ],
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Assigned By:', style: GoogleFonts.outfit(fontSize: 12.5, color: AppColors.textMuted)),
                                const SizedBox(height: 2),
                                Text(task.assignedByName, style: GoogleFonts.outfit(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textDark)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Assigned Staff & Absent Warning Card
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isAbsent ? const Color(0xFFFEF2F2) : const Color(0xFFF0FDF4),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isAbsent ? const Color(0xFFFCA5A5) : const Color(0xFFBBF7D0),
                          width: 1.2,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                radius: 14,
                                backgroundColor: isAbsent ? const Color(0xFFEF4444) : AppColors.magentaPrimary,
                                child: Text(emp.initials, style: const TextStyle(fontSize: 12.5, color: Colors.white, fontWeight: FontWeight.bold)),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(emp.name, style: GoogleFonts.outfit(fontSize: 12.5, fontWeight: FontWeight.bold, color: AppColors.textDark)),
                                    Text('${emp.role} • ${emp.dept}', style: GoogleFonts.outfit(fontSize: 12.5, color: AppColors.textMuted)),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: isAbsent ? const Color(0xFFEF4444) : const Color(0xFF10B981),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  isAbsent ? 'ABSENT TODAY' : 'ON DUTY',
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white),
                                ),
                              ),
                            ],
                          ),
                          if (isAbsent) ...[
                            const SizedBox(height: 8),
                            Text(
                              '⚠️ Warning: Assignee is marked absent today. Task should be reassigned to prevent operational bottleneck.',
                              style: GoogleFonts.outfit(
                                fontSize: 12.5,
                                color: const Color(0xFFB91C1C),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    TodoActionBar(eco: eco, task: task),
                    const SizedBox(height: 14),

                    // Actions
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.magentaPrimary,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                            label: const Text('Reassign Task', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.bold)),
                            onPressed: () {
                              Navigator.pop(bottomSheetCtx);
                              AssignTasksToOthersModal.show(context, defaultAbsentEmpId: emp.id);
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: task.isCompleted ? const Color(0xFFDC2626) : const Color(0xFF059669),
                            side: BorderSide(
                              color: task.isCompleted ? const Color(0xFFDC2626) : const Color(0xFF059669),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onPressed: () {
                            Navigator.pop(bottomSheetCtx);
                            if (task.isCompleted) {
                              eco.revertTask(task.id);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Marked "${task.title}" as unfinished.'),
                                  backgroundColor: AppColors.ragRed,
                                ),
                              );
                            } else {
                              eco.completeTask(task.id, proofText: 'Completed via supervisor audit');
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Marked "${task.title}" complete.'),
                                  backgroundColor: AppColors.ragGreen,
                                ),
                              );
                            }
                          },
                          child: Text(
                            task.isCompleted ? 'Mark Pending' : 'Supervisor Sign-off',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                        ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _TaskCompletionModal extends StatefulWidget {
  final EcosystemProvider eco;
  final TaskItem task;

  const _TaskCompletionModal({
    required this.eco,
    required this.task,
  });

  @override
  State<_TaskCompletionModal> createState() => _TaskCompletionModalState();
}

class _TaskCompletionModalState extends State<_TaskCompletionModal> {
  CompressedImageResult? _attachedImage;
  late final TextEditingController _commentController;
  String? _commentError;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _commentController = TextEditingController();
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  void _submit({required bool withProofImage}) {
    final commentText = _commentController.text.trim();
    if (commentText.isEmpty) {
      setState(() {
        _commentError = 'Completion comment is required. Please enter words describing your work.';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Completion comment is required before marking work complete.'),
          backgroundColor: AppColors.ragRed,
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    // Konar duties (gold rate, push, banner ...) need a photo as proof.
    if (widget.task.needsPhotoProof && _attachedImage == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This duty needs a photo as proof. Tap Take Photo or Choose Image.'),
          backgroundColor: AppColors.ragRed,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    widget.eco.completeTask(
      widget.task.id,
      proofText: commentText,
      photoUrl: ((withProofImage || widget.task.needsPhotoProof) && _attachedImage != null)
          ? _attachedImage!.dataUrl
          : null,
    );

    Navigator.pop(context);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text((withProofImage && _attachedImage != null)
            ? 'Task completed with comment & photo proof!'
            : 'Task marked completed!'),
        backgroundColor: AppColors.ragGreen,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      decoration: const BoxDecoration(
        color: AppColors.burgundyCard,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(
          top: BorderSide(color: AppColors.sandBorder, width: 1.5),
        ),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header Bar
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: AppColors.sandGold.withOpacity(0.18),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.check_rounded,
                        color: AppColors.sandGold,
                        size: 14,
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Flexible(
                      child: Text(
                        'Complete Task',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textDark,
                        ),
                      ),
                    ),
                  ],
                )),
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close, color: AppColors.textMuted, size: 20),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Task Preview Card
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.magentaSubtle,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.magentaBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.task.title,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textDark,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.sandGold.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          widget.task.category,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.sandGold,
                          ),
                        ),
                      ),
                      Text(
                        'Due: ${widget.task.due} • ${widget.task.priority}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF94A3B8),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            TodoActionBar(eco: widget.eco, task: widget.task),
            const SizedBox(height: 14),

            // Comment Box Section (Required Field)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _commentError != null
                      ? AppColors.ragRed
                      : AppColors.sandGold.withOpacity(0.35),
                  width: _commentError != null ? 1.5 : 1.0,
                ),
                color: AppColors.burgundySurface,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 14,
                        color: AppColors.sandGold,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Completion Comment / Notes *',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                            color: AppColors.sandLight,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEF4444).withOpacity(0.18),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFEF4444).withOpacity(0.4)),
                        ),
                        child: const Text(
                          'Required',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: AppColors.ragRed,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Enter remarks or explanation in words describing the work completed.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _commentController,
                    minLines: 2,
                    maxLines: 4,
                    style: const TextStyle(fontSize: 12.5, color: AppColors.textDark),
                    onChanged: (text) {
                      if (_commentError != null && text.trim().isNotEmpty) {
                        setState(() => _commentError = null);
                      }
                    },
                    decoration: InputDecoration(
                      hintText: 'Enter completion details, work notes or deliverables (required)...',
                      hintStyle: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                      filled: true,
                      fillColor: AppColors.cardSurface,
                      errorText: _commentError,
                      errorStyle: const TextStyle(fontSize: 12.5, color: AppColors.ragRed),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: AppColors.sandBorder),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(
                          color: _commentError != null ? AppColors.ragRed : AppColors.sandBorder,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(
                          color: _commentError != null ? AppColors.ragRed : AppColors.magentaPrimary,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Proof Attachment Section (Camera / Choose Photo - Optional)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _attachedImage != null
                      ? AppColors.ragGreen.withOpacity(0.5)
                      : AppColors.sandGold.withOpacity(0.3),
                ),
                color: AppColors.burgundySurface,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: const [
                      Icon(
                        Icons.camera_alt_outlined,
                        size: 14,
                        color: AppColors.sandGold,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Proof Attachment (Photo Optional)',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                            color: AppColors.sandLight,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Attach photo or camera capture proof of work completion.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Camera / Gallery Buttons
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.camera_alt_outlined, size: 15, color: AppColors.sandGold),
                          label: const Text(
                            'Take Photo',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.sandGold),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: AppColors.sandBorder),
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onPressed: () async {
                            final res = await ImageOptimizationService.pickAndCompressImage(source: ImageSource.camera);
                            if (!mounted) return;
                            if (res != null) {
                              setState(() => _attachedImage = res);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.photo_library_outlined, size: 15, color: AppColors.sandGold),
                          label: const Text(
                            'Choose Image',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.sandGold),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: AppColors.sandBorder),
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onPressed: () async {
                            final res = await ImageOptimizationService.pickAndCompressImage(source: ImageSource.gallery);
                            if (!mounted) return;
                            if (res != null) {
                              setState(() => _attachedImage = res);
                            }
                          },
                        ),
                      ),
                    ],
                  ),

                  // If attached, show thumbnail preview and remove button
                  if (_attachedImage != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.ragGreen.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.ragGreen.withOpacity(0.4)),
                      ),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Image.memory(
                              _attachedImage!.bytes,
                              width: 44,
                              height: 44,
                              fit: BoxFit.cover,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: const [
                                    Icon(Icons.check_circle, size: 13, color: AppColors.ragGreen),
                                    SizedBox(width: 4),
                                    Text(
                                      'Image Attached',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.ragGreen,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Size: ${_attachedImage!.sizeInKb.toStringAsFixed(1)} KB (Safe <= 150 KB)',
                                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, size: 16, color: AppColors.textMuted),
                            onPressed: () => setState(() => _attachedImage = null),
                            tooltip: 'Remove',
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),

            // Submit Buttons
            if (_attachedImage != null) ...[
              ElevatedButton.icon(
                icon: const Icon(Icons.check_circle, size: 18, color: Colors.white),
                label: const Text(
                  'Submit Proof',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _isSubmitting ? null : () => _submit(withProofImage: true),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _isSubmitting ? null : () => _submit(withProofImage: false),
                child: const Text(
                  'Mark Without Proof',
                  style: TextStyle(fontSize: 12, color: AppColors.sandLight),
                ),
              ),
            ] else ...[
              ElevatedButton.icon(
                icon: const Icon(Icons.check, size: 18, color: Colors.white),
                label: const Text(
                  'Mark Completed',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.sandGold,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _isSubmitting ? null : () => _submit(withProofImage: false),
              ),
            ],
            // Could not finish it: say why and move it to another day.
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('task_not_completed'),
              icon: const Icon(Icons.event_busy_rounded, size: 18, color: Color(0xFFDC2626)),
              label: const Text(
                'Not completed',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFFDC2626)),
              ),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Color(0xFFFCA5A5)),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _isSubmitting
                  ? null
                  : () async {
                      final nav = Navigator.of(context);
                      final done = await TaskActionDialogs.showNotCompleted(context, widget.eco, widget.task);
                      if (done) nav.pop();
                    },
            ),
          ],
        ),
      ),
    );
  }
}

