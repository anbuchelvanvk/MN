import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/todo_actions.dart';
import '../../core/widgets/carry_note.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/person_avatar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/employee_model.dart';
import '../../models/task_model.dart';
import '../../providers/ecosystem_provider.dart';
import '../ceo/ceo_teams_screen.dart';
import '../../core/widgets/assign_tasks_to_others_modal.dart';
import '../../core/widgets/task_action_dialogs.dart';

/// Everyone's to-do list in one place: pending and done work for each
/// team member (staff and outside support). The CEO sees every department;
/// a team lead sees their own team. From here they also give new to-dos
/// (to one person or a group), open a to-do to check or reassign it, move an
/// absent person's to-dos, and delete one.
class TeamTodoBoardScreen extends StatefulWidget {
  const TeamTodoBoardScreen({super.key});

  @override
  State<TeamTodoBoardScreen> createState() => _TeamTodoBoardScreenState();
}

class _TeamTodoBoardScreenState extends State<TeamTodoBoardScreen> {
  String _dept = 'all';
  String _query = '';
  String _show = 'pending'; // pending | done | all

  /// Department -> people, as this viewer is allowed to see them.
  Map<String, List<Employee>> _groups(EcosystemProvider eco) {
    final me = eco.currentEmployee;
    // HR sees the departments in their scope, by department like the CEO.
    final hrScope = me.isHr && !me.isCeo ? eco.employeesInMyScope.map((e) => e.id).toSet() : null;
    if (me.isCeo || hrScope != null) {
      final depts = eco.availableDepartments.toList()
        ..sort((a, b) {
          int w(String k) => Employee.normalizeDept(k) == Employee.administrationDept
              ? 0
              : (EcosystemProvider.isOnlineDept(k) ? 1 : (k.toLowerCase().contains('external') ? 3 : 2));
          final c = w(a).compareTo(w(b));
          return c != 0 ? c : a.compareTo(b);
        });
      final seen = <String>{};
      final out = <String, List<Employee>>{};
      for (final d in depts) {
        final people = DeptSnapshot.membersOf(eco, d)
            .where((e) => !e.isCeo && (hrScope == null || hrScope.contains(e.id)) && seen.add(e.id))
            .toList();
        if (people.isNotEmpty) out[d] = people;
      }
      // Anyone not placed in a department yet.
      final rest = eco.employees
          .where((e) => !e.isCeo && !seen.contains(e.id) && (hrScope == null || hrScope.contains(e.id)))
          .toList();
      if (rest.isNotEmpty) out['Not in a department'] = rest;
      return out;
    }
    final team = eco.myTeamWithSupport;
    final staff = team.where((e) => !e.isExternalSupport).toList()..sort((a, b) => a.name.compareTo(b.name));
    final outside = team.where((e) => e.isExternalSupport).toList()..sort((a, b) => a.name.compareTo(b.name));
    return {
      if (staff.isNotEmpty) (me.dept.isNotEmpty ? me.dept : 'My team'): staff,
      if (outside.isNotEmpty) 'Outside support': outside,
    };
  }

  static int _minutes(String due) {
    final t = EcosystemProvider.parseTaskDue(due, now: DateTime(2000, 1, 1));
    return t == null ? 24 * 60 : t.hour * 60 + t.minute;
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final groups = _groups(eco);
    final isCeo = eco.currentEmployee.isCeo || eco.currentEmployee.isHr;
    if (_dept != 'all' && !groups.containsKey(_dept)) _dept = 'all';

    // A team lead sees only their department's to-dos of someone who also
    // works in another department; the CEO and HR see all of them.
    final me = eco.currentEmployee;
    List<TaskItem> tasksOf(Employee e) {
      final all = eco.getTasksForEmployee(e.id);
      bool mineArea(String d) => EcosystemProvider.deptInLeadArea(me.dept, d);
      if (isCeo || e.allDepts.length < 2 || !e.allDepts.any(mineArea)) return all;
      return all.where((t) => mineArea(EcosystemProvider.deptOfTask(t, e))).toList();
    }

    final allPeople = groups.values.expand((x) => x).toList();
    final allTasks = allPeople.expand(tasksOf).toList();
    final pending = allTasks.where((t) => !t.isCompleted).length;
    final done = allTasks.where((t) => t.isCompleted).length;
    final carried = allTasks.where((t) => t.carriedFrom() != null).length;

    final q = _query.trim().toLowerCase();
    final shownGroups = <String, List<Employee>>{
      for (final g in groups.entries)
        if (_dept == 'all' || _dept == g.key)
          g.key: g.value
              .where(
                (e) =>
                    q.isEmpty ||
                    e.name.toLowerCase().contains(q) ||
                    e.role.toLowerCase().contains(q) ||
                    tasksOf(e).any((t) => t.title.toLowerCase().contains(q)),
              )
              .toList(),
    }..removeWhere((_, v) => v.isEmpty);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(
        title: 'Team To-Dos',
        subtitle: isCeo ? 'Every department • live' : 'Your team • live',
        actions: [
          MnHeaderPill(
            key: const Key('team_todo_assign'),
            icon: Icons.add_task_rounded,
            label: 'Assign',
            onTap: () => AssignTasksToOthersModal.show(context),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: AppColors.primary,
        onRefresh: () => eco.refreshAllData(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          children: [
            KitCard(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
              child: Row(
                children: [
                  _stat('${allPeople.length}', 'People', AppColors.primary),
                  _stat('$pending', 'Pending', const Color(0xFFD97706)),
                  _stat('$done', 'Done', const Color(0xFF059669)),
                  _stat('$carried', 'Carried', const Color(0xFFB45309)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (isCeo && groups.length > 1) ...[
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [_chip('All departments', 'all'), for (final d in groups.keys) _chip(d, d)]),
              ),
              const SizedBox(height: 10),
            ],
            KitSegmented(
              options: const [
                (Icons.pending_actions_rounded, 'Pending'),
                (Icons.task_alt_rounded, 'Done'),
                (Icons.list_alt_rounded, 'All'),
              ],
              selected: _show == 'pending' ? 0 : (_show == 'done' ? 1 : 2),
              onSelected: (i) => setState(() => _show = const ['pending', 'done', 'all'][i]),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('team_todo_search'),
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: 'Search a person or a task',
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 14),
            if (shownGroups.isEmpty)
              const KitEmptyState(
                icon: Icons.groups_rounded,
                title: 'No one to show',
                message: 'Team members and their to-dos appear here.',
              ),
            for (final g in shownGroups.entries) ...[
              KitSectionHeader(g.key, subtitle: '${g.value.length} ${g.value.length == 1 ? 'person' : 'people'}'),
              const SizedBox(height: 8),
              for (final e in g.value)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _PersonTodos(
                    employee: e,
                    tasks: tasksOf(e),
                    show: _show,
                    isOutside: e.isExternalSupport,
                    minutes: _minutes,
                  ),
                ),
              const SizedBox(height: 6),
            ],
          ],
        ),
      ),
    );
  }

  Widget _stat(String v, String label, Color c) => Expanded(
    child: Column(
      children: [
        Text(v, style: kitValue(20).copyWith(color: c)),
        Text(label, style: kitBody(11.5)),
      ],
    ),
  );

  Widget _chip(String label, String value) {
    final on = _dept == value;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label, style: GoogleFonts.outfit(fontSize: 12.5, fontWeight: FontWeight.w600)),
        selected: on,
        onSelected: (_) => setState(() => _dept = value),
        selectedColor: AppColors.primary.withOpacity(0.14),
        showCheckmark: false,
      ),
    );
  }
}

class _PersonTodos extends StatelessWidget {
  final Employee employee;
  final List<TaskItem> tasks;
  final String show;
  final bool isOutside;
  final int Function(String) minutes;

  const _PersonTodos({
    required this.employee,
    required this.tasks,
    required this.show,
    required this.isOutside,
    required this.minutes,
  });

  @override
  Widget build(BuildContext context) {
    final eco = context.read<EcosystemProvider>();
    final absent = eco.isEmployeeAbsent(employee.id);
    final pending = tasks.where((t) => !t.isCompleted).toList()
      ..sort((a, b) => minutes(a.due).compareTo(minutes(b.due)));
    final done = tasks.where((t) => t.isCompleted).toList()..sort((a, b) => minutes(a.due).compareTo(minutes(b.due)));
    final total = tasks.length;
    final progress = total == 0 ? 0.0 : done.length / total;
    final showPending = show != 'done';
    final showDone = show != 'pending';

    return KitCard(
      padding: EdgeInsets.zero,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: PageStorageKey('team_todo_${employee.id}'),
          tilePadding: const EdgeInsets.fromLTRB(14, 6, 10, 6),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          leading: PersonAvatar(empId: employee.id, name: employee.name, size: 42),
          title: Row(
            children: [
              Flexible(
                child: Text(employee.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: kitTitle(15)),
              ),
              if (isOutside) ...[const SizedBox(width: 6), const KitPill('Outside', Color(0xFF7C3AED))],
              if (absent) ...[const SizedBox(width: 6), const KitPill('Absent', Color(0xFFDC2626))],
            ],
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(employee.role, maxLines: 1, overflow: TextOverflow.ellipsis, style: kitBody(12)),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: KitBar(progress: progress, color: const Color(0xFF059669), height: 5),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${pending.length} pending · ${done.length} done',
                    key: ValueKey('team_todo_count_${employee.id}'),
                    style: kitBody(11.5),
                  ),
                ],
              ),
            ],
          ),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                OutlinedButton.icon(
                  key: Key('team_todo_give_${employee.id}'),
                  onPressed: () => AssignTasksToOthersModal.show(context, assignTo: employee.id),
                  icon: const Icon(Icons.add_task_rounded, size: 17),
                  label: Text('Give ${employee.name.split(' ').first} a to-do'),
                ),
                if (absent && pending.isNotEmpty)
                  OutlinedButton.icon(
                    key: Key('team_todo_move_${employee.id}'),
                    style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFDC2626)),
                    onPressed: () => AssignTasksToOthersModal.show(context, defaultAbsentEmpId: employee.id),
                    icon: const Icon(Icons.swap_horiz_rounded, size: 17),
                    label: const Text('Move their to-dos'),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            if (tasks.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text('No to-dos yet.', style: kitBody(12.5)),
              ),
            if (showPending && pending.isNotEmpty) ...[
              _label('Pending', const Color(0xFFD97706)),
              for (final t in pending) _row(context, eco, t),
            ],
            if (showDone && done.isNotEmpty) ...[
              _label('Done', const Color(0xFF059669)),
              for (final t in done) _row(context, eco, t),
            ],
            if (tasks.isNotEmpty && ((show == 'pending' && pending.isEmpty) || (show == 'done' && done.isEmpty)))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(show == 'pending' ? 'All done 🎉' : 'Nothing done yet.', style: kitBody(12.5)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _label(String text, Color c) => Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 6),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Text(
        text.toUpperCase(),
        style: GoogleFonts.outfit(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: c),
      ),
    ),
  );

  /// Remove a to-do from this person's list (after a confirm).
  Future<void> _delete(BuildContext context, EcosystemProvider eco, TaskItem t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this to-do?'),
        content: Text('"${t.title}" is removed from ${employee.name}\'s list.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            key: const Key('team_todo_delete_confirm'),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final me = eco.currentEmployee;
    eco.deleteEmployeeTodo(taskId: t.id, authorizedByName: me.name, authorizedRole: me.role);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Removed from ${employee.name}\'s list.')));
  }

  Widget _row(BuildContext context, EcosystemProvider eco, TaskItem t) {
    final isDone = t.isCompleted;
    return Padding(
      key: ValueKey('team_todo_row_${t.id}_${employee.id}'),
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: isDone ? const Color(0xFFF0FDF4) : AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          // Check it, add remarks, or reassign it (the supervisor's box).
          onTap: () => TaskActionDialogs.handleTaskTap(context, eco, t, employee),
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 62,
                  child: Text(
                    [
                      if (t.futureDayLabel() != null) t.futureDayLabel()!,
                      t.due.isEmpty ? '—' : t.due,
                    ].join(String.fromCharCode(10)),
                    style: GoogleFonts.outfit(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                Icon(
                  isDone
                      ? Icons.check_circle_rounded
                      : (t.isPostponed ? Icons.schedule_rounded : Icons.radio_button_unchecked),
                  size: 17,
                  color: isDone
                      ? const Color(0xFF10B981)
                      : (t.isPostponed ? const Color(0xFF6366F1) : const Color(0xFFD97706)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.title,
                        style: GoogleFonts.outfit(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textDark,
                          decoration: isDone ? TextDecoration.lineThrough : null,
                        ),
                      ),
                      if (employee.allDepts.length > 1)
                  Text(EcosystemProvider.deptOfTask(t, employee),
                      key: ValueKey('team_todo_dept_${t.id}'),
                      style: GoogleFonts.outfit(fontSize: 12, fontWeight: FontWeight.w700, color: const Color(0xFF6D28D9))),
                TaskDescription(t, fontSize: 12.5, maxLines: 2),
                      TodoCreatedLine(t),
                      CarryNote(t, fontSize: 11.5),
                      MissNote(t, fontSize: 11.5),
                      if (isDone && (t.proof?.content.trim() ?? '').isNotEmpty)
                        Text(
                          '📝 ${t.proof!.content.trim()}${t.proof!.timestamp.isEmpty ? '' : ' · ${t.proof!.timestamp}'}',
                          key: ValueKey('team_todo_note_${t.id}'),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: kitBody(11.5).copyWith(color: const Color(0xFF047857)),
                        ),
                      if (t.isPostponed && t.postponeInfo != null)
                        Text(
                          'Later: ${t.postponeInfo!.reason}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: kitBody(10.5),
                        ),
                    ],
                  ),
                ),
                if (t.isDefaultSop) const KitPill('Daily', Color(0xFF0EA5E9)),
                PopupMenuButton<String>(
                  key: ValueKey('team_todo_menu_${t.id}_${employee.id}'),
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.more_vert_rounded, size: 18, color: AppColors.textMuted),
                  onSelected: (v) {
                    if (v == 'open') TaskActionDialogs.handleTaskTap(context, eco, t, employee);
                    if (v == 'delete') _delete(context, eco, t);
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'open', child: Text('Check / reassign')),
                    // One that counts on the scorecard cannot be deleted.
                    if (eco.todoDeleteBlock(t) == null) const PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
