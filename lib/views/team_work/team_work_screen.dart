import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/services/person_work.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/employee_avatar.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/employee_model.dart';
import '../../providers/ecosystem_provider.dart';
import '../konar_hub/online_team_hub.dart';
import '../shell/role_hub_widgets.dart';
import 'person_work_screen.dart';

/// Everyone whose work the signed-in person follows: all staff for the CEO,
/// their own team (and themself) for a team lead.
List<Employee> teamWorkPeople(EcosystemProvider eco) {
  final me = eco.currentEmployee;
  if (me.isCeo || eco.isCeo) return eco.employees.where((e) => !e.isCeo).toList();
  if (!me.isTeamLead && !eco.isTeamLead) return const [];
  return [me, ...eco.myTeamMembers.where((e) => e.id != me.id)];
}

/// The CEO's and team leads' list of people: target, workflow and to-dos of
/// each one, by their role. Tap for the work profile.
class TeamWorkScreen extends StatefulWidget {
  const TeamWorkScreen({super.key});

  @override
  State<TeamWorkScreen> createState() => _TeamWorkScreenState();
}

class _TeamWorkScreenState extends State<TeamWorkScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  String _dept = 'All';

  static String _deptOf(Employee e) => e.isExternalSupport ? 'Outside support' : Employee.normalizeDept(e.dept);

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final all = teamWorkPeople(eco);
    final depts = <String>[
      'All',
      ...({for (final e in all) _deptOf(e)}.toList()..sort())
    ];
    final dept = depts.contains(_dept) ? _dept : 'All';
    final people = [
      for (final e in all)
        if (dept == 'All' || _deptOf(e) == dept) PersonWork.of(eco, e, _month),
    ];

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(title: 'Team Work', subtitle: '${all.length} ${all.length == 1 ? 'person' : 'people'}'),
      body: RefreshIndicator(
        color: AppColors.primary,
        onRefresh: () => eco.refreshAllData(),
        child: ListView(
          key: const Key('team_work_list'),
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
          children: [
            WorkMonthBar(month: _month, onChanged: (m) => setState(() => _month = m)),
            if (depts.length > 2) ...[
              const SizedBox(height: 4),
              KitChoiceChips(
                labels: depts,
                selected: depts.indexOf(dept),
                onSelected: (i) => setState(() => _dept = depts[i]),
              ),
            ],
            const SizedBox(height: 12),
            if (people.isEmpty)
              const KitEmptyState(
                icon: Icons.group_off_rounded,
                title: 'No one here yet',
                message: 'People on your team will show here.',
              ),
            for (final w in people)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _PersonCard(
                  work: w,
                  isMe: w.person.id == eco.currentEmployee.id,
                  onTap: () => openHubScreen(context, PersonWorkScreen(empId: w.person.id, month: _month)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The one line that says how this person's own kind of work is going.
String workHeadline(PersonWork w) {
  if (w.sections.isEmpty) return '';
  final s = w.sections.first;
  if (s.key == 'sales') {
    num of(String k) => s.targets.firstWhere((t) => t.key == k).actual;
    return 'Sales ${konarNumber(of('sales_value'), unit: '₹')} · ${of('sales_orders')} orders · ${of('schemes')} schemes';
  }
  if (s.key == 'duties') {
    final done = s.targets.fold<num>(0, (a, t) => a + t.actual);
    final want = s.targets.fold<num>(0, (a, t) => a + (t.target ?? 0));
    return 'Daily duties $done${want > 0 ? ' of $want' : ''}';
  }
  if (s.stats.isEmpty) return s.title;
  return '${s.title}: ${s.stats.take(2).map((x) => '${x.value} ${x.label.toLowerCase()}').join(' · ')}';
}

class _PersonCard extends StatelessWidget {
  final PersonWork work;
  final bool isMe;
  final VoidCallback onTap;
  const _PersonCard({required this.work, required this.isMe, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final w = work;
    final e = w.person;
    final a = w.achieved;
    final color = a == null ? AppColors.textMuted : (w.onTrack ? workGood : workLow);
    final headline = workHeadline(w);
    final waiting = w.waitingSteps.length;
    return KitCard(
      key: Key('work_card_${e.id}'),
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              EmployeeAvatar(crownFor: e.id, avatar: e.avatar, initials: e.initials, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(isMe ? '${e.name} (you)' : e.name,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: kitTitle(14.5)),
                    Text(e.straightCutDesignation, maxLines: 1, overflow: TextOverflow.ellipsis, style: kitBody(12.5)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              KitRing(
                progress: a ?? 0,
                color: color,
                size: 50,
                stroke: 5,
                center: Text(a == null ? '–' : '${(a * 100).round()}%', style: kitTitle(12.5)),
              ),
            ],
          ),
          if (headline.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(headline, maxLines: 2, overflow: TextOverflow.ellipsis, style: kitTitle(13)),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (w.setTargets.isNotEmpty)
                KitPill('${w.targetsReached}/${w.setTargets.length} targets', AppColors.primary,
                    icon: Icons.flag_rounded),
              if (w.hasWorkflow)
                KitPill(
                  w.lateSteps > 0
                      ? '$waiting steps waiting, ${w.lateSteps} late'
                      : (waiting > 0 ? '$waiting steps waiting' : '${w.stepsDone} steps done'),
                  w.lateSteps > 0 ? workLate : const Color(0xFF2563EB),
                  icon: Icons.account_tree_rounded,
                ),
              KitPill('${w.todayDone}/${w.todayTotal} to-dos today', workGood, icon: Icons.task_alt_rounded),
            ],
          ),
        ],
      ),
    );
  }
}

/// The way in, on the CEO Suite and on My Team.
class TeamWorkButton extends StatelessWidget {
  const TeamWorkButton({super.key});

  @override
  Widget build(BuildContext context) => KitCard(
        key: const Key('team_work_button'),
        onTap: () => openHubScreen(context, const TeamWorkScreen()),
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Row(
          children: [
            const KitIcon(Icons.insights_rounded, AppColors.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Team Work', style: kitTitle(15)),
                  Text('Each person\'s target, workflow and what they achieved', style: kitBody(12.5)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
          ],
        ),
      );
}
