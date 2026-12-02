import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/person_avatar.dart';
import '../../core/widgets/pillar_kit.dart';
import 'package:image_picker/image_picker.dart';
import '../../services/image_optimization_service.dart';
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

/// A step while it is being planned or edited.
class _Draft {
  String title;
  List<String> items;
  final Set<String> picked;

  /// Konar roles shown for picking; null = everyone.
  List<String>? roles;
  bool showAll;

  /// Ticks already given (kept when a running workflow is edited).
  final Map<String, String> doneBy;
  final Map<String, String> notes;
  final List<String> photoBy;

  /// A finished step of a running workflow: shown, not editable.
  final bool locked;

  _Draft({
    required this.title,
    required this.items,
    Set<String>? picked,
    this.roles,
    this.showAll = false,
    Map<String, String>? doneBy,
    Map<String, String>? notes,
    List<String>? photoBy,
    this.locked = false,
  })  : picked = picked ?? <String>{},
        doneBy = doneBy ?? <String, String>{},
        notes = notes ?? <String, String>{},
        photoBy = photoBy ?? <String>[];

  WorkflowStep toStep() => WorkflowStep(
        title: title,
        items: items,
        assignees: picked.toList(),
        doneBy: {
          for (final e in doneBy.entries)
            if (picked.contains(e.key)) e.key: e.value,
        },
        notes: {
          for (final e in notes.entries)
            if (picked.contains(e.key)) e.key: e.value,
        },
        photoBy: photoBy.where(picked.contains).toList(),
      );
}

/// Rename a step and edit its checklist (one item per line).
Future<bool> _editDraft(BuildContext context, _Draft d, {required bool isNew}) async {
  final title = TextEditingController(text: d.title);
  final items = TextEditingController(text: d.items.join('\n'));
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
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
            minLines: 3,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Checklist (one per line, optional)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 14),
          FilledButton(
            key: const Key('wf_step_save'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save step'),
          ),
        ],
      ),
    ),
  );
  if (ok == true && title.text.trim().isNotEmpty) {
    d.title = title.text.trim();
    d.items = items.text.split('\n').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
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
        ? (eco.allEmployees.where((e) => !e.isCeo).toList()..sort((a, b) => a.name.compareTo(b.name)))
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
                            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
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
                        const PopupMenuItem(value: 'edit', child: Text('Rename / edit checklist')),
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
              if (!d.locked) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        d.roles == null
                            ? 'Anyone can be picked'
                            : (d.showAll ? 'Showing everyone' : 'Roles: ${d.roles!.join(', ')}'),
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
  DateTime? _due;
  late final List<_Draft> _drafts;
  String? _error;

  WorkflowTemplate get _t => WorkflowTemplate.byKey(widget.templateKey)!;

  @override
  void initState() {
    super.initState();
    _drafts = [
      for (final s in _t.steps) _Draft(title: s.title, items: List.of(s.items), roles: s.roles),
    ];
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
      steps: [for (final d in _drafts) d.toStep()],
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
      appBar: MnAppBar(title: '${t.emoji} ${t.name}', subtitle: '${_drafts.length} connected steps'),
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
          const KitSectionHeader('Steps and people',
              subtitle: 'Use ⋮ to rename, add a step after, or remove. Pick anyone with "Show everyone".'),
          const SizedBox(height: 8),
          _StepsEditor(drafts: _drafts, onChanged: () => setState(() => _error = null)),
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
        _Draft(
          title: w.steps[i].title,
          items: List.of(w.steps[i].items),
          picked: w.steps[i].assignees.toSet(),
          roles: rolesFor(w.steps[i].title),
          doneBy: Map.of(w.steps[i].doneBy),
          notes: Map.of(w.steps[i].notes),
          photoBy: List.of(w.steps[i].photoBy),
          locked: i < w.stepsDone,
        ),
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
                if (eco.canStartWorkflows && !w.isComplete) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      key: const Key('wf_edit_steps'),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => WorkflowEditScreen(workflowId: w.id)),
                      ),
                      icon: const Icon(Icons.edit_road_rounded, size: 18),
                      label: const Text('Edit steps'),
                    ),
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
                      // What each person wrote, with their photo.
                      for (final id in step.assignees)
                        if ((step.notes[id] ?? '').isNotEmpty || step.photoBy.contains(id))
                          _StepComment(workflowId: w.id, step: index, empId: id, isMe: id == me),
                      if (!locked && step.doneCount > 0 && !step.hasPhoto)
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
                        if (!iDid)
                          FilledButton.icon(
                            key: Key('wf_done_$index'),
                            onPressed: () => showMarkStepSheet(context, w, index),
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
                                  step.everyoneDone
                                      ? 'Everyone is done. A photo is still needed.'
                                      : 'Your part is done. Waiting for ${step.assignees.length - step.doneCount} more.',
                                  style: kitBody(12.5),
                                ),
                              ),
                              if (step.everyoneDone && !step.hasPhoto)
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
                  Text('Photo', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF2563EB))),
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
  CompressedImageResult? _photo;
  String? _error;

  @override
  void initState() {
    super.initState();
    final eco = context.read<EcosystemProvider>();
    final step = eco.workflows.where((x) => x.id == widget.workflowId).firstOrNull?.steps[widget.index];
    _comment = TextEditingController(text: step?.notes[eco.currentEmployee.id] ?? '');
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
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
    final photoNeeded = othersDone && !step.hasPhoto;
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
            Text('YOUR COMMENT (REQUIRED)',
                style: GoogleFonts.outfit(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: AppColors.textMuted)),
            const SizedBox(height: 6),
            TextField(
              key: const Key('wf_comment_field'),
              controller: _comment,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: 'What did you do in this step?',
                filled: true,
                fillColor: const Color(0xFFF8FAFC),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
            const SizedBox(height: 16),
            Text(photoNeeded ? 'PHOTO (REQUIRED: NOBODY HAS ADDED ONE YET)' : 'PHOTO (AT LEAST ONE PERSON ADDS ONE)',
                style: GoogleFonts.outfit(
                    fontSize: 11,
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
                    comment: _comment.text, photoDataUrl: _photo?.dataUrl);
                if (err != null) {
                  setState(() => _error = err);
                  return;
                }
                Navigator.pop(context);
              },
              icon: const Icon(Icons.check_rounded),
              label: const Text('Mark my part done'),
            ),
          ],
        ),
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
