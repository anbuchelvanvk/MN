import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/services/person_work.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/employee_avatar.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/attendance_models.dart';
import '../../providers/ecosystem_provider.dart';
import '../hr/hr_employee_inspection_screen.dart';
import '../konar_hub/online_team_hub.dart';
import '../konar_hub/person_month_screen.dart';
import '../shell/role_hub_widgets.dart';
import '../shell/todo_history_screen.dart';
import '../workflows/workflow_screens.dart';

const Color workGood = Color(0xFF059669);
const Color workLow = Color(0xFFD97706);
const Color workLate = Color(0xFFDC2626);

/// The month with arrows either side (never past this month).
class WorkMonthBar extends StatelessWidget {
  final DateTime month;
  final ValueChanged<DateTime> onChanged;
  const WorkMonthBar({super.key, required this.month, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final isNow = month.year == now.year && month.month == now.month;
    return Row(
      children: [
        IconButton(
          key: const Key('work_prev'),
          tooltip: 'Previous month',
          onPressed: () => onChanged(DateTime(month.year, month.month - 1)),
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Expanded(
          child:
              Text('${konarMonths[month.month - 1]} ${month.year}', textAlign: TextAlign.center, style: kitTitle(16)),
        ),
        IconButton(
          key: const Key('work_next'),
          tooltip: 'Next month',
          onPressed: isNow ? null : () => onChanged(DateTime(month.year, month.month + 1)),
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }
}

/// One person's work profile for the CEO and team leads: what they were
/// asked for, what they achieved, the connected to-dos on them, and the parts
/// of work their own role has.
class PersonWorkScreen extends StatefulWidget {
  final String empId;
  final DateTime? month;
  const PersonWorkScreen({super.key, required this.empId, this.month});

  @override
  State<PersonWorkScreen> createState() => _PersonWorkScreenState();
}

class _PersonWorkScreenState extends State<PersonWorkScreen> {
  late DateTime _month = widget.month ?? DateTime(DateTime.now().year, DateTime.now().month);

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final e = eco.allEmployees.where((x) => x.id == widget.empId).firstOrNull;
    if (e == null) {
      return const Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: MnAppBar(title: 'Work profile'),
        body: KitEmptyState(
            icon: Icons.person_off_rounded, title: 'Not here any more', message: 'This person was removed.'),
      );
    }
    final now = DateTime.now();
    final isNow = _month.year == now.year && _month.month == now.month;
    final w = PersonWork.of(eco, e, _month);
    final achieved = w.achieved;
    final color = achieved == null ? AppColors.textMuted : (w.onTrack ? workGood : workLow);
    final state = eco.todayAttendanceFor([e.id])[e.id] ?? TodayAttendance.notTracked;
    final sales = w.sections.any((s) => s.key == 'sales');

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(title: e.name, subtitle: 'Work profile'),
      body: RefreshIndicator(
        color: AppColors.primary,
        onRefresh: () => eco.refreshAllData(),
        child: ListView(
          key: const Key('person_work_list'),
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
          children: [
            KitCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      EmployeeAvatar(crownFor: e.id, avatar: e.avatar, initials: e.initials, size: 56),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(e.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: kitTitle(16)),
                            Text(e.straightCutDesignation,
                                maxLines: 2, overflow: TextOverflow.ellipsis, style: kitBody(13)),
                            const SizedBox(height: 6),
                            e.isExternalSupport
                                ? const KitPill('Outside support', Color(0xFF6D28D9))
                                : KitPill('Today: ${state.label}', state.color),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      KitRing(
                        progress: achieved ?? 0,
                        color: color,
                        size: 68,
                        stroke: 7,
                        center: Text(achieved == null ? '–' : '${(achieved * 100).round()}%', style: kitTitle(15)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    key: const Key('work_full_record'),
                    onPressed: () => openHubScreen(context, HrEmployeeInspectionScreen(employee: e)),
                    icon: const Icon(Icons.badge_outlined, size: 18),
                    label: const Text('Full staff record'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            WorkMonthBar(month: _month, onChanged: (m) => setState(() => _month = m)),
            const SizedBox(height: 6),
            KitMiniStatRow([
              KitMiniStat(
                value: w.setTargets.isEmpty ? '–' : '${w.targetsReached}/${w.setTargets.length}',
                label: 'Targets reached',
                color: AppColors.primary,
              ),
              KitMiniStat(value: '${w.stepsDone}', label: 'Workflow steps done', color: const Color(0xFF2563EB)),
              KitMiniStat(value: '${w.todosDone}/${w.todosTotal}', label: 'To-dos done', color: workGood),
            ]),
            for (final s in w.sections) ...[
              const SizedBox(height: 18),
              _SectionView(section: s),
              if (s.key == 'sales') ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    TextButton.icon(
                      key: const Key('work_all_sales'),
                      onPressed: () => openHubScreen(context, PersonMonthScreen(empId: e.id, month: _month)),
                      icon: const Icon(Icons.receipt_long_rounded, size: 18),
                      label: const Text('All sales and leads'),
                    ),
                    if (eco.konar.canManage)
                      TextButton.icon(
                        key: const Key('work_set_targets'),
                        onPressed: () => _setTargets(context, eco, e.id, e.name),
                        icon: const Icon(Icons.flag_rounded, size: 18),
                        label: const Text('Set targets'),
                      ),
                  ],
                ),
              ],
            ],
            if (w.hasWorkflow) ...[
              const SizedBox(height: 18),
              KitSectionHeader('Workflow',
                  subtitle: '${w.waitingSteps.length} waiting on them, ${w.laterSteps.length} coming later'),
              const SizedBox(height: 8),
              if (w.waitingSteps.isEmpty && w.laterSteps.isEmpty)
                Text('Nothing is waiting on them now.', style: kitBody(13)),
              for (final s in w.waitingSteps) _StepRow(step: s, waiting: true),
              for (final s in w.laterSteps.take(5)) _StepRow(step: s, waiting: false),
              if (w.laterSteps.length > 5) Text('and ${w.laterSteps.length - 5} more later', style: kitBody(12.5)),
            ],
            const SizedBox(height: 18),
            KitSectionHeader('To-dos',
                subtitle: isNow
                    ? 'Today ${w.todayDone} of ${w.todayTotal} done'
                    : '${w.todosDone} of ${w.todosTotal} done in ${konarMonths[_month.month - 1]}'),
            const SizedBox(height: 8),
            if (isNow && w.openTodos.isEmpty) Text('Nothing open.', style: kitBody(13)),
            if (isNow)
              for (final t in w.openTodos.take(8))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _LineCard(
                    title: t.title,
                    detail: t.isPostponed ? 'Postponed' : 'Due ${t.due}',
                    icon: Icons.radio_button_unchecked_rounded,
                    color: t.isPostponed ? const Color(0xFF6366F1) : workLow,
                  ),
                ),
            if (isNow && w.openTodos.length > 8) Text('and ${w.openTodos.length - 8} more', style: kitBody(12.5)),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('work_todo_history'),
                onPressed: () => openHubScreen(context, TodoHistoryScreen(initialEmpId: e.id)),
                icon: const Icon(Icons.history_rounded, size: 18),
                label: const Text('Day by day'),
              ),
            ),
            const SizedBox(height: 10),
            KitHowItWorks(steps: [
              'The % is the average of every target with a number, plus the to-dos done this month.',
              'Green means they are keeping up with what was due by now. Orange means they are behind.',
              if (sales) 'The CEO or the Online Team Manager sets the sales targets here.',
              'Only the parts of work this person\'s role has are shown.',
            ]),
          ],
        ),
      ),
    );
  }
}

class _SectionView extends StatelessWidget {
  final WorkSection section;
  const _SectionView({required this.section});

  @override
  Widget build(BuildContext context) {
    final s = section;
    return Column(
      key: Key('work_section_${s.key}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KitSectionHeader(s.title, subtitle: s.subtitle.isEmpty ? null : s.subtitle),
        const SizedBox(height: 8),
        if (s.targets.isNotEmpty)
          KitCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: Column(children: [for (final t in s.targets) _TargetRow(target: t)]),
          ),
        if (s.stats.isNotEmpty) ...[
          if (s.targets.isNotEmpty) const SizedBox(height: 8),
          LayoutBuilder(builder: (context, c) {
            final perRow = s.stats.length == 4 ? 2 : s.stats.length;
            final width = (c.maxWidth - 8 * (perRow - 1)) / perRow;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final x in s.stats)
                  SizedBox(
                    width: width,
                    child: KitMiniStat(value: x.value, label: x.label, color: const Color(0xFF334155)),
                  ),
              ],
            );
          }),
        ],
        for (final l in s.lines)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _LineCard(title: l.$1, detail: l.$2, icon: Icons.circle, color: AppColors.primary, iconSize: 9),
          ),
      ],
    );
  }
}

class _TargetRow extends StatelessWidget {
  final WorkTarget target;
  const _TargetRow({required this.target});

  @override
  Widget build(BuildContext context) {
    final t = target;
    final color = t.reached || t.onTrack ? workGood : workLow;
    final done = konarNumber(t.actual, unit: t.unit);
    return Padding(
      key: Key('work_target_${t.key}'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(t.label, style: kitTitle(13.5))),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  t.hasTarget ? '$done / ${konarNumber(t.target!, unit: t.unit)}' : '$done · no target set',
                  textAlign: TextAlign.right,
                  style: kitBody(13),
                ),
              ),
            ],
          ),
          if (t.hasTarget) ...[
            const SizedBox(height: 6),
            KitBar(progress: t.progress, color: color, height: 7),
          ],
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  final WorkStep step;
  final bool waiting;
  const _StepRow({required this.step, required this.waiting});

  @override
  Widget build(BuildContext context) {
    final s = step;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _LineCard(
        title: s.step,
        detail: [
          s.workflow,
          if (s.late) 'late' else if (waiting) 'waiting on them' else 'later',
          if (s.due != null) 'due ${konarWhen(s.due!)}',
        ].join(' · '),
        icon: waiting ? Icons.pending_actions_rounded : Icons.schedule_rounded,
        color: s.late ? workLate : (waiting ? workLow : AppColors.textMuted),
        onTap: () => openHubScreen(context, WorkflowRoadmapScreen(workflowId: s.workflowId)),
      ),
    );
  }
}

class _LineCard extends StatelessWidget {
  final String title;
  final String detail;
  final IconData icon;
  final Color color;
  final double iconSize;
  final VoidCallback? onTap;
  const _LineCard({
    required this.title,
    required this.detail,
    required this.icon,
    required this.color,
    this.iconSize = 19,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => KitCard(
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
        child: Row(
          children: [
            Icon(icon, size: iconSize, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: kitTitle(13.5)),
                  Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis, style: kitBody(12)),
                ],
              ),
            ),
            if (onTap != null) const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
          ],
        ),
      );
}

/// CEO / OTM: a sales person's own monthly targets.
Future<void> _setTargets(BuildContext context, EcosystemProvider eco, String empId, String name) =>
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _TargetSheet(eco: eco, empId: empId, name: name),
    );

class _TargetSheet extends StatefulWidget {
  final EcosystemProvider eco;
  final String empId;
  final String name;
  const _TargetSheet({required this.eco, required this.empId, required this.name});

  @override
  State<_TargetSheet> createState() => _TargetSheetState();
}

class _TargetSheetState extends State<_TargetSheet> {
  late final Map<String, TextEditingController> _c = {
    for (final k in PersonWork.personTargetLabels.keys)
      k: TextEditingController(
          text: switch (widget.eco.konar.settings.personTarget(widget.empId, k)) {
        0 => '',
        final v => '${v % 1 == 0 ? v.toInt() : v}',
      }),
  };
  String? _error;

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final out = <String, num>{};
    for (final e in _c.entries) {
      final text = e.value.text.replaceAll(',', '').trim();
      final v = text.isEmpty ? 0 : num.tryParse(text);
      if (v == null || v < 0) {
        setState(() => _error = '${PersonWork.personTargetLabels[e.key]}: type a number.');
        return;
      }
      out[e.key] = v;
    }
    final err = widget.eco.konar.setPersonTargets(widget.empId, out);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 18, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Monthly targets for ${widget.name}', style: kitTitle(17)),
              const SizedBox(height: 4),
              Text('Used every month until you change them. Leave one empty for no target.', style: kitBody(13)),
              const SizedBox(height: 14),
              for (final e in _c.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextField(
                    key: Key('person_target_${e.key}'),
                    controller: e.value,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: PersonWork.personTargetLabels[e.key],
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              if (_error != null) Text(_error!, style: kitBody(13).copyWith(color: workLate)),
              const SizedBox(height: 6),
              FilledButton(key: const Key('person_target_save'), onPressed: _save, child: const Text('Save targets')),
            ],
          ),
        ),
      );
}
