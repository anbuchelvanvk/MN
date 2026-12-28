import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../core/services/reminder_alarm_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/person_avatar.dart';
import '../../core/widgets/pillar_kit.dart';
import 'package:image_picker/image_picker.dart';
import '../../services/image_optimization_service.dart';
import '../../models/task_model.dart';
import '../../models/workflow_model.dart';
import '../../providers/ecosystem_provider.dart';
import 'package:mn_family_app/core/role_names.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _d(DateTime d) => '${d.day} ${_months[d.month - 1]}';

String _hm(DateTime d) => '${d.hour % 12 == 0 ? 12 : d.hour % 12}:${d.minute.toString().padLeft(2, '0')} ${d.hour >= 12 ? 'PM' : 'AM'}';

/// "6 Dec, 4:30 PM" (or "6 Dec" for an older date-only due date).
/// "2 days late" / "5 h late".
String _lateBy(Duration d) => d.inDays >= 1
    ? '${d.inDays} day${d.inDays == 1 ? '' : 's'} late'
    : (d.inHours >= 1 ? '${d.inHours} h late' : '${d.inMinutes} min late');

String _whenDue(Workflow w) => w.hasDueTime ? '${_d(w.dueDate!)}, ${_hm(w.dueDate!)}' : _d(w.dueDate!);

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
    WorkflowStepState.partial => step.waitingForCheck
        ? 'Waiting for the check'
        : (step.everyoneDone && !step.photoOk
            ? 'Photo needed'
            : 'Partially done · ${step.doneCount} of ${step.assignees.length}'),
    WorkflowStepState.active => 'In progress · 0 of ${step.assignees.length}',
    WorkflowStepState.locked => 'Locked',
  };
}

/// Opens the template picker (Konar processes, saved templates and
/// "Custom"), then the start screen (OTM / CEO).
Future<void> startWorkflowFlow(BuildContext context, {String? templateKey}) async {
  final eco = context.read<EcosystemProvider>();
  final key = templateKey ??
      await showModalBottomSheet<String>(
        context: context,
        backgroundColor: Colors.white,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (ctx) {
          final processes = WorkflowTemplate.builtIn;
          final saved = WorkflowTemplate.savedTemplates.values.toList();
          Widget tile(WorkflowTemplate t, {Widget? trailing}) => ListTile(
                key: Key('wf_template_${t.key}'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: Text(t.emoji, style: const TextStyle(fontSize: 26)),
                title: Text(t.name, style: kitTitle(15)),
                subtitle: Text(
                    t.key == WorkflowTemplate.customKey ? t.description : '${t.steps.length} steps · ${t.description}',
                    style: kitBody(12)),
                trailing: trailing ?? const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.pop(ctx, t.key),
              );
          Widget head(String text) => Padding(
                padding: const EdgeInsets.fromLTRB(4, 14, 4, 2),
                child: Text(text,
                    style: GoogleFonts.outfit(
                        fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: AppColors.textMuted)),
              );
          return SafeArea(
            child: DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.8,
              maxChildSize: 0.95,
              builder: (_, scroll) => ListView(
                controller: scroll,
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                children: [
                  Text('What are you starting?', style: kitTitle(18)),
                  const SizedBox(height: 4),
                  Text('Each type comes with its steps from the Konar book. Pick Custom to make your own.',
                      style: kitBody(12.5)),
                  head('ONE-TIME'),
                  tile(WorkflowTemplate.custom),
                  if (processes.isNotEmpty) head('KONAR PROCESSES'),
                  for (final t in processes) tile(t),
                  if (saved.isNotEmpty) head('SAVED TEMPLATES'),
                  for (final t in saved)
                    tile(t,
                        trailing: IconButton(
                          key: Key('wf_template_delete_${t.key}'),
                          tooltip: 'Delete template',
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () {
                            eco.deleteWorkflowTemplate(t.key);
                            Navigator.pop(ctx);
                          },
                        )),
                ],
              ),
            ),
          );
        },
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
    final all = eco.myWorkflows.where((w) => !w.isOrder).toList();
    final shown = all.where((w) => _tab == 0 ? !w.isComplete : w.isComplete).toList();
    // Overdue ones (2+ days past the overall due date) go first, in the alert zone.
    final alert = _tab == 0 ? shown.where((w) => w.isOverdue()).toList() : <Workflow>[];
    final rest = shown.where((w) => !alert.contains(w)).toList();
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
          if (alert.isNotEmpty)
            Container(
              key: const Key('wf_alert_zone'),
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFFCA5A5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.warning_amber_rounded, color: Color(0xFFDC2626), size: 18),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text('ALERT ZONE · ${alert.length} OVERDUE',
                            style: GoogleFonts.outfit(
                                fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: const Color(0xFFB91C1C))),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 2, bottom: 8),
                    child: Text('More than ${Workflow.overdueGraceDays} days past the overall due date and still not finished.',
                        style: kitBody(11.5)),
                  ),
                  for (final w in alert)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: WorkflowCard(workflow: w),
                    ),
                ],
              ),
            ),
          for (final w in rest)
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
    final overdue = w.isOverdue();
    final me = context.watch<EcosystemProvider>().currentEmployee.id;
    final needTarget = w.missingTargets(me).isNotEmpty;
    return KitCard(
      key: Key('wf_card_${w.id}'),
      borderColor: overdue ? const Color(0xFFDC2626) : null,
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => WorkflowRoadmapScreen(workflowId: w.id))),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(w.emoji, style: const TextStyle(fontSize: 22)),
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
          if (overdue || w.hasLateStep || needTarget || w.dueDate != null) ...[
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 4, children: [
              if (overdue)
                KitPill('🚨 Overdue · ${w.daysPastDue()} days past due', const Color(0xFFDC2626), key: Key('wf_overdue_${w.id}'))
              else if (w.hasLateStep)
                const KitPill('Late', Color(0xFFDC2626)),
              if (w.dueDate != null && !w.isComplete && !overdue) KitPill('Due ${_whenDue(w)}', const Color(0xFF0369A1)),
              if (needTarget) KitPill('🎯 Set your target date', const Color(0xFFB45309), key: Key('wf_need_target_${w.id}')),
            ]),
          ],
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

/// A step while it is being planned or edited.
class _Draft {
  String title;
  List<String> items;
  final Set<String> picked;

  /// Konar roles shown for picking; null = everyone.
  List<String>? roles;
  bool showAll;

  /// 'work' or 'approval'; photo needed; when it should be done.
  String type;
  bool needsPhoto;
  DateTime? dueAt;

  /// Checkers ("(Check)" stages) and what a running step already holds.
  final List<String> checkers;
  final WorkflowStep? base;

  /// A finished step of a running workflow: shown, not editable.
  final bool locked;

  _Draft({
    required this.title,
    required this.items,
    Set<String>? picked,
    this.roles,
    this.showAll = false,
    this.type = WorkflowStepType.work,
    bool? needsPhoto,
    this.dueAt,
    List<String>? checkers,
    this.base,
    this.locked = false,
  })  : picked = picked ?? <String>{},
        needsPhoto = needsPhoto ?? type == WorkflowStepType.work,
        checkers = checkers ?? <String>[];

  factory _Draft.fromStep(WorkflowStep s, {List<String>? roles, bool locked = false}) => _Draft(
        title: s.title,
        items: List.of(s.items),
        picked: s.assignees.toSet(),
        roles: roles,
        type: s.type,
        needsPhoto: s.needsPhoto,
        dueAt: s.dueAt,
        checkers: List.of(s.checkers),
        base: s,
        locked: locked,
      );

  bool get isApproval => type == WorkflowStepType.approval;

  WorkflowStep toStep() {
    final b = base;
    return WorkflowStep(
      title: title,
      items: items,
      assignees: picked.toList(),
      type: type,
      needsPhoto: needsPhoto,
      dueAt: dueAt,
      checkers: checkers,
      doneBy: {
        if (b != null)
          for (final e in b.doneBy.entries)
            if (picked.contains(e.key)) e.key: e.value,
      },
      notes: {
        if (b != null)
          for (final e in b.notes.entries)
            if (picked.contains(e.key) || e.key.startsWith('check_')) e.key: e.value,
      },
      photoBy: b == null ? const [] : b.photoBy.where(picked.contains).toList(),
      checkedBy: b == null ? const {} : {for (final e in b.checkedBy.entries) if (checkers.contains(e.key)) e.key: e.value},
      returnNote: b?.returnNote ?? '',
      targets: b == null ? const {} : {for (final e in b.targets.entries) if (picked.contains(e.key)) e.key: e.value},
    );
  }
}

String _dueLabel(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${_d(d)}, $h:${d.minute.toString().padLeft(2, '0')} ${d.hour >= 12 ? 'PM' : 'AM'}';
}

/// Rename a step, edit its checklist (one item per line), and set its kind
/// (work or approval), whether a photo is needed and when it is due.
Future<bool> _editDraft(BuildContext context, _Draft d, {required bool isNew}) async {
  final title = TextEditingController(text: d.title);
  final items = TextEditingController(text: d.items.join('\n'));
  var type = d.type;
  var photo = d.needsPhoto;
  var due = d.dueAt;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(isNew ? 'New step' : 'Edit step', style: kitTitle(18)),
              const SizedBox(height: 12),
              TextField(
                key: const Key('wf_step_title'),
                controller: title,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Step name', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('wf_step_items'),
                controller: items,
                minLines: 2,
                maxLines: 6,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Checklist (one per line, optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                key: const Key('wf_step_type'),
                segments: const [
                  ButtonSegment(value: WorkflowStepType.work, icon: Icon(Icons.handyman_rounded), label: Text('Work')),
                  ButtonSegment(
                      value: WorkflowStepType.approval, icon: Icon(Icons.verified_rounded), label: Text('Approval')),
                ],
                selected: {type},
                onSelectionChanged: (v) => set(() {
                  type = v.first;
                  if (type == WorkflowStepType.approval) photo = false;
                }),
              ),
              const SizedBox(height: 4),
              Text(
                type == WorkflowStepType.approval
                    ? 'The people you pick approve the work, or send it back to the step before with a note.'
                    : 'Everyone picked marks their part done with a comment.',
                style: kitBody(12),
              ),
              SwitchListTile(
                key: const Key('wf_step_photo'),
                contentPadding: EdgeInsets.zero,
                value: photo,
                onChanged: (v) => set(() => photo = v),
                title: const Text('Photo needed'),
                subtitle: const Text('At least one person adds a photo or screenshot'),
              ),
              OutlinedButton.icon(
                key: const Key('wf_step_due'),
                icon: const Icon(Icons.alarm_rounded, size: 18),
                label: Text(due == null ? 'Due time (optional)' : 'Due ${_dueLabel(due!)}'),
                onPressed: () async {
                  final n = DateTime.now();
                  final day = await showDatePicker(
                    context: ctx,
                    initialDate: due ?? n,
                    firstDate: DateTime(n.year, n.month, n.day),
                    lastDate: DateTime(n.year + 1, n.month, n.day),
                  );
                  if (day == null || !ctx.mounted) return;
                  final time = await showTimePicker(
                    context: ctx,
                    initialTime: due == null ? const TimeOfDay(hour: 18, minute: 0) : TimeOfDay.fromDateTime(due!),
                  );
                  if (time == null) return;
                  set(() => due = DateTime(day.year, day.month, day.day, time.hour, time.minute));
                },
              ),
              if (due != null)
                TextButton(onPressed: () => set(() => due = null), child: const Text('Remove due time')),
              const SizedBox(height: 10),
              FilledButton(
                key: const Key('wf_step_save'),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Save step'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  if (ok == true && title.text.trim().isNotEmpty) {
    d.title = title.text.trim();
    d.items = items.text.split('\n').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
    d.type = type;
    d.needsPhoto = photo;
    d.dueAt = due;
    return true;
  }
  return false;
}

/// The list of steps with their people: rename / edit checklist, add a step
/// after any step, remove steps, and pick people (Konar roles, or everyone).
class _StepsEditor extends StatefulWidget {
  final List<_Draft> drafts;
  final VoidCallback onChanged;
  const _StepsEditor({required this.drafts, required this.onChanged});

  @override
  State<_StepsEditor> createState() => _StepsEditorState();
}

class _StepsEditorState extends State<_StepsEditor> {
  List<_Draft> get _d => widget.drafts;

  void _changed() {
    setState(() {});
    widget.onChanged();
  }

  Future<void> _addAfter(int i) async {
    // New steps you add: anyone can be picked.
    final d = _Draft(title: '', items: [], roles: null, showAll: true);
    if (await _editDraft(context, d, isNew: true)) {
      _d.insert(i + 1, d);
      _changed();
    }
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final editable = _d.where((x) => !x.locked).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < _d.length; i++) _card(eco, i, editable),
        OutlinedButton.icon(
          key: const Key('wf_add_step_end'),
          onPressed: () => _addAfter(_d.length - 1),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add a step at the end'),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _card(EcosystemProvider eco, int i, int editable) {
    final d = _d[i];
    final people = d.showAll || d.roles == null
        ? (eco.allEmployees.where((e) => !e.isCeo || d.isApproval).toList()..sort((a, b) => a.name.compareTo(b.name)))
        : eco.eligibleForWorkflowStep(WorkflowStepTemplate(d.title, d.items, d.roles!));
    // Keep anyone already picked visible even if they are outside the filter.
    final shown = [
      ...people,
      ...eco.allEmployees.where((e) => d.picked.contains(e.id) && !people.any((p) => p.id == e.id)),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Opacity(
        opacity: d.locked ? 0.65 : 1,
        child: KitCard(
          key: Key('wf_draft_$i'),
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 13,
                    backgroundColor: d.locked ? const Color(0xFF059669) : AppColors.primary,
                    child: d.locked
                        ? const Icon(Icons.check_rounded, size: 15, color: Colors.white)
                        : Text('${i + 1}',
                            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(d.title.isEmpty ? 'Untitled step' : d.title, style: kitTitle(15))),
                  if (d.locked)
                    const Padding(padding: EdgeInsets.only(right: 8), child: KitPill('Done', Color(0xFF059669)))
                  else
                    PopupMenuButton<String>(
                      key: Key('wf_menu_$i'),
                      onSelected: (v) async {
                        if (v == 'edit') {
                          if (await _editDraft(context, d, isNew: false)) _changed();
                        } else if (v == 'add') {
                          await _addAfter(i);
                        } else if (v == 'remove') {
                          _d.removeAt(i);
                          _changed();
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(value: 'edit', child: Text('Edit step (name, checklist, type, photo, due)')),
                        const PopupMenuItem(value: 'add', child: Text('Add a step after this')),
                        if (editable > 1) const PopupMenuItem(value: 'remove', child: Text('Remove this step')),
                      ],
                    ),
                ],
              ),
              if (d.items.isNotEmpty) ...[
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(d.items.join(' · '), style: kitBody(12)),
                ),
              ],
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (d.isApproval) const KitPill('Approval', Color(0xFF7C3AED)),
                  if (d.needsPhoto) const KitPill('📷 Photo needed', Color(0xFF0369A1)),
                  if (d.dueAt != null) KitPill('⏰ ${_dueLabel(d.dueAt!)}', const Color(0xFFB45309)),
                  if (d.checkers.isNotEmpty)
                    KitPill(
                        '☑ Check: ${d.checkers.map((id) => eco.allEmployees.where((e) => e.id == id).firstOrNull?.name.split(' ').first ?? id).join(', ')}',
                        const Color(0xFF059669)),
                ],
              ),
              if (!d.locked) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        d.roles == null
                            ? 'Anyone can be picked'
                            : (d.showAll ? 'Showing everyone' : 'Roles: ${d.roles!.map(roleCodeName).join(', ')}'),
                        style: kitBody(11.5).copyWith(color: AppColors.textMuted),
                      ),
                    ),
                    if (d.roles != null)
                      TextButton(
                        key: Key('wf_showall_$i'),
                        onPressed: () => setState(() => d.showAll = !d.showAll),
                        child: Text(d.showAll ? 'Konar roles only' : 'Show everyone'),
                      ),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final e in shown)
                      FilterChip(
                        key: Key('wf_pick_${i}_${e.id}'),
                        avatar: PersonAvatar(empId: e.id, name: e.name, size: 22),
                        label: Text('${e.name.split(' ').first} · ${EcosystemProvider.workflowRoleOf(e)}',
                            style: GoogleFonts.outfit(fontSize: 12.5, fontWeight: FontWeight.w600)),
                        selected: d.picked.contains(e.id),
                        showCheckmark: false,
                        selectedColor: AppColors.primary.withOpacity(0.15),
                        onSelected: (on) {
                          on ? d.picked.add(e.id) : d.picked.remove(e.id);
                          _changed();
                        },
                      ),
                  ],
                ),
              ] else
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    d.picked.map((id) => eco.allEmployees.where((e) => e.id == id).firstOrNull?.name.split(' ').first ?? id).join(', '),
                    style: kitBody(12),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ===========================================================================
// Start a workflow: name it, shape the steps, choose people for each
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
  final _templateName = TextEditingController();
  String? _brand;
  final Set<String> _platforms = {'Website'};
  // Listing target for each platform picked.
  final Map<String, TextEditingController> _targets = {
    for (final p in Workflow.listingPlatforms) p: TextEditingController(),
  };
  bool _saveTemplate = false;
  DateTime? _due;
  List<_Draft> _drafts = [];
  String? _error;
  bool _ready = false;

  WorkflowTemplate get _t => WorkflowTemplate.byKey(widget.templateKey)!;
  bool get _custom => _t.key == WorkflowTemplate.customKey;
  bool get _brandPick => _t.key == 'website_listing';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ready) return;
    _ready = true;
    _buildDrafts(context.read<EcosystemProvider>());
  }

  /// The template's steps with people filled in where the book is clear:
  /// approval steps go to the CEO, order stages to the brand's sales person,
  /// and "(Check)" stages get the OSH as checker.
  void _buildDrafts(EcosystemProvider eco) {
    final steps = _t.steps;
    _drafts = [
      for (final s in steps)
        _Draft(
          title: s.title,
          items: List.of(s.items),
          roles: s.roles,
          type: s.type,
          needsPhoto: s.needsPhoto,
          checkers: eco.peopleWithRoles(s.checkRoles),
          picked: {
            if (s.isApproval && s.roles.contains('CEO')) ...eco.peopleWithRoles(['CEO']),
          },
        ),
    ];
  }

  @override
  void dispose() {
    for (final c in [_title, _note, _templateName, ..._targets.values]) {
      c.dispose();
    }
    super.dispose();
  }

  void _start(EcosystemProvider eco) {
    final steps = [for (final d in _drafts) d.toStep()];
    final err = eco.createWorkflow(
      templateKey: _t.key,
      title: _title.text,
      note: _note.text,
      dueDate: _due,
      steps: steps,
      brand: _brandPick ? (_brand ?? 'MN Jewel Park') : null,
      platforms: _brandPick ? _platforms.toList() : const [],
      listingTargets: _brandPick
          ? {for (final p in _platforms) p: int.tryParse(_targets[p]!.text.trim()) ?? 0}
          : const {},
    );
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    if (_saveTemplate) {
      eco.saveWorkflowTemplate(
        name: _templateName.text.trim().isEmpty ? _title.text.trim() : _templateName.text.trim(),
        emoji: _custom ? '🧩' : _t.emoji,
        steps: steps,
      );
    }
    final w = eco.workflows.first;
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => WorkflowRoadmapScreen(workflowId: w.id)));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Started. ${w.steps.first.title} is with ${w.steps.first.assignees.length} people now.')),
    );
  }

  InputDecoration _dec(String label, {String? hint}) => InputDecoration(
        labelText: label,
        hintText: hint,
        border: const OutlineInputBorder(),
        filled: true,
        fillColor: Colors.white,
      );

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final t = _t;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(
        title: _custom ? '🧩 Custom connected to-do' : '${t.emoji} ${t.name}',
        subtitle: '${_drafts.length} connected steps',
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          if (_custom)
            KitCard(
              padding: const EdgeInsets.all(14),
              child: Text(
                'A one-time connected to-do: add the steps in order, pick the people for each, '
                'and choose whether a step is work or an approval. Tick "Save as a template" to use it again.',
                style: kitBody(12.5),
              ),
            ),
          if (_custom) const SizedBox(height: 12),
          TextField(
            key: const Key('wf_title'),
            controller: _title,
            textCapitalization: TextCapitalization.sentences,
            decoration: _dec('Name', hint: 'e.g. ${_custom ? 'Showroom launch' : t.name} – Diwali'),
          ),
          const SizedBox(height: 10),
          if (_brandPick) ...[
            Wrap(
              spacing: 8,
              children: [
                for (final b in WorkflowTemplate.brands)
                  ChoiceChip(
                    key: Key('wf_brand_$b'),
                    label: Text(b),
                    selected: (_brand ?? 'MN Jewel Park') == b,
                    onSelected: (_) => setState(() => _brand = b),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text('List it on (pick one or more)', style: kitTitle(13)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final p in Workflow.listingPlatforms)
                  FilterChip(
                    key: Key('wf_platform_$p'),
                    label: Text(p),
                    selected: _platforms.contains(p),
                    onSelected: (v) => setState(() => v ? _platforms.add(p) : _platforms.remove(p)),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text('Listing target for each platform', style: kitTitle(13)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final p in Workflow.listingPlatforms)
                  if (_platforms.contains(p))
                    SizedBox(
                      width: 140,
                      child: TextField(
                        key: Key('wf_target_$p'),
                        controller: _targets[p],
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                        decoration: _dec(p, hint: 'e.g. 17'),
                      ),
                    ),
              ],
            ),
            const SizedBox(height: 4),
            Text('At the Listing step, the person listing enters how many went on each platform that day; '
                'those numbers count on the daily and monthly scorecards. Short of a target needs a reason.',
                style: kitBody(11.5)),
            const SizedBox(height: 10),
          ],
          TextField(
            key: const Key('wf_note'),
            controller: _note,
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            decoration: _dec('Notes for the team (optional)'),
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
              if (p == null || !context.mounted) return;
              final t = await showTimePicker(
                context: context,
                helpText: 'DUE TIME',
                initialTime: _due != null && (_due!.hour != 0 || _due!.minute != 0)
                    ? TimeOfDay.fromDateTime(_due!)
                    : const TimeOfDay(hour: 18, minute: 0),
              );
              if (t == null) return;
              setState(() => _due = DateTime(p.year, p.month, p.day, t.hour, t.minute));
            },
            icon: const Icon(Icons.event_rounded),
            label: Text(_due == null ? 'Due date and time (optional)' : 'Due: ${EcosystemProvider.workflowWhen(_due!)}'),
          ),
          const SizedBox(height: 16),
          KitSectionHeader(_custom ? 'Your steps' : 'Steps and people',
              subtitle: 'Use ⋮ to edit a step (type, photo, due time), add one after it, or remove it.'),
          const SizedBox(height: 8),
          _StepsEditor(drafts: _drafts, onChanged: () => setState(() => _error = null)),
          if (eco.canStartWorkflows) ...[
            CheckboxListTile(
              key: const Key('wf_save_template'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _saveTemplate,
              onChanged: (v) => setState(() => _saveTemplate = v ?? false),
              title: const Text('Save these steps as a template'),
              subtitle: const Text('It shows under "Saved templates" next time'),
            ),
            if (_saveTemplate)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TextField(
                  key: const Key('wf_template_name'),
                  controller: _templateName,
                  decoration: _dec('Template name', hint: 'e.g. Reel with model booking'),
                ),
              ),
          ],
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
}

// ===========================================================================
// Edit the steps of a running workflow (OTM / CEO)
// ===========================================================================
class WorkflowEditScreen extends StatefulWidget {
  final String workflowId;
  const WorkflowEditScreen({super.key, required this.workflowId});

  @override
  State<WorkflowEditScreen> createState() => _WorkflowEditScreenState();
}

class _WorkflowEditScreenState extends State<WorkflowEditScreen> {
  List<_Draft>? _drafts;
  String? _error;

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final w = eco.workflows.where((x) => x.id == widget.workflowId).firstOrNull;
    if (w == null) {
      return const Scaffold(appBar: MnAppBar(title: 'Edit steps'), body: Center(child: Text('Not available.')));
    }
    final tmplSteps = w.template?.steps ?? const <WorkflowStepTemplate>[];
    List<String>? rolesFor(String title) {
      for (final s in tmplSteps) {
        if (s.title == title) return s.roles;
      }
      return null;
    }

    _drafts ??= [
      for (var i = 0; i < w.steps.length; i++)
        _Draft.fromStep(w.steps[i], roles: rolesFor(w.steps[i].title), locked: i < w.stepsDone),
    ];
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(title: 'Edit steps', subtitle: w.title),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          Text('Finished steps stay as they are. Change the current and later steps, add steps in between, '
              'or remove them. Ticks already given are kept.',
              style: kitBody(12.5)),
          const SizedBox(height: 12),
          _StepsEditor(drafts: _drafts!, onChanged: () => setState(() => _error = null)),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(_error!, key: const Key('wf_edit_error'), style: kitBody(13).copyWith(color: const Color(0xFFDC2626))),
            ),
          FilledButton.icon(
            key: const Key('wf_edit_save'),
            onPressed: () {
              final err = eco.updateWorkflowSteps(w.id, [for (final d in _drafts!) d.toStep()]);
              if (err != null) {
                setState(() => _error = err);
                return;
              }
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Steps updated.')));
            },
            icon: const Icon(Icons.check_rounded),
            label: const Text('Save changes'),
          ),
        ],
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
      appBar: MnAppBar(title: w.title, subtitle: '${w.template?.name ?? (w.isOrder ? 'Order' : 'Workflow')} · roadmap'),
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
                    Text(w.emoji, style: const TextStyle(fontSize: 26)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        w.isComplete ? 'All ${w.steps.length} steps done' : '${w.stepsDone} of ${w.steps.length} steps done',
                        key: const Key('wf_progress'),
                        style: kitTitle(16),
                      ),
                    ),
                    if (w.isComplete && w.finishedAt != null)
                      KitPill('Done ${_d(w.finishedAt!)}, ${_hm(w.finishedAt!)}', const Color(0xFF059669),
                          key: const Key('wf_done_pill'))
                    else if (w.dueDate != null)
                      KitPill('Due ${_whenDue(w)}', const Color(0xFF0369A1), key: const Key('wf_due_pill')),
                  ],
                ),
                // Finished: when it was due and when it was done.
                if (w.isComplete && w.finishedAt != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    [
                      if (w.dueDate != null) 'Due ${_whenDue(w)}',
                      'Completed ${_d(w.finishedAt!)}, ${_hm(w.finishedAt!)}',
                      if (w.dueAt != null) w.finishedAt!.isAfter(w.dueAt!) ? _lateBy(w.finishedAt!.difference(w.dueAt!)) : 'on time',
                    ].join(' · '),
                    key: const Key('wf_finished_line'),
                    style: kitBody(12.5).copyWith(color: AppColors.textDark),
                  ),
                ],
                const SizedBox(height: 8),
                KitBar(progress: w.stepsDone / w.steps.length, color: const Color(0xFF059669), height: 7),
                if (w.isOverdue())
                  Container(
                    key: const Key('wf_overdue_banner'),
                    margin: const EdgeInsets.only(top: 10),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFCA5A5)),
                    ),
                    child: Text(
                      '🚨 Overdue: ${w.daysPastDue()} days past the overall due (${_whenDue(w)}). '
                      'It stays in the alert zone until it is finished.',
                      style: kitBody(12.5).copyWith(color: const Color(0xFFB91C1C), fontWeight: FontWeight.w600),
                    ),
                  ),
                const SizedBox(height: 8),
                Text('Started by ${w.createdByName} on ${_d(w.createdAt)}', style: kitBody(12)),
                if (w.platforms.isNotEmpty)
                  Text('${w.brand.isEmpty ? '' : '${w.brand} · '}On ${w.platforms.join(', ')}',
                      key: const Key('wf_platforms_line'), style: kitBody(12).copyWith(color: AppColors.primary)),
                if (w.note.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(w.note, style: kitBody(13)),
                ],
                if (w.isListing && (w.listingTargets.isNotEmpty || w.hasListingCounts)) ...[
                  const SizedBox(height: 8),
                  _ListingResult(w),
                ],
                if (eco.canStartWorkflows) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (!w.isComplete)
                        OutlinedButton.icon(
                          key: const Key('wf_edit_steps'),
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => WorkflowEditScreen(workflowId: w.id)),
                          ),
                          icon: const Icon(Icons.edit_road_rounded, size: 18),
                          label: const Text('Edit steps'),
                        ),
                      OutlinedButton.icon(
                        key: const Key('wf_delete'),
                        style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFDC2626)),
                        onPressed: () => _confirmDelete(context, eco, w),
                        icon: const Icon(Icons.delete_outline_rounded, size: 18),
                        label: const Text('Delete'),
                      ),
                    ],
                  ),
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

/// OTM / CEO: delete a connected to-do for everyone, after a confirm.
Future<void> _confirmDelete(BuildContext context, EcosystemProvider eco, Workflow w) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Delete this connected to-do?'),
      content: Text('"${w.title}" and its steps, comments and photos are removed for everyone. This cannot be undone.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(
          key: const Key('wf_delete_confirm'),
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final err = eco.deleteWorkflow(w.id);
  final messenger = ScaffoldMessenger.of(context);
  if (err == null) Navigator.pop(context);
  messenger.showSnackBar(SnackBar(content: Text(err ?? '"${w.title}" deleted.')));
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
    final current = index == w.activeIndex;
    final canCheck = current && step.checkers.contains(me) && step.waitingForCheck && !step.checkedBy.containsKey(me);
    final askTarget = w.askTargets && !w.isOrder && mine && !iDid && !step.isComplete;
    final myTarget = step.targetAt(me);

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
                      if (step.isApproval || step.needsPhoto || step.dueAt != null) ...[
                        const SizedBox(height: 6),
                        Wrap(spacing: 6, runSpacing: 4, children: [
                          if (step.isApproval) const KitPill('Approval', Color(0xFF7C3AED)),
                          if (step.needsPhoto) const KitPill('📷 Photo', Color(0xFF0369A1)),
                          if (step.dueAt != null)
                            KitPill(step.isLate() ? 'Late · was due ${_dueLabel(step.dueAt!)}' : 'Due ${_dueLabel(step.dueAt!)}',
                                step.isLate() ? const Color(0xFFDC2626) : const Color(0xFFB45309)),
                        ]),
                      ],
                      if (step.returnNote.isNotEmpty && current)
                        Container(
                          key: Key('wf_returned_$index'),
                          margin: const EdgeInsets.only(top: 8),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(10)),
                          child: Text('↩️ Sent back · ${step.returnNote}',
                              style: kitBody(12.5).copyWith(color: const Color(0xFFB91C1C), fontWeight: FontWeight.w600)),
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
                          for (final id in step.assignees) _person(eco, id, step.isDoneBy(id), id == me, step: step),
                        ],
                      ),
                      if (askTarget) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
                          decoration: BoxDecoration(
                            color: myTarget == null
                                ? const Color(0xFFFFFBEB)
                                : (step.isPersonLate(me) ? const Color(0xFFFEF2F2) : const Color(0xFFF0F9FF)),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: myTarget == null
                                    ? const Color(0xFFFCD34D)
                                    : (step.isPersonLate(me) ? const Color(0xFFFCA5A5) : const Color(0xFFBAE6FD))),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.flag_rounded, size: 16, color: Color(0xFFB45309)),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  myTarget == null
                                      ? 'Set the date and time you will finish your part'
                                          '${w.dueAt == null ? '.' : ' (by ${_whenDue(w)}).'}'
                                      : (step.isPersonLate(me)
                                          ? 'Your target was ${_dueLabel(myTarget)}. You are late.'
                                          : 'Your target: ${_dueLabel(myTarget)}'),
                                  key: Key('wf_my_target_$index'),
                                  style: kitBody(12).copyWith(fontWeight: FontWeight.w600),
                                ),
                              ),
                              TextButton(
                                key: Key('wf_target_$index'),
                                onPressed: () => pickWorkflowTarget(context, w, index),
                                child: Text(myTarget == null ? 'Set date' : 'Change'),
                              ),
                            ],
                          ),
                        ),
                      ],
                      // Late parts (the reason), and requests to change the person.
                      if (!w.isOrder && !locked) _StepFollowUps(workflow: w, index: index, me: me),
                      // What each person wrote, with their photo.
                      for (final id in step.assignees)
                        if ((step.notes[id] ?? '').isNotEmpty || step.photoBy.contains(id))
                          _StepComment(workflowId: w.id, step: index, empId: id, isMe: id == me),
                      for (final c in step.checkers)
                        if ((step.notes['check_$c'] ?? '').isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text('☑ ${eco.allEmployees.where((e) => e.id == c).firstOrNull?.name.split(' ').first ?? c}: ${step.notes['check_$c']}',
                                style: kitBody(12)),
                          ),
                      if (step.checkers.isNotEmpty && !locked) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(step.checkersDone ? Icons.fact_check_rounded : Icons.pending_actions_rounded,
                                size: 16, color: step.checkersDone ? const Color(0xFF059669) : const Color(0xFF64748B)),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Check by ${step.checkers.map((c) => c == me ? 'you' : (eco.allEmployees.where((e) => e.id == c).firstOrNull?.name.split(' ').first ?? c)).join(', ')}'
                                '${step.checkersDone ? ' · done' : ''}',
                                style: kitBody(12),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (canCheck) ...[
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          key: Key('wf_check_$index'),
                          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
                          onPressed: () => _check(context, eco, w, index),
                          icon: const Icon(Icons.fact_check_rounded),
                          label: const Text('Checked, all good'),
                        ),
                      ],
                      if (!locked && step.needsPhoto && step.doneCount > 0 && !step.hasPhoto)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Row(
                            children: [
                              const Icon(Icons.photo_camera_outlined, size: 15, color: Color(0xFFD97706)),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text('This step needs at least one photo before it is done.',
                                    style: kitBody(11.5).copyWith(color: const Color(0xFFB45309))),
                              ),
                            ],
                          ),
                        ),
                      if (canAct) ...[
                        const SizedBox(height: 10),
                        if (!iDid && step.isApproval)
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton.icon(
                                  key: Key('wf_done_$index'),
                                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF059669)),
                                  onPressed: () => showMarkStepSheet(context, w, index),
                                  icon: const Icon(Icons.verified_rounded),
                                  label: const Text('Approve'),
                                ),
                              ),
                              if (index > 0) ...[
                                const SizedBox(width: 8),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    key: Key('wf_sendback_$index'),
                                    onPressed: () => _sendBack(context, eco, w, index),
                                    icon: const Icon(Icons.undo_rounded),
                                    label: const Text('Send back'),
                                  ),
                                ),
                              ],
                            ],
                          )
                        else if (!iDid)
                          FilledButton.icon(
                            key: Key('wf_done_$index'),
                            // Your target date comes first; when late, the reason.
                            onPressed: askTarget && myTarget == null
                                ? () => pickWorkflowTarget(context, w, index)
                                : (step.needsDelayReason(me)
                                    ? () => askDelayReason(context, w, index)
                                    : () => showMarkStepSheet(context, w, index)),
                            icon: Icon(askTarget && myTarget == null ? Icons.flag_rounded : Icons.check_rounded),
                            label: Text(askTarget && myTarget == null ? 'Set your target date first' : 'Mark my part done'),
                          )
                        else
                          Row(
                            children: [
                              const Icon(Icons.check_circle_rounded, color: Color(0xFF059669), size: 18),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  step.waitingForCheck
                                      ? 'Everyone is done. Waiting for the check.'
                                      : (step.everyoneDone
                                          ? 'Everyone is done. A photo is still needed.'
                                          : 'Your part is done. Waiting for ${step.assignees.length - step.doneCount} more.'),
                                  style: kitBody(12.5),
                                ),
                              ),
                              if (step.everyoneDone && !step.photoOk)
                                TextButton(
                                  key: Key('wf_add_photo_$index'),
                                  onPressed: () => showMarkStepSheet(context, w, index),
                                  child: const Text('Add photo'),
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

  Future<void> _sendBack(BuildContext context, EcosystemProvider eco, Workflow w, int index) async {
    final note = TextEditingController();
    String? error;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text('Send back to "${w.steps[index - 1].title}"'),
          content: TextField(
            key: const Key('wf_sendback_note'),
            controller: note,
            autofocus: true,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(labelText: 'What needs to change?', errorText: error),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              key: const Key('wf_sendback_save'),
              onPressed: () {
                final err = eco.sendBackWorkflowStep(w.id, index, note.text);
                if (err != null) {
                  set(() => error = err);
                  return;
                }
                Navigator.pop(ctx);
              },
              child: const Text('Send back'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _check(BuildContext context, EcosystemProvider eco, Workflow w, int index) async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Check "${w.steps[index].title}"'),
        content: TextField(
          key: const Key('wf_check_note'),
          controller: note,
          decoration: const InputDecoration(labelText: 'Note (optional)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(key: const Key('wf_check_save'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Checked')),
        ],
      ),
    );
    if (ok != true) return;
    final err = eco.checkWorkflowStep(w.id, index, comment: note.text);
    if (err != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  Widget _person(EcosystemProvider eco, String id, bool done, bool isMe, {WorkflowStep? step}) {
    final e = eco.allEmployees.where((x) => x.id == id).firstOrNull;
    final name = e?.name.split(' ').first ?? id;
    final target = step?.targetAt(id);
    final isLate = step?.isPersonLate(id) ?? false;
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
            style: GoogleFonts.outfit(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          if (target != null && !done)
            Text(
              ' · 🎯 ${target.day}/${target.month} ${_hm(target)}',
              style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: isLate ? const Color(0xFFDC2626) : const Color(0xFF0369A1)),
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

/// One person's comment on a step, with a button to see their photo.
class _StepComment extends StatelessWidget {
  final String workflowId;
  final int step;
  final String empId;
  final bool isMe;
  const _StepComment({required this.workflowId, required this.step, required this.empId, required this.isMe});

  @override
  Widget build(BuildContext context) {
    final eco = context.read<EcosystemProvider>();
    final s = eco.workflows.where((x) => x.id == workflowId).firstOrNull?.steps[step];
    if (s == null) return const SizedBox.shrink();
    final name = isMe ? 'You' : (eco.allEmployees.where((x) => x.id == empId).firstOrNull?.name.split(' ').first ?? empId);
    final hasPhoto = s.photoBy.contains(empId);
    return Container(
      key: Key('wf_comment_${step}_$empId'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
      decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(10)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: '$name: ', style: const TextStyle(fontWeight: FontWeight.w700)),
                TextSpan(text: s.notes[empId] ?? ''),
              ]),
              style: kitBody(12.5),
            ),
          ),
          if (hasPhoto)
            InkWell(
              key: Key('wf_photo_${step}_$empId'),
              borderRadius: BorderRadius.circular(8),
              onTap: () => showDialog<void>(
                context: context,
                builder: (_) => Dialog(
                  clipBehavior: Clip.antiAlias,
                  child: FutureBuilder<String?>(
                    future: eco.workflowPhoto(workflowId, step, empId),
                    builder: (_, snap) {
                      if (snap.connectionState != ConnectionState.done) {
                        return const SizedBox(height: 200, child: Center(child: CircularProgressIndicator()));
                      }
                      final url = snap.data;
                      if (url == null) {
                        return const Padding(padding: EdgeInsets.all(24), child: Text('Photo could not be loaded.'));
                      }
                      return ImageOptimizationService.buildImageWidget(url, fit: BoxFit.contain);
                    },
                  ),
                ),
              ),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.photo_rounded, size: 16, color: Color(0xFF2563EB)),
                  SizedBox(width: 3),
                  Text('Photo', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF2563EB))),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Mark my part done": everyone writes a comment; the step needs at least
/// one photo, so the last person must add one if nobody has.
Future<void> showMarkStepSheet(BuildContext context, Workflow w, int index) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => _MarkStepSheet(workflowId: w.id, index: index),
  );
}

class _MarkStepSheet extends StatefulWidget {
  final String workflowId;
  final int index;
  const _MarkStepSheet({required this.workflowId, required this.index});

  @override
  State<_MarkStepSheet> createState() => _MarkStepSheetState();
}

class _MarkStepSheetState extends State<_MarkStepSheet> {
  late final TextEditingController _comment;
  final _reason = TextEditingController();
  final Map<String, TextEditingController> _listed = {};
  CompressedImageResult? _photo;
  String? _error;

  @override
  void initState() {
    super.initState();
    final eco = context.read<EcosystemProvider>();
    final w = eco.workflows.where((x) => x.id == widget.workflowId).firstOrNull;
    final step = w?.steps[widget.index];
    _comment = TextEditingController(text: step?.notes[eco.currentEmployee.id] ?? '');
    if (w != null && widget.index == w.listingStepIndex) {
      for (final p in w.listingPlatformsUsed) {
        _listed[p] = TextEditingController(text: w.listingDone.containsKey(p) ? '${w.listingDone[p]}' : '');
      }
      _reason.text = w.listingReason;
    }
  }

  @override
  void dispose() {
    _comment.dispose();
    _reason.dispose();
    for (final c in _listed.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// The numbers typed (null when this is not the Listing step, or when the
  /// numbers were entered already and left as they are).
  Map<String, int>? _counts(Workflow w) {
    if (_listed.isEmpty) return null;
    final typed = {
      for (final e in _listed.entries)
        if (e.value.text.trim().isNotEmpty) e.key: int.tryParse(e.value.text.trim()) ?? -1,
    };
    if (typed.isEmpty && w.hasListingCounts) return null;
    return typed;
  }

  Widget _listingSection(Workflow w) {
    final counts = {for (final e in _listed.entries) e.key: int.tryParse(e.value.text.trim())};
    final short = [
      for (final p in w.listingPlatformsUsed)
        if ((w.listingTargets[p] ?? 0) > 0 && counts[p] != null && counts[p]! < w.listingTargets[p]!) p,
    ];
    return Column(
      key: const Key('wf_listing_counts'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        Text('LISTED TODAY ON EACH PLATFORM (REQUIRED)',
            style: GoogleFonts.outfit(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: AppColors.textMuted)),
        if (w.hasListingCounts)
          Text('Entered by ${w.listingByName}. Change a number only to correct it.', style: kitBody(11.5)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final p in w.listingPlatformsUsed)
              SizedBox(
                width: 140,
                child: TextField(
                  key: Key('wf_listed_$p'),
                  controller: _listed[p],
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                  onChanged: (_) => setState(() => _error = null),
                  decoration: InputDecoration(
                    labelText: p,
                    helperText: (w.listingTargets[p] ?? 0) > 0 ? 'Target ${w.listingTargets[p]}' : null,
                    isDense: true,
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
          ],
        ),
        if (short.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('Short of the target on ${short.join(', ')}: why?',
              style: kitTitle(13).copyWith(color: const Color(0xFFB45309))),
          const SizedBox(height: 6),
          TextField(
            key: const Key('wf_listing_reason'),
            controller: _reason,
            minLines: 2,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() => _error = null),
            decoration: InputDecoration(
              hintText: 'e.g. Photos for 3 products came late',
              filled: true,
              fillColor: const Color(0xFFFFFBEB),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            ),
          ),
          Text('The OTM and the CEO see the numbers and the reason.', style: kitBody(11)),
        ],
      ],
    );
  }

  Future<void> _pick(ImageSource src) async {
    final res = await ImageOptimizationService.pickAndCompressImage(source: src);
    if (!mounted || res == null) return;
    setState(() {
      _photo = res;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final w = eco.workflows.where((x) => x.id == widget.workflowId).firstOrNull;
    if (w == null) return const SizedBox.shrink();
    final step = w.steps[widget.index];
    final me = eco.currentEmployee.id;
    final othersDone = step.assignees.where((x) => x != me).every(step.doneBy.containsKey);
    final approval = step.isApproval;
    final photoNeeded = step.needsPhoto && othersDone && !step.hasPhoto;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: const Color(0xFFE2E8F0), borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 14),
            Text('Step ${widget.index + 1} · ${step.title}', style: kitTitle(17)),
            const SizedBox(height: 4),
            Text(w.title, style: kitBody(12.5)),
            const SizedBox(height: 16),
            Text(approval ? 'APPROVAL NOTE (REQUIRED)' : 'YOUR COMMENT (REQUIRED)',
                style: GoogleFonts.outfit(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: AppColors.textMuted)),
            const SizedBox(height: 6),
            TextField(
              key: const Key('wf_comment_field'),
              controller: _comment,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: approval ? 'e.g. Approved, looks good' : 'What did you do in this step?',
                filled: true,
                fillColor: const Color(0xFFF8FAFC),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
            if (_listed.isNotEmpty) _listingSection(w),
            if (!approval) ...[
            const SizedBox(height: 16),
            Text(photoNeeded
                ? 'PHOTO (REQUIRED: NOBODY HAS ADDED ONE YET)'
                : (step.needsPhoto ? 'PHOTO (AT LEAST ONE PERSON ADDS ONE)' : 'PHOTO (OPTIONAL)'),
                style: GoogleFonts.outfit(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                    color: photoNeeded ? const Color(0xFFB45309) : AppColors.textMuted)),
            const SizedBox(height: 6),
            if (_photo == null)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('wf_take_photo'),
                      onPressed: () => _pick(ImageSource.camera),
                      icon: const Icon(Icons.camera_alt_outlined, size: 18),
                      label: const Text('Take photo'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('wf_choose_photo'),
                      onPressed: () => _pick(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined, size: 18),
                      label: const Text('Choose image'),
                    ),
                  ),
                ],
              )
            else
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(_photo!.bytes, width: 56, height: 56, fit: BoxFit.cover),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text('Photo added', style: kitBody(13))),
                  TextButton(onPressed: () => setState(() => _photo = null), child: const Text('Remove')),
                ],
              ),
            if (step.hasPhoto && !photoNeeded)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('A photo is already added for this step. Yours is optional.', style: kitBody(11.5)),
              ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!, style: const TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.w600)),
              ),
            const SizedBox(height: 18),
            FilledButton.icon(
              key: const Key('wf_save_done'),
              onPressed: () {
                final err = eco.markWorkflowStep(w.id, widget.index,
                    comment: _comment.text,
                    photoDataUrl: _photo?.dataUrl,
                    listingCounts: _counts(w),
                    listingReason: _reason.text);
                if (err != null) {
                  setState(() => _error = err);
                  return;
                }
                Navigator.pop(context);
              },
              icon: Icon(approval ? Icons.verified_rounded : Icons.check_rounded),
              label: Text(approval ? 'Approve' : 'Mark my part done'),
            ),
          ],
        ),
      ),
    );
  }
}

/// A listing's targets and the numbers listed (with the reason when a
/// platform was short), for everyone on it, the OTM and the CEO.
class _ListingResult extends StatelessWidget {
  final Workflow w;
  const _ListingResult(this.w);

  @override
  Widget build(BuildContext context) {
    final short = w.hasListingCounts ? w.listingShort : const <String>[];
    final color = !w.hasListingCounts
        ? AppColors.textMuted
        : (short.isEmpty ? const Color(0xFF059669) : const Color(0xFFB45309));
    return Container(
      key: const Key('wf_listing_result'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.07),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            w.hasListingCounts
                ? 'Listed${w.listingAt == null ? '' : ' on ${_d(w.listingAt!)}'} by ${w.listingByName}'
                : 'Listing targets (numbers entered at the Listing step)',
            style: kitTitle(13).copyWith(color: color),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final p in w.listingPlatformsUsed)
                KitPill(
                  w.hasListingCounts
                      ? '$p ${w.listingDone[p] ?? 0}${(w.listingTargets[p] ?? 0) > 0 ? '/${w.listingTargets[p]}' : ''}'
                      : '$p · target ${w.listingTargets[p] ?? '–'}',
                  short.contains(p) ? const Color(0xFFDC2626) : (w.hasListingCounts ? const Color(0xFF059669) : AppColors.primary),
                ),
            ],
          ),
          if (short.isNotEmpty && w.listingReason.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Reason: ${w.listingReason}',
                key: const Key('wf_listing_reason_text'), style: kitBody(12.5).copyWith(color: AppColors.textDark)),
          ],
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
    final me = eco.currentEmployee.id;
    // Only the steps that are yours to do now: the connected to-do is going
    // and has reached your step. One not started yet, or still on someone
    // else's step before yours, stays off your list until it reaches you.
    final actions = eco.myWorkflowActions;
    if (actions.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('CONNECTED TO-DOS', style: GoogleFonts.outfit(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: AppColors.primary)),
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
                            Text('Created ${TaskItem.dayLabel(w.createdAt)}', style: kitBody(11.5)),
                          ],
                        ),
                      ),
                      if (w.isOverdue())
                        KitPill('Overdue', const Color(0xFFDC2626), key: Key('connected_overdue_${w.id}'))
                      else if (w.missingTargets(me).contains(i))
                        KitPill('Set target date', const Color(0xFFB45309), key: Key('connected_target_${w.id}'))
                      else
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

/// The signed-in person picks the date and time they will finish their part
/// of step [index] (still to come; on or before the overall due when there is one).
Future<void> pickWorkflowTarget(BuildContext context, Workflow w, int index) async {
  final eco = context.read<EcosystemProvider>();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final dueAt = w.dueAt;
  final dueDay = dueAt == null ? null : DateTime(dueAt.year, dueAt.month, dueAt.day);
  final last = (dueDay != null && !dueDay.isBefore(today)) ? dueDay : today.add(const Duration(days: 365));
  final current = w.steps[index].targetAt(eco.currentEmployee.id);
  var initial = current ?? (dueDay != null && !dueDay.isBefore(today) ? dueDay : today);
  initial = DateTime(initial.year, initial.month, initial.day);
  if (initial.isBefore(today)) initial = today;
  if (initial.isAfter(last)) initial = last;
  final day = await showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: today,
    lastDate: last,
    helpText: dueAt == null
        ? 'YOUR TARGET DATE'
        : 'YOUR TARGET DATE (BY ${EcosystemProvider.workflowWhen(dueAt, withTime: w.hasDueTime).toUpperCase()})',
  );
  if (day == null || !context.mounted) return;
  final time = await showTimePicker(
    context: context,
    helpText: 'YOUR TARGET TIME',
    initialTime: current != null
        ? TimeOfDay.fromDateTime(current)
        : (w.hasDueTime && dueDay == DateTime(day.year, day.month, day.day)
            ? TimeOfDay.fromDateTime(dueAt!)
            : const TimeOfDay(hour: 18, minute: 0)),
  );
  if (time == null || !context.mounted) return;
  final at = DateTime(day.year, day.month, day.day, time.hour, time.minute);
  final err = eco.setWorkflowTarget(w.id, index, at);
  // The alarm 5 minutes before needs exact alarms on Android 12+ (asks once).
  if (err == null) ReminderAlarmService.askForExactAlarms();
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(err ??
          'Target set: ${EcosystemProvider.workflowWhen(at)}. You will get an alarm 5 minutes before if it is not done.'),
    ),
  );
}


/// Under a step: the reason a late person gives (they are asked for it; the
/// OTM and the CEO see it), and asking the OTM to give a part to someone
/// else (the OTM accepts and picks who, or keeps the person on).
class _StepFollowUps extends StatelessWidget {
  final Workflow workflow;
  final int index;
  final String me;
  const _StepFollowUps({required this.workflow, required this.index, required this.me});

  static const _red = Color(0xFFB91C1C);

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final w = workflow;
    final step = w.steps[index];
    final lead = eco.canStartWorkflows;
    final mine = step.assignees.contains(me);
    final open = mine && !step.isComplete && !step.isDoneBy(me);
    String name(String id) => eco.allEmployees.where((e) => e.id == id).firstOrNull?.name.split(' ').first ?? id;
    final reasons = [
      for (final id in step.assignees)
        if ((step.delayReasons[id] ?? '').isNotEmpty && (lead || id == me)) id,
    ];
    final requests = [
      for (final e in step.changeRequests.entries)
        if (step.assignees.contains(e.key) && (lead || e.key == me)) e,
    ];
    final children = <Widget>[
      if (mine && step.needsDelayReason(me))
        _box(
          key: Key('wf_late_$index'),
          color: const Color(0xFFFEF2F2),
          border: const Color(0xFFFCA5A5),
          child: Row(children: [
            const Icon(Icons.timer_off_rounded, size: 16, color: _red),
            const SizedBox(width: 6),
            Expanded(
              child: Text('You are past your target. Write the actual reason for the delay.',
                  style: kitBody(12).copyWith(color: _red, fontWeight: FontWeight.w700)),
            ),
            TextButton(
              key: Key('wf_delay_reason_$index'),
              onPressed: () => askDelayReason(context, w, index),
              child: const Text('Give reason'),
            ),
          ]),
        ),
      for (final id in reasons)
        _box(
          key: Key('wf_delay_${index}_$id'),
          color: const Color(0xFFFFF7ED),
          border: const Color(0xFFFDBA74),
          child: Text('⏰ ${id == me ? 'Your' : '${name(id)}\'s'} delay reason: ${step.delayReasons[id]}',
              style: kitBody(12).copyWith(color: const Color(0xFF9A3412), fontWeight: FontWeight.w600)),
        ),
      for (final e in requests)
        _box(
          key: Key('wf_change_${index}_${e.key}'),
          color: const Color(0xFFF5F3FF),
          border: const Color(0xFFC4B5FD),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              e.key == me
                  ? '🔁 You asked the OTM to give your part to someone else: ${e.value} · Waiting for the answer.'
                  : '🔁 ${name(e.key)} asks to give their part to someone else: ${e.value}',
              style: kitBody(12).copyWith(color: const Color(0xFF5B21B6), fontWeight: FontWeight.w600),
            ),
            if (lead)
              Wrap(spacing: 8, children: [
                TextButton(
                  key: Key('wf_change_accept_${index}_${e.key}'),
                  onPressed: () => _accept(context, eco, e.key),
                  child: const Text('Accept and pick who'),
                ),
                TextButton(
                  key: Key('wf_change_keep_${index}_${e.key}'),
                  onPressed: () => _show(context, eco.answerWorkflowChange(w.id, index, e.key), 'Kept on the step.'),
                  child: const Text('Keep them on'),
                ),
              ]),
          ]),
        ),
      if (open && !step.changeRequests.containsKey(me))
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: Key('wf_change_ask_$index'),
            style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
            onPressed: () => _ask(context, eco),
            icon: const Icon(Icons.swap_horiz_rounded, size: 16),
            label: const Text('Ask the OTM to give this to someone else'),
          ),
        ),
    ];
    if (children.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }

  Widget _box({required Key key, required Color color, required Color border, required Widget child}) => Container(
        key: key,
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
        decoration: BoxDecoration(
            color: color, borderRadius: BorderRadius.circular(10), border: Border.all(color: border)),
        child: child,
      );

  static void _show(BuildContext context, String? err, String ok) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err ?? ok)));
  }

  Future<void> _ask(BuildContext context, EcosystemProvider eco) async {
    final why = await _reasonDialog(context,
        title: 'Give this to someone else?',
        hint: 'Why you cannot do it (the OTM reads this)',
        action: 'Send request',
        fieldKey: const Key('wf_change_reason'));
    if (why == null || !context.mounted) return;
    _show(context, eco.requestWorkflowChange(workflow.id, index, why), 'Request sent to the OTM.');
  }

  Future<void> _accept(BuildContext context, EcosystemProvider eco, String empId) async {
    final step = workflow.steps[index];
    final team = eco.konar.onlineTeamIds;
    final people = eco.allEmployees
        .where((e) => team.contains(e.id) && e.id != empId && !step.assignees.contains(e.id))
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final pick = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Who does it instead?'),
        children: [
          if (people.isEmpty)
            const Padding(padding: EdgeInsets.all(16), child: Text('No one else on the online team.')),
          for (final e in people)
            SimpleDialogOption(
              key: Key('wf_change_pick_${e.id}'),
              onPressed: () => Navigator.pop(ctx, e.id),
              child: Text('${e.name} · ${e.role}'),
            ),
        ],
      ),
    );
    if (pick == null || !context.mounted) return;
    _show(context, eco.answerWorkflowChange(workflow.id, index, empId, replacementId: pick),
        'Changed. Both of them have been told.');
  }
}

/// Asks the signed-in person why their part is late, and saves it (the OTM
/// is told).
Future<void> askDelayReason(BuildContext context, Workflow w, int index) async {
  final eco = context.read<EcosystemProvider>();
  final why = await _reasonDialog(context,
      title: 'Why is it late?',
      hint: 'The actual reason for the delay (the OTM and the CEO see this)',
      action: 'Save reason',
      fieldKey: const Key('wf_delay_text'));
  if (why == null || !context.mounted) return;
  final err = eco.setWorkflowDelayReason(w.id, index, why);
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err ?? 'Reason saved. The OTM has been told.')));
}

Future<String?> _reasonDialog(BuildContext context,
    {required String title, required String hint, required String action, required Key fieldKey}) {
  final ctrl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        key: fieldKey,
        controller: ctrl,
        autofocus: true,
        minLines: 2,
        maxLines: 4,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: hint),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(
          key: const Key('wf_reason_save'),
          onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
          child: Text(action),
        ),
      ],
    ),
  );
}
