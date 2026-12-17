import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../providers/konar_store.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/person_avatar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/konar_models.dart';
import '../../providers/ecosystem_provider.dart';
import '../workflows/workflow_screens.dart';
import 'online_team_hub.dart';
import '../media/creative_media_review_board_screen.dart';
import '../shell/role_hub_widgets.dart';

// ===========================================================================
// Asset Master stock (the Media Review library, counted against the minimum)
// ===========================================================================
class AssetMasterScreen extends StatefulWidget {
  const AssetMasterScreen({super.key});

  @override
  State<AssetMasterScreen> createState() => _AssetMasterScreenState();
}

class _AssetMasterScreenState extends State<AssetMasterScreen> {
  int _tab = 0; // ready, published

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final k = eco.konar;
    final shown = _tab == 0 ? k.readyAssets : k.publishedAssets;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Asset Master', subtitle: 'CEO-approved assets vs the Konar minimum'),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('asset_add'),
        onPressed: () => openHubScreen(context, const CreativeMediaReviewBoardScreen()),
        icon: const Icon(Icons.video_collection_rounded),
        label: const Text('Media Review'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          Text(
            'Counted from Media Review: an asset approved by the CEO is ready stock until it is published. '
            'Upload new assets in Media Review.',
            style: kitBody(12.5),
          ),
          const SizedBox(height: 10),
          for (final t in KonarSettings.defaultMinimums.keys)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: KitCard(
                key: Key('stock_$t'),
                padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(KonarAsset.types[t]!, style: kitTitle(14.5)),
                          const SizedBox(height: 4),
                          KitBar(
                            progress: k.settings.minimum(t) == 0 ? 1 : (k.readyCount(t) / k.settings.minimum(t)).clamp(0, 1).toDouble(),
                            color: k.readyCount(t) < k.settings.minimum(t) ? const Color(0xFFDC2626) : const Color(0xFF059669),
                            height: 6,
                          ),
                          const SizedBox(height: 4),
                          Text('${k.readyCount(t)} ready · minimum ${k.settings.minimum(t)}', style: kitBody(12)),
                        ],
                      ),
                    ),
                    if (k.readyCount(t) < k.settings.minimum(t) && eco.canStartWorkflows && refillTemplateFor(t) != null)
                      TextButton(
                        key: Key('stock_refill_$t'),
                        onPressed: () => startWorkflowFlow(context, templateKey: refillTemplateFor(t)),
                        child: const Text('Start one'),
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 6),
          KitSegmented(
            options: [
              (Icons.inventory_2_rounded, 'Ready (${k.readyAssets.length})'),
              (Icons.public_rounded, 'Published (${k.publishedAssets.length})'),
            ],
            selected: _tab,
            onSelected: (i) => setState(() => _tab = i),
          ),
          const SizedBox(height: 10),
          if (shown.isEmpty)
            const KitEmptyState(
              icon: Icons.inventory_2_rounded,
              title: 'Nothing here',
              message: 'Approved assets from Media Review (and finished content workflows) show here.',
            ),
          for (final a in shown)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: KitCard(
                key: Key('asset_${a.id}'),
                padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(a.title, style: kitTitle(14)),
                          Text('${a.category} · by ${a.creatorName.split(' ').first} · ${konarWhen(a.updatedAt)}',
                              style: kitBody(12)),
                        ],
                      ),
                    ),
                    if (a.isApprovedByCeo)
                      TextButton(
                        key: Key('asset_publish_${a.id}'),
                        onPressed: () {
                          final err = k.publishAsset(a.id);
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err ?? 'Marked published.')));
                        },
                        child: const Text('Published'),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ===========================================================================
// Recurring duties on the clock
// ===========================================================================
class DutiesScreen extends StatelessWidget {
  const DutiesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final k = eco.konar;
    final me = eco.currentEmployee.id;
    final today = DateTime.now();
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Duties', subtitle: 'Konar duties on the clock, with photo proof'),
      floatingActionButton: k.canManage
          ? FloatingActionButton.extended(
              key: const Key('duty_add'),
              onPressed: () => showDutyEditor(context),
              icon: const Icon(Icons.add_alarm_rounded),
              label: const Text('Add duty'),
            )
          : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          Text(
            'Each duty appears on its owner\'s to-do list at its time on the days it is due. '
            'A missed one shows in the 9 PM report.',
            style: kitBody(12.5),
          ),
          const SizedBox(height: 10),
          if (k.canManage && k.duties.isEmpty)
            FilledButton.icon(
              key: const Key('duty_seed'),
              onPressed: () {
                final n = k.addKonarDuties();
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$n Konar duties added.')));
              },
              icon: const Icon(Icons.auto_awesome_rounded),
              label: const Text('Add the Konar book duties'),
            ),
          if (k.duties.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: KitEmptyState(icon: Icons.alarm_rounded, title: 'No duties yet', message: 'The OTM or the CEO sets them.'),
            ),
          for (final d in k.duties)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Opacity(
                opacity: d.active ? 1 : 0.55,
                child: KitCard(
                  key: Key('duty_${d.id}'),
                  onTap: k.canManage ? () => showDutyEditor(context, duty: d) : null,
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(child: Text(d.name, style: kitTitle(14.5))),
                        if (d.ownerIds.contains(me) && d.isDueOn(today)) const KitPill('Yours today', Color(0xFFD97706)),
                      ]),
                      Text('${d.repeatLabel} · ${d.times.join(', ')}${d.needsProof ? ' · 📷 photo' : ''}${d.active ? '' : ' · paused'}',
                          style: kitBody(12)),
                      if (d.note.isNotEmpty) Text(d.note, style: kitBody(12.5)),
                      const SizedBox(height: 6),
                      Wrap(spacing: 6, runSpacing: 4, children: [
                        for (final id in d.ownerIds)
                          Chip(
                            visualDensity: VisualDensity.compact,
                            avatar: PersonAvatar(empId: id, size: 20),
                            label: Text(eco.allEmployees.where((e) => e.id == id).firstOrNull?.name.split(' ').first ?? id,
                                style: const TextStyle(fontSize: 13)),
                          ),
                      ]),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Future<void> showDutyEditor(BuildContext context, {RecurringDuty? duty}) {
  final eco = context.read<EcosystemProvider>();
  final name = TextEditingController(text: duty?.name ?? '');
  final note = TextEditingController(text: duty?.note ?? '');
  final owners = <String>{...?duty?.ownerIds};
  final times = <String>[...?duty?.times];
  var every = duty?.everyDays ?? 1;
  var proof = duty?.needsProof ?? true;
  var active = duty?.active ?? true;
  String? error;
  String fmt(TimeOfDay t) =>
      '${(t.hourOfPeriod == 0 ? 12 : t.hourOfPeriod).toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')} ${t.period == DayPeriod.am ? 'AM' : 'PM'}';
  final people = eco.allEmployees.where((e) => !e.isCeo).toList()..sort((a, b) => a.name.compareTo(b.name));
  return showModalBottomSheet<void>(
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
              Text(duty == null ? 'New duty' : 'Edit duty', style: kitTitle(18)),
              const SizedBox(height: 10),
              TextField(key: const Key('duty_name'), controller: name, decoration: const InputDecoration(labelText: 'Duty', border: OutlineInputBorder())),
              const SizedBox(height: 8),
              TextField(controller: note, decoration: const InputDecoration(labelText: 'How (optional)', border: OutlineInputBorder())),
              const SizedBox(height: 10),
              Text('Repeats', style: kitTitle(13)),
              Wrap(spacing: 6, children: [
                for (final e in const {1: 'Every day', 3: 'Every 3 days', 7: 'Every week', 14: 'Every 2 weeks', 30: 'Every 30 days'}.entries)
                  ChoiceChip(
                      key: Key('duty_every_${e.key}'),
                      label: Text(e.value),
                      selected: every == e.key,
                      onSelected: (_) => set(() => every = e.key)),
              ]),
              const SizedBox(height: 8),
              Text('Times', style: kitTitle(13)),
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final t in times) InputChip(label: Text(t), onDeleted: () => set(() => times.remove(t))),
                ActionChip(
                  key: const Key('duty_add_time'),
                  avatar: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Add time'),
                  onPressed: () async {
                    final t = await showTimePicker(context: ctx, initialTime: const TimeOfDay(hour: 10, minute: 30));
                    if (t != null) set(() => times.add(fmt(t)));
                  },
                ),
              ]),
              const SizedBox(height: 8),
              Text('Who', style: kitTitle(13)),
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final e in people)
                  FilterChip(
                    key: Key('duty_owner_${e.id}'),
                    label: Text('${e.name.split(' ').first} · ${EcosystemProvider.workflowRoleOf(e)}', style: const TextStyle(fontSize: 13)),
                    selected: owners.contains(e.id),
                    onSelected: (on) => set(() => on ? owners.add(e.id) : owners.remove(e.id)),
                  ),
              ]),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: proof,
                onChanged: (v) => set(() => proof = v),
                title: const Text('Photo needed as proof'),
              ),
              if (duty != null && !KonarStore.isScoreDuty(duty.id))
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: active,
                  onChanged: (v) => set(() => active = v),
                  title: const Text('Active'),
                ),
              if (error != null) Text(error!, style: const TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              Row(children: [
                if (duty != null && !KonarStore.isScoreDuty(duty.id))
                  TextButton(
                    onPressed: () {
                      eco.konar.deleteDuty(duty.id);
                      Navigator.pop(ctx);
                    },
                    child: const Text('Delete', style: TextStyle(color: Color(0xFFDC2626))),
                  ),
                const Spacer(),
                FilledButton(
                  key: const Key('duty_save'),
                  onPressed: () {
                    final err = eco.konar.saveDuty(
                      id: duty?.id,
                      name: name.text,
                      note: note.text,
                      ownerIds: owners.toList(),
                      times: times,
                      everyDays: every,
                      needsProof: proof,
                      active: active,
                    );
                    if (err != null) {
                      set(() => error = err);
                      return;
                    }
                    Navigator.pop(ctx);
                  },
                  child: const Text('Save duty'),
                ),
              ]),
            ],
          ),
        ),
      ),
    ),
  );
}
