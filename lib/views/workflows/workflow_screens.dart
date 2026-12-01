import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/person_avatar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/workflow_model.dart';
import '../../providers/ecosystem_provider.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _d(DateTime d) => '${d.day} ${_months[d.month - 1]}';

Color _stateColor(WorkflowStepState s) => switch (s) {
      WorkflowStepState.done => const Color(0xFF059669),
      WorkflowStepState.partial => const Color(0xFFD97706),
      WorkflowStepState.active => AppColors.primary,
      WorkflowStepState.locked => const Color(0xFF94A3B8),
    };

String _stateLabel(Workflow w, int i) {
  final s = w.stateOf(i);
  final step = w.steps[i];
  return switch (s) {
    WorkflowStepState.done => 'Done',
    WorkflowStepState.partial => 'Partially done · ${step.doneCount} of ${step.assignees.length}',
    WorkflowStepState.active => 'In progress · 0 of ${step.assignees.length}',
    WorkflowStepState.locked => 'Locked',
  };
}

/// Opens the template picker, then the start screen (OTM / CEO).
Future<void> startWorkflowFlow(BuildContext context, {String? templateKey}) async {
  final key = templateKey ??
      await showModalBottomSheet<String>(
        context: context,
        backgroundColor: Colors.white,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('What are you starting?', style: kitTitle(18)),
                const SizedBox(height: 4),
                Text('Each type comes with its steps from the Konar book.', style: kitBody(12.5)),
                const SizedBox(height: 10),
                for (final t in WorkflowTemplate.all)
                  ListTile(
                    key: Key('wf_template_${t.key}'),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    leading: Text(t.emoji, style: const TextStyle(fontSize: 26)),
                    title: Text(t.name, style: kitTitle(15)),
                    subtitle: Text('${t.steps.length} steps · ${t.description}', style: kitBody(12)),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.pop(ctx, t.key),
                  ),
              ],
            ),
          ),
        ),
      );
  if (key == null || !context.mounted) return;
  await Navigator.push(context, MaterialPageRoute(builder: (_) => WorkflowCreateScreen(templateKey: key)));
}

// ===========================================================================
// List of workflows
// ===========================================================================
class WorkflowListScreen extends StatefulWidget {
  const WorkflowListScreen({super.key});

  @override
  State<WorkflowListScreen> createState() => _WorkflowListScreenState();
}

class _WorkflowListScreenState extends State<WorkflowListScreen> {
  int _tab = 0; // 0 active, 1 completed

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final all = eco.myWorkflows;
    final shown = all.where((w) => _tab == 0 ? !w.isComplete : w.isComplete).toList();
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Workflows', subtitle: 'Connected to-dos, step by step'),
      floatingActionButton: eco.canStartWorkflows
          ? FloatingActionButton.extended(
              key: const Key('wf_start'),
              onPressed: () => startWorkflowFlow(context),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Start'),
            )
          : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
        children: [
          KitSegmented(
            options: [
              (Icons.route_rounded, 'Active (${all.where((w) => !w.isComplete).length})'),
              (Icons.verified_rounded, 'Completed (${all.where((w) => w.isComplete).length})'),
            ],
            selected: _tab,
            onSelected: (i) => setState(() => _tab = i),
          ),
          const SizedBox(height: 12),
          if (shown.isEmpty)
            KitEmptyState(
              icon: Icons.route_rounded,
              title: _tab == 0 ? 'No active workflows' : 'Nothing completed yet',
              message: eco.canStartWorkflows
                  ? 'Tap Start to begin a Content Reel, Product Reel and more.'
                  : 'When the OTM adds you to a workflow, it shows here.',
            ),
          for (final w in shown)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: WorkflowCard(workflow: w),
            ),
        ],
      ),
    );
  }
}

class WorkflowCard extends StatelessWidget {
  final Workflow workflow;
  const WorkflowCard({super.key, required this.workflow});

  @override
  Widget build(BuildContext context) {
    final w = workflow;
    final a = w.activeIndex;
    final total = w.steps.length;
    return KitCard(
      key: Key('wf_card_${w.id}'),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => WorkflowRoadmapScreen(workflowId: w.id))),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(w.template?.emoji ?? '🧭', style: const TextStyle(fontSize: 22)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(w.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: kitTitle(15)),
                    Text(
                      '${w.template?.name ?? 'Workflow'} · by ${w.createdByName.split(' ').first} · ${_d(w.createdAt)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: kitBody(12),
                    ),
                  ],
                ),
              ),
              KitPill(
                w.isComplete ? 'Done' : 'Step ${a + 1}/$total',
                w.isComplete ? const Color(0xFF059669) : _stateColor(w.stateOf(a)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          KitBar(progress: w.stepsDone / total, color: const Color(0xFF059669), height: 6),
          if (!w.isComplete) ...[
            const SizedBox(height: 8),
            Text('Now: ${w.steps[a].title} · ${_stateLabel(w, a)}', style: kitBody(12.5)),
          ],
        ],
      ),
    );
  }
}

// ===========================================================================
// Start a workflow: name it and choose people for each step
// ===========================================================================
class WorkflowCreateScreen extends StatefulWidget {
  final String templateKey;
  const WorkflowCreateScreen({super.key, required this.templateKey});

  @override
  State<WorkflowCreateScreen> createState() => _WorkflowCreateScreenState();
}

class _WorkflowCreateScreenState extends State<WorkflowCreateScreen> {
  final _title = TextEditingController();
  final _note = TextEditingController();
  DateTime? _due;
  late final List<Set<String>> _picked;
  String? _error;

  WorkflowTemplate get _t => WorkflowTemplate.byKey(widget.templateKey)!;

  @override
  void initState() {
    super.initState();
    _picked = [for (final _ in _t.steps) <String>{}];
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  void _start(EcosystemProvider eco) {
    final err = eco.createWorkflow(
      templateKey: _t.key,
      title: _title.text,
      note: _note.text,
      dueDate: _due,
      assignees: [for (final s in _picked) s.toList()],
    );
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    final w = eco.workflows.first;
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => WorkflowRoadmapScreen(workflowId: w.id)));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Started. ${w.steps.first.title} is with ${w.steps.first.assignees.length} people now.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final t = _t;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(title: '${t.emoji} ${t.name}', subtitle: '${t.steps.length} connected steps'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          TextField(
            key: const Key('wf_title'),
            controller: _title,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Name',
              hintText: 'e.g. ${t.name} – Diwali necklace',
              border: const OutlineInputBorder(),
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('wf_note'),
            controller: _note,
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Notes for the team (optional)',
              border: OutlineInputBorder(),
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('wf_due'),
            onPressed: () async {
              final n = DateTime.now();
              final p = await showDatePicker(
                context: context,
                initialDate: _due ?? n.add(const Duration(days: 3)),
                firstDate: DateTime(n.year, n.month, n.day),
                lastDate: DateTime(n.year + 1, n.month, n.day),
              );
              if (p != null) setState(() => _due = p);
            },
            icon: const Icon(Icons.event_rounded),
            label: Text(_due == null ? 'Target date (optional)' : 'Target: ${_d(_due!)} ${_due!.year}'),
          ),
          const SizedBox(height: 16),
          const KitSectionHeader('Who does each step', subtitle: 'Only the roles from the Konar book are shown'),
          const SizedBox(height: 8),
          for (var i = 0; i < t.steps.length; i++) _stepPicker(eco, i, t.steps[i]),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(_error!, key: const Key('wf_error'), style: kitBody(13).copyWith(color: const Color(0xFFDC2626))),
            ),
          FilledButton.icon(
            key: const Key('wf_create'),
            onPressed: () => _start(eco),
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Start workflow'),
          ),
        ],
      ),
    );
  }

  Widget _stepPicker(EcosystemProvider eco, int i, WorkflowStepTemplate step) {
    final people = eco.eligibleForWorkflowStep(step);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: KitCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 13,
                  backgroundColor: AppColors.primary,
                  child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(step.title, style: kitTitle(15))),
                Text('${_picked[i].length} picked', style: kitBody(12)),
              ],
            ),
            const SizedBox(height: 4),
            Text(step.items.join(' · '), style: kitBody(12)),
            const SizedBox(height: 4),
            Text('Roles: ${step.roles.join(', ')}', style: kitBody(11.5).copyWith(color: AppColors.textMuted)),
            const SizedBox(height: 8),
            if (people.isEmpty)
              Text('Nobody with these roles yet.', style: kitBody(12.5))
            else
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final e in people)
                    FilterChip(
                      key: Key('wf_pick_${i}_${e.id}'),
                      avatar: PersonAvatar(empId: e.id, name: e.name, size: 22),
                      label: Text('${e.name.split(' ').first} · ${EcosystemProvider.workflowRoleOf(e)}',
                          style: GoogleFonts.outfit(fontSize: 12.5, fontWeight: FontWeight.w600)),
                      selected: _picked[i].contains(e.id),
                      showCheckmark: false,
                      selectedColor: AppColors.primary.withOpacity(0.15),
                      onSelected: (on) => setState(() {
                        on ? _picked[i].add(e.id) : _picked[i].remove(e.id);
                        _error = null;
                      }),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// The roadmap
// ===========================================================================
class WorkflowRoadmapScreen extends StatelessWidget {
  final String workflowId;
  const WorkflowRoadmapScreen({super.key, required this.workflowId});

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final w = eco.workflows.where((x) => x.id == workflowId).firstOrNull;
    if (w == null) {
      return const Scaffold(
        appBar: MnAppBar(title: 'Workflow'),
        body: Center(child: Text('This workflow is not available.')),
      );
    }
    final me = eco.currentEmployee.id;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(title: w.title, subtitle: '${w.template?.name ?? 'Workflow'} · roadmap'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          KitCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(w.template?.emoji ?? '🧭', style: const TextStyle(fontSize: 26)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        w.isComplete ? 'All ${w.steps.length} steps done' : '${w.stepsDone} of ${w.steps.length} steps done',
                        key: const Key('wf_progress'),
                        style: kitTitle(16),
                      ),
                    ),
                    if (w.dueDate != null) KitPill('Target ${_d(w.dueDate!)}', const Color(0xFF0369A1)),
                  ],
                ),
                const SizedBox(height: 8),
                KitBar(progress: w.stepsDone / w.steps.length, color: const Color(0xFF059669), height: 7),
                const SizedBox(height: 8),
                Text('Started by ${w.createdByName} on ${_d(w.createdAt)}', style: kitBody(12)),
                if (w.note.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(w.note, style: kitBody(13)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          for (var i = 0; i < w.steps.length; i++)
            _RoadmapStep(workflow: w, index: i, me: me, isLast: i == w.steps.length - 1),
        ],
      ),
    );
  }
}

class _RoadmapStep extends StatelessWidget {
  final Workflow workflow;
  final int index;
  final String me;
  final bool isLast;
  const _RoadmapStep({required this.workflow, required this.index, required this.me, required this.isLast});

  @override
  Widget build(BuildContext context) {
    final eco = context.read<EcosystemProvider>();
    final w = workflow;
    final step = w.steps[index];
    final state = w.stateOf(index);
    final color = _stateColor(state);
    final locked = state == WorkflowStepState.locked;
    final mine = step.assignees.contains(me);
    final canAct = mine && index == w.activeIndex;
    final iDid = step.isDoneBy(me);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The road: a numbered stop and the line to the next one.
          SizedBox(
            width: 40,
            child: Column(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: state == WorkflowStepState.done ? color : Colors.white,
                    border: Border.all(color: color, width: 3),
                  ),
                  child: state == WorkflowStepState.done
                      ? const Icon(Icons.check_rounded, color: Colors.white, size: 18)
                      : (locked
                          ? Icon(Icons.lock_rounded, color: color, size: 15)
                          : Text('${index + 1}', style: TextStyle(color: color, fontWeight: FontWeight.w800))),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 3,
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      color: state == WorkflowStepState.done ? const Color(0xFF059669) : const Color(0xFFE2E8F0),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Opacity(
                opacity: locked ? 0.6 : 1,
                child: KitCard(
                  key: Key('wf_step_$index'),
                  borderColor: canAct && !iDid ? AppColors.primary.withOpacity(0.5) : null,
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text('Step ${index + 1} · ${step.title}', style: kitTitle(15))),
                          KitPill(_stateLabel(w, index), color),
                        ],
                      ),
                      const SizedBox(height: 6),
                      for (final it in step.items)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.circle, size: 6, color: AppColors.textMuted),
                              const SizedBox(width: 8),
                              Expanded(child: Text(it, style: kitBody(12.5))),
                            ],
                          ),
                        ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final id in step.assignees) _person(eco, id, step.isDoneBy(id), id == me),
                        ],
                      ),
                      if (canAct) ...[
                        const SizedBox(height: 10),
                        if (!iDid)
                          FilledButton.icon(
                            key: Key('wf_done_$index'),
                            onPressed: () {
                              final err = eco.markWorkflowStep(w.id, index);
                              if (err != null) {
                                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
                              }
                            },
                            icon: const Icon(Icons.check_rounded),
                            label: const Text('Mark my part done'),
                          )
                        else
                          Row(
                            children: [
                              const Icon(Icons.check_circle_rounded, color: Color(0xFF059669), size: 18),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Your part is done. Waiting for ${step.assignees.length - step.doneCount} more.',
                                  style: kitBody(12.5),
                                ),
                              ),
                              TextButton(
                                key: Key('wf_undo_$index'),
                                onPressed: () => eco.markWorkflowStep(w.id, index, done: false),
                                child: const Text('Undo'),
                              ),
                            ],
                          ),
                      ],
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

  Widget _person(EcosystemProvider eco, String id, bool done, bool isMe) {
    final e = eco.allEmployees.where((x) => x.id == id).firstOrNull;
    final name = e?.name.split(' ').first ?? id;
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
      decoration: BoxDecoration(
        color: done ? const Color(0xFFECFDF5) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: done ? const Color(0xFFA7F3D0) : const Color(0xFFE2E8F0)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PersonAvatar(empId: id, name: e?.name, size: 22),
          const SizedBox(width: 6),
          Text(
            '${isMe ? 'You' : name}${e == null ? '' : ' · ${EcosystemProvider.workflowRoleOf(e)}'}',
            style: GoogleFonts.outfit(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 4),
          Icon(
            done ? Icons.check_circle_rounded : Icons.schedule_rounded,
            size: 15,
            color: done ? const Color(0xFF059669) : const Color(0xFF94A3B8),
          ),
        ],
      ),
    );
  }
}

/// "Connected to-dos" waiting for the signed-in person, shown at the top of
/// their to-do list. Tap one to open its roadmap.
class MyConnectedTodos extends StatelessWidget {
  const MyConnectedTodos({super.key});

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final actions = eco.myWorkflowActions;
    if (actions.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('CONNECTED TO-DOS', style: GoogleFonts.outfit(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: AppColors.primary)),
        const SizedBox(height: 6),
        for (final (w, i) in actions)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Material(
              color: const Color(0xFFFDF2F8),
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                key: Key('connected_${w.id}'),
                borderRadius: BorderRadius.circular(12),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => WorkflowRoadmapScreen(workflowId: w.id)),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
                  child: Row(
                    children: [
                      Text(w.template?.emoji ?? '🧭', style: const TextStyle(fontSize: 18)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(w.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.outfit(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textDark)),
                            Text(
                              'Step ${i + 1}/${w.steps.length}: ${w.steps[i].title} · with ${w.steps[i].assignees.where((x) => x != eco.currentEmployee.id).map((x) => eco.allEmployees.where((e) => e.id == x).firstOrNull?.name.split(' ').first ?? x).join(', ')}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: kitBody(11.5),
                            ),
                          ],
                        ),
                      ),
                      KitPill(
                        w.stateOf(i) == WorkflowStepState.partial ? 'Partly done' : 'To do',
                        _stateColor(w.stateOf(i)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 6),
      ],
    );
  }
}
