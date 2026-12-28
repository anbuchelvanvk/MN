import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/konar_models.dart';
import '../../providers/ecosystem_provider.dart';
import 'online_team_hub.dart';

String _left(Duration d) {
  if (d.isNegative) {
    final late = -d;
    return 'Late by ${late.inHours}h ${late.inMinutes % 60}m';
  }
  return '${d.inHours}h ${d.inMinutes % 60}m left';
}

// ===========================================================================
// Design desk (24-hour promise)
// ===========================================================================
class DesignDeskScreen extends StatefulWidget {
  const DesignDeskScreen({super.key});

  @override
  State<DesignDeskScreen> createState() => _DesignDeskScreenState();
}

class _DesignDeskScreenState extends State<DesignDeskScreen> {
  int _tab = 0; // open, delivered, mine

  void _msg(String? err, String ok) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err ?? ok)));

  Future<void> _request(EcosystemProvider eco) async {
    final req = TextEditingController();
    final customer = TextEditingController();
    String? error;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Design request', style: kitTitle(18)),
              const SizedBox(height: 4),
              Text('A designer delivers within 24 hours.', style: kitBody(12.5)),
              const SizedBox(height: 10),
              TextField(
                key: const Key('design_req'),
                controller: req,
                minLines: 3,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: 'What is needed (size, text, product, colours)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                  controller: customer,
                  decoration: const InputDecoration(labelText: 'For customer (optional)', border: OutlineInputBorder())),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(error!, style: const TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.w600)),
                ),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('design_send'),
                onPressed: () {
                  final err = eco.konar.requestDesign(requirement: req.text, customerName: customer.text);
                  if (err != null) {
                    set(() => error = err);
                    return;
                  }
                  Navigator.pop(ctx);
                },
                child: const Text('Send to the designers'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _deliver(EcosystemProvider eco, DesignRequest d) async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Deliver the design'),
        content: TextField(
          key: const Key('design_note'),
          controller: note,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Link or where it was shared (design group)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(key: const Key('design_deliver_save'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Delivered')),
        ],
      ),
    );
    if (ok == true) _msg(eco.konar.deliverDesign(d.id, note.text), 'Delivered. The requester is asked to rate it.');
  }

  Future<void> _rate(EcosystemProvider eco, DesignRequest d) async {
    var team = 5;
    var customer = 0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          Widget stars(String label, int value, ValueChanged<int> on, {bool optional = false}) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: kitTitle(13)),
                  Row(children: [
                    for (var i = 1; i <= 5; i++)
                      IconButton(
                        key: Key('design_star_${label.split(' ').first}_$i'),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => set(() => on(i)),
                        icon: Icon(i <= value ? Icons.star_rounded : Icons.star_border_rounded, color: const Color(0xFFF59E0B)),
                      ),
                    if (optional && value > 0)
                      TextButton(onPressed: () => set(() => on(0)), child: const Text('Clear')),
                  ]),
                ],
              );
          return AlertDialog(
            title: const Text('Rate the design'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              stars('Team rating', team, (v) => team = v),
              stars('Customer rating (if asked)', customer, (v) => customer = v, optional: true),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Later')),
              FilledButton(key: const Key('design_rate_save'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Save rating')),
            ],
          );
        },
      ),
    );
    if (ok == true) _msg(eco.konar.rateDesign(d.id, team: team, customer: customer), 'Thanks for rating.');
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final k = eco.konar;
    final me = eco.currentEmployee.id;
    final list = switch (_tab) {
      0 => k.designs.where((d) => !d.isDelivered).toList(),
      1 => k.designs.where((d) => d.isDelivered).toList(),
      _ => k.designs.where((d) => d.requesterId == me).toList(),
    };
    final delivered = k.designs.where((d) => d.isDelivered).toList();
    final onTime = delivered.where((d) => d.onTime).length;
    final rated = delivered.where((d) => d.isRated).toList();
    final avgRating = rated.isEmpty ? 0.0 : rated.fold<int>(0, (s, d) => s + d.teamRating) / rated.length;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Design Desk', subtitle: 'A design within 24 hours, rated by the team'),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('design_new'),
        onPressed: () => _request(eco),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Request'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          KitMiniStatRow([
            KitMiniStat(label: 'Open', value: '${k.designs.where((d) => !d.isDelivered).length}', color: const Color(0xFF7C3AED)),
            KitMiniStat(
                label: 'On time',
                value: delivered.isEmpty ? '—' : '${(onTime * 100 / delivered.length).round()}%',
                color: const Color(0xFF059669)),
            KitMiniStat(label: 'Rating', value: rated.isEmpty ? '—' : avgRating.toStringAsFixed(1), color: const Color(0xFFF59E0B)),
          ]),
          const SizedBox(height: 12),
          if (k.myUnratedDesign != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: KitCard(
                key: const Key('design_rate_banner'),
                onTap: () => _rate(eco, k.myUnratedDesign!),
                borderColor: const Color(0xFFF59E0B),
                padding: const EdgeInsets.all(14),
                child: Text('⭐ Rate your last design to send a new request.', style: kitTitle(14)),
              ),
            ),
          KitSegmented(
            options: const [
              (Icons.hourglass_top_rounded, 'Open'),
              (Icons.check_circle_rounded, 'Delivered'),
              (Icons.person_rounded, 'Mine'),
            ],
            selected: _tab,
            onSelected: (i) => setState(() => _tab = i),
          ),
          const SizedBox(height: 10),
          if (list.isEmpty)
            const KitEmptyState(icon: Icons.brush_rounded, title: 'Nothing here', message: 'Tap "Request" for a new design.'),
          for (final d in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: KitCard(
                key: Key('design_${d.id}'),
                borderColor: d.isLate() ? const Color(0xFFDC2626) : null,
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(child: Text(d.requirement, maxLines: 3, overflow: TextOverflow.ellipsis, style: kitTitle(14))),
                      KitPill(
                        d.isDelivered ? (d.onTime ? 'On time' : 'Late') : _left(d.timeLeft()),
                        d.isDelivered
                            ? (d.onTime ? const Color(0xFF059669) : const Color(0xFFDC2626))
                            : (d.isLate() ? const Color(0xFFDC2626) : const Color(0xFF7C3AED)),
                      ),
                    ]),
                    const SizedBox(height: 4),
                    Text(
                      [
                        'From ${d.requesterName.split(' ').first} (${d.team})',
                        konarWhen(d.receivedAt),
                        if (d.customerName.isNotEmpty) 'for ${d.customerName}',
                        if (d.designerName.isNotEmpty) 'designer ${d.designerName.split(' ').first}',
                      ].join(' · '),
                      style: kitBody(12),
                    ),
                    if (d.isDelivered) ...[
                      Text('Delivered ${konarWhen(d.deliveredAt!)} (${d.hoursTaken!.toStringAsFixed(1)} h): ${d.deliveryNote}',
                          style: kitBody(12.5)),
                      Text(d.isRated ? 'Team ${'★' * d.teamRating}${d.customerRating > 0 ? ' · customer ${'★' * d.customerRating}' : ''}' : 'Not rated yet',
                          style: GoogleFonts.outfit(fontSize: 12.5, color: const Color(0xFFB45309), fontWeight: FontWeight.w600)),
                    ],
                    Wrap(spacing: 8, children: [
                      if (!d.isDelivered && d.designerId.isEmpty && k.isDesigner)
                        TextButton(
                          key: Key('design_take_${d.id}'),
                          onPressed: () => _msg(k.takeDesign(d.id), 'It is yours. 24 hours from the request.'),
                          child: const Text('I\'ll take it'),
                        ),
                      if (!d.isDelivered && k.canManage && d.designerId.isEmpty)
                        PopupMenuButton<String>(
                          key: Key('design_assign_${d.id}'),
                          tooltip: 'Give to a designer',
                          onSelected: (id) => _msg(k.takeDesign(d.id, designerId: id), 'Assigned.'),
                          itemBuilder: (_) => [for (final e in k.designers) PopupMenuItem(value: e.id, child: Text(e.name))],
                          child: const Padding(padding: EdgeInsets.all(8), child: Text('Assign')),
                        ),
                      if (!d.isDelivered && (d.designerId == me || (d.designerId.isEmpty && k.isDesigner) || k.canManage))
                        TextButton(
                          key: Key('design_deliver_${d.id}'),
                          onPressed: () => _deliver(eco, d),
                          child: const Text('Deliver'),
                        ),
                      if (d.awaitingRating && d.requesterId == me)
                        TextButton(key: Key('design_rate_${d.id}'), onPressed: () => _rate(eco, d), child: const Text('Rate')),
                    ]),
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
// AC weekly report
// ===========================================================================
class AcReportScreen extends StatefulWidget {
  const AcReportScreen({super.key});

  @override
  State<AcReportScreen> createState() => _AcReportScreenState();
}

class _AcReportScreenState extends State<AcReportScreen> {
  late String _week = konarWeekKey(DateTime.now());
  final Map<String, List<TextEditingController>> _c = {};
  final _note = TextEditingController();
  String? _loadedFor;

  void _load(EcosystemProvider eco) {
    if (_loadedFor == _week) return;
    _loadedFor = _week;
    final r = eco.konar.reportForWeek(_week);
    for (final ch in AcChannelRow.channels) {
      final row = r?.rows.where((x) => x.channel == ch).firstOrNull;
      final vals = row == null ? ['', '', '', ''] : ['${row.allocated}', '${row.used}', '${row.leads}', '${row.conversions}'];
      final list = _c.putIfAbsent(ch, () => List.generate(4, (_) => TextEditingController()));
      for (var i = 0; i < 4; i++) {
        list[i].text = vals[i] == '0' ? '' : vals[i];
      }
    }
    _note.text = r?.note ?? '';
  }

  @override
  void dispose() {
    for (final l in _c.values) {
      for (final c in l) {
        c.dispose();
      }
    }
    _note.dispose();
    super.dispose();
  }

  String _weekLabel(String key) {
    final d = DateTime.parse(key);
    final e = d.add(const Duration(days: 6));
    return '${d.day} ${konarMonths[d.month - 1]} – ${e.day} ${konarMonths[e.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final k = eco.konar;
    _load(eco);
    final reports = k.acReports;
    final canEdit = k.canSubmitAc;
    num n(String ch, int i) => num.tryParse(_c[ch]![i].text.replaceAll(',', '').trim()) ?? 0;
    final maxLeads = reports.isEmpty ? 1 : reports.map((r) => r.leads).fold<int>(1, (a, b) => a > b ? a : b);
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'GTM Engineer Weekly Report', subtitle: 'Ad budget, leads and conversions to the CEO'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Previous',
                onPressed: () =>
                    setState(() => _week = konarWeekKey(DateTime.parse(_week).subtract(const Duration(days: 7)))),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: Text('Week of ${_weekLabel(_week)}', textAlign: TextAlign.center, style: kitTitle(15)),
              ),
              IconButton(
                tooltip: 'Next',
                onPressed: _week == konarWeekKey(DateTime.now())
                    ? null
                    : () => setState(() => _week = konarWeekKey(DateTime.parse(_week).add(const Duration(days: 7)))),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          if (k.reportForWeek(_week) != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                  'Submitted by ${k.reportForWeek(_week)!.submittedByName} on ${konarWhen(k.reportForWeek(_week)!.submittedAt)}',
                  style: kitBody(12)),
            ),
          KitCard(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              children: [
                Row(children: [
                  const Expanded(flex: 3, child: SizedBox()),
                  for (final h in const ['Budget ₹', 'Used ₹', 'Leads', 'Conv.'])
                    Expanded(flex: 2, child: Text(h, textAlign: TextAlign.center, style: kitBody(11))),
                ]),
                for (final ch in AcChannelRow.channels)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(children: [
                      Expanded(flex: 3, child: Text(ch, style: kitTitle(12.5))),
                      for (var i = 0; i < 4; i++)
                        Expanded(
                          flex: 2,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: TextField(
                              key: Key('ac_${ch}_$i'),
                              controller: _c[ch]![i],
                              enabled: canEdit,
                              keyboardType: TextInputType.number,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 13),
                              decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(vertical: 8)),
                            ),
                          ),
                        ),
                    ]),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _note,
            enabled: canEdit,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Notes for the CEO', border: OutlineInputBorder(), filled: true, fillColor: Colors.white),
          ),
          if (canEdit) ...[
            const SizedBox(height: 10),
            FilledButton.icon(
              key: const Key('ac_submit'),
              icon: const Icon(Icons.send_rounded),
              label: const Text('Submit to the CEO'),
              onPressed: () {
                final err = k.submitAcReport(
                  week: _week,
                  note: _note.text,
                  rows: [
                    for (final ch in AcChannelRow.channels)
                      AcChannelRow(
                        channel: ch,
                        allocated: n(ch, 0),
                        used: n(ch, 1),
                        leads: n(ch, 2).toInt(),
                        conversions: n(ch, 3).toInt(),
                      ),
                  ],
                );
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err ?? 'Sent to the CEO.')));
              },
            ),
          ] else
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('The GTM Engineer fills this in every week.', style: kitBody(12)),
            ),
          const SizedBox(height: 18),
          const KitSectionHeader('History and trend', subtitle: 'Leads per week, with spend and conversion'),
          const SizedBox(height: 8),
          if (reports.isEmpty) const KitEmptyState(icon: Icons.insights_rounded, title: 'No reports yet', message: 'Weekly reports show here.'),
          for (final r in reports.take(12))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: KitCard(
                key: Key('ac_hist_${r.id}'),
                onTap: () => setState(() => _week = r.id),
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Week of ${_weekLabel(r.id)}', style: kitTitle(13.5)),
                    const SizedBox(height: 4),
                    KitBar(progress: r.leads / maxLeads, color: const Color(0xFF0369A1), height: 6),
                    const SizedBox(height: 4),
                    Text(
                      '${konarNumber(r.used, unit: '₹')} of ${konarNumber(r.allocated, unit: '₹')} · ${r.leads} leads · '
                      '${r.conversions} conversions (${(r.conversionRate * 100).round()}%) · ${konarNumber(r.costPerLead, unit: '₹')} a lead',
                      style: kitBody(12),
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
