import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/konar_models.dart';
import '../../providers/ecosystem_provider.dart';
import '../shell/role_hub_widgets.dart';
import '../orders/online_orders_handler_screen.dart';
import 'online_team_hub.dart';

Color _labelColor(String label) => switch (label) {
      'Hot Lead' => const Color(0xFFDC2626),
      'New Lead' => const Color(0xFF2563EB),
      'Order Confirmation' || 'Payment Confirmation' => const Color(0xFF059669),
      'Happy Customer' => const Color(0xFF047857),
      'Not Interested' => const Color(0xFF64748B),
      _ => const Color(0xFFD97706),
    };

Future<DateTime?> _pickWhen(BuildContext context, DateTime? initial) async {
  final n = DateTime.now();
  final day = await showDatePicker(
    context: context,
    initialDate: initial ?? n,
    firstDate: DateTime(n.year, n.month, n.day),
    lastDate: DateTime(n.year + 1, n.month, n.day),
  );
  if (day == null || !context.mounted) return null;
  final t = await showTimePicker(
      context: context, initialTime: initial == null ? const TimeOfDay(hour: 11, minute: 0) : TimeOfDay.fromDateTime(initial));
  if (t == null) return null;
  return DateTime(day.year, day.month, day.day, t.hour, t.minute);
}

// ===========================================================================
// Lead board
// ===========================================================================
class LeadBoardScreen extends StatefulWidget {
  /// 'mine', 'due', 'ads', 'all' or 'converted'.
  final String initialFilter;
  const LeadBoardScreen({super.key, this.initialFilter = 'mine'});

  @override
  State<LeadBoardScreen> createState() => _LeadBoardScreenState();
}

class _LeadBoardScreenState extends State<LeadBoardScreen> {
  late String _filter = widget.initialFilter;
  String? _label;

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final k = eco.konar;
    final me = eco.currentEmployee.id;
    final filters = <String, String>{
      'mine': 'Mine',
      'due': 'Follow-up due',
      if (k.canAssignLeads) 'ads': 'Ads to assign',
      'all': 'All open',
      'converted': 'Converted',
    };
    var list = switch (_filter) {
      'mine' => k.leads.where((l) => l.ownerId == me && !l.isConverted && !l.isClosed).toList(),
      'due' => k.dueFollowUps,
      'ads' => k.adLeadsToAssign,
      'converted' => k.leads.where((l) => l.isConverted).toList(),
      _ => k.leads.where((l) => !l.isConverted && !l.isClosed).toList(),
    };
    if (_label != null) list = list.where((l) => l.label == _label).toList();
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Lead Board', subtitle: 'Every enquiry, labelled and followed up'),
      floatingActionButton: k.canAddLeads
          ? FloatingActionButton.extended(
              key: const Key('lead_add'),
              onPressed: () => showAddLeadSheet(context),
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('Add lead'),
            )
          : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final f in filters.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    key: Key('lead_filter_${f.key}'),
                    label: Text(f.value),
                    selected: _filter == f.key,
                    onSelected: (_) => setState(() => _filter = f.key),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final l in KonarLead.labels)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    label: Text(l, style: const TextStyle(fontSize: 12)),
                    selected: _label == l,
                    onSelected: (on) => setState(() => _label = on ? l : null),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 10),
          if (list.isEmpty)
            KitEmptyState(
              icon: Icons.person_search_rounded,
              title: 'No leads here',
              message: k.canAddLeads ? 'Tap "Add lead" for every new enquiry.' : 'OS1 and OS2 add the leads.',
            ),
          for (final l in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: KitCard(
                key: Key('lead_${l.id}'),
                onTap: () => openHubScreen(context, LeadDetailScreen(leadId: l.id)),
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(l.customerName, style: kitTitle(15))),
                        KitPill(l.label, _labelColor(l.label)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [l.brand, l.source, if (l.isAd) 'Ad', 'Owner: ${l.ownerName.split(' ').first}', if (l.value > 0) konarNumber(l.value, unit: '₹')]
                          .join('  ·  '),
                      style: kitBody(12),
                    ),
                    if (l.requirement.isNotEmpty)
                      Text(l.requirement, maxLines: 2, overflow: TextOverflow.ellipsis, style: kitBody(12.5)),
                    if (l.nextFollowUp != null && !l.isConverted)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '${l.isFollowUpDue() ? '⏰ Follow-up due' : 'Next follow-up'}: ${konarWhen(l.nextFollowUp!)}',
                          style: kitBody(12).copyWith(
                              color: l.isFollowUpDue() ? const Color(0xFFDC2626) : AppColors.textSecondary,
                              fontWeight: FontWeight.w600),
                        ),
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

Future<void> showAddLeadSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => ChangeNotifierProvider.value(value: context.read<EcosystemProvider>(), child: const _AddLeadSheet()),
  );
}

class _AddLeadSheet extends StatefulWidget {
  const _AddLeadSheet();

  @override
  State<_AddLeadSheet> createState() => _AddLeadSheetState();
}

class _AddLeadSheetState extends State<_AddLeadSheet> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _req = TextEditingController();
  final _value = TextEditingController();
  String _source = 'WhatsApp 1';
  String _brand = 'MN Jewel Park';
  bool _ad = false;
  DateTime? _follow;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _phone, _req, _value]) {
      c.dispose();
    }
    super.dispose();
  }

  InputDecoration _dec(String l) => InputDecoration(labelText: l, border: const OutlineInputBorder(), isDense: true);

  @override
  Widget build(BuildContext context) {
    final eco = context.read<EcosystemProvider>();
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('New lead', style: kitTitle(18)),
            const SizedBox(height: 12),
            TextField(key: const Key('lead_name'), controller: _name, textCapitalization: TextCapitalization.words, decoration: _dec('Customer name')),
            const SizedBox(height: 8),
            TextField(key: const Key('lead_phone'), controller: _phone, keyboardType: TextInputType.phone, decoration: _dec('Phone (private)')),
            const SizedBox(height: 8),
            TextField(key: const Key('lead_req'), controller: _req, minLines: 1, maxLines: 3, decoration: _dec('What they want')),
            const SizedBox(height: 8),
            TextField(key: const Key('lead_value'), controller: _value, keyboardType: TextInputType.number, decoration: _dec('Likely value (₹, optional)')),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (final s in KonarLead.sources)
                ChoiceChip(
                    key: Key('lead_source_$s'),
                    label: Text(s),
                    selected: _source == s,
                    onSelected: (_) => setState(() => _source = s)),
            ]),
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: [
              for (final b in const ['MN Jewel Park', 'Vadivam'])
                ChoiceChip(label: Text(b), selected: _brand == b, onSelected: (_) => setState(() => _brand = b)),
            ]),
            SwitchListTile(
              key: const Key('lead_is_ad'),
              contentPadding: EdgeInsets.zero,
              value: _ad,
              onChanged: (v) => setState(() => _ad = v),
              title: const Text('From an ad'),
              subtitle: const Text('Ad leads go to the OSH, who assigns them'),
            ),
            OutlinedButton.icon(
              key: const Key('lead_follow'),
              icon: const Icon(Icons.alarm_rounded, size: 18),
              label: Text(_follow == null ? 'Next follow-up (optional)' : 'Follow up ${konarWhen(_follow!)}'),
              onPressed: () async {
                final p = await _pickWhen(context, _follow);
                if (p != null) setState(() => _follow = p);
              },
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: const TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.w600)),
              ),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('lead_save'),
              onPressed: () {
                final err = eco.konar.addLead(
                  customerName: _name.text,
                  phone: _phone.text,
                  source: _source,
                  brand: _brand,
                  requirement: _req.text,
                  isAd: _ad,
                  value: num.tryParse(_value.text.replaceAll(',', '').trim()) ?? 0,
                  nextFollowUp: _follow,
                );
                if (err != null) {
                  setState(() => _error = err);
                  return;
                }
                Navigator.pop(context);
              },
              child: const Text('Save lead'),
            ),
          ],
        ),
      ),
    );
  }
}

class LeadDetailScreen extends StatefulWidget {
  final String leadId;
  const LeadDetailScreen({super.key, required this.leadId});

  @override
  State<LeadDetailScreen> createState() => _LeadDetailScreenState();
}

class _LeadDetailScreenState extends State<LeadDetailScreen> {
  String? _phone;

  void _show(String? err, [String ok = 'Saved.']) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err ?? ok)));
  }

  Future<void> _deleteOrder(EcosystemProvider eco, String orderId) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete order #$orderId?'),
        content: const Text('The order, its checklist and its to-do are removed for everyone, and its sale no longer '
            'counts. The lead stays on the Lead Board. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            key: const Key('lead_order_delete_go'),
            style: TextButton.styleFrom(foregroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _show(eco.deleteOnlineOrder(orderId), 'Order #$orderId deleted.');
  }

  Future<void> _deleteLead(EcosystemProvider eco, KonarLead l) async {
    final hasOrder = l.orderId.isNotEmpty && eco.onlineOrders.any((o) => o.orderId == l.orderId);
    var withOrder = hasOrder;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text('Delete ${l.customerName}?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('The lead and its saved phone number are removed from the Lead Board for everyone. '
                  'This cannot be undone.'),
              if (hasOrder)
                CheckboxListTile(
                  key: const Key('lead_delete_with_order'),
                  contentPadding: EdgeInsets.zero,
                  value: withOrder,
                  onChanged: (v) => set(() => withOrder = v ?? false),
                  title: Text('Also delete its order #${l.orderId}'),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(
              key: const Key('lead_delete_go'),
              style: TextButton.styleFrom(foregroundColor: const Color(0xFFDC2626)),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final err = eco.konar.deleteLead(l.id, withOrder: withOrder);
    _show(err, 'Lead deleted.');
    if (err == null && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final k = eco.konar;
    final l = k.leadById(widget.leadId);
    if (l == null) {
      return const Scaffold(appBar: MnAppBar(title: 'Lead'), body: Center(child: Text('This lead is not available.')));
    }
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(
        title: l.customerName,
        subtitle: '${l.brand} · ${l.source}',
        actions: [
          if (k.canManage)
            IconButton(
              key: const Key('lead_delete'),
              tooltip: 'Delete lead',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () => _deleteLead(eco, l),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          KitCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(spacing: 6, runSpacing: 4, children: [
                  KitPill(l.label, _labelColor(l.label)),
                  if (l.isAd) const KitPill('Ad lead', Color(0xFFEA580C)),
                  if (l.value > 0) KitPill(konarNumber(l.value, unit: '₹'), const Color(0xFF0369A1)),
                ]),
                const SizedBox(height: 8),
                if (l.requirement.isNotEmpty) Text(l.requirement, style: kitBody(13.5)),
                Text('Owner: ${l.ownerName} · added by ${l.createdByName} on ${konarWhen(l.createdAt)}', style: kitBody(12)),
                Row(
                  children: [
                    Expanded(child: Text(_phone == null ? 'Phone: hidden' : 'Phone: ${_phone!.isEmpty ? 'not saved' : _phone}', style: kitBody(13))),
                    TextButton(
                      key: const Key('lead_show_phone'),
                      onPressed: () async {
                        final p = await eco.customerPhone(l.id);
                        if (mounted) setState(() => _phone = p ?? '');
                      },
                      child: const Text('Show phone'),
                    ),
                  ],
                ),
                OutlinedButton.icon(
                  key: const Key('lead_copy_reply'),
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text('Copy the WhatsApp reply'),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: k.settings.whatsappReply));
                    _show(null, 'Reply copied. Paste it in WhatsApp.');
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (!l.isConverted) ...[
            const KitSectionHeader('Label'),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (final lab in KonarLead.labels)
                ChoiceChip(
                  key: Key('lead_label_$lab'),
                  label: Text(lab, style: const TextStyle(fontSize: 12)),
                  selected: l.label == lab,
                  onSelected: (_) => _show(k.updateLead(l.id, label: lab)),
                ),
            ]),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 6, children: [
              OutlinedButton.icon(
                key: const Key('lead_set_follow'),
                icon: const Icon(Icons.alarm_rounded, size: 18),
                label: Text(l.nextFollowUp == null ? 'Set follow-up' : 'Follow-up ${konarWhen(l.nextFollowUp!)}'),
                onPressed: () async {
                  final p = await _pickWhen(context, l.nextFollowUp);
                  if (p != null) _show(k.updateLead(l.id, nextFollowUp: p));
                },
              ),
              OutlinedButton.icon(
                key: const Key('lead_add_note'),
                icon: const Icon(Icons.note_add_rounded, size: 18),
                label: const Text('Add a note'),
                onPressed: () async {
                  final c = TextEditingController();
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Note'),
                      content: TextField(key: const Key('lead_note_text'), controller: c, autofocus: true, maxLines: 3),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
                      ],
                    ),
                  );
                  if (ok == true && c.text.trim().isNotEmpty) _show(k.updateLead(l.id, note: c.text));
                },
              ),
              if (k.canAssignLeads)
                OutlinedButton.icon(
                  key: const Key('lead_assign'),
                  icon: const Icon(Icons.person_pin_rounded, size: 18),
                  label: const Text('Assign'),
                  onPressed: () async {
                    final who = await showModalBottomSheet<String>(
                      context: context,
                      builder: (ctx) => SafeArea(
                        child: ListView(shrinkWrap: true, children: [
                          for (final p in k.salesPeople())
                            ListTile(
                              key: Key('lead_assign_${p.id}'),
                              title: Text(p.name),
                              subtitle: Text(EcosystemProvider.workflowRoleOf(p)),
                              onTap: () => Navigator.pop(ctx, p.id),
                            ),
                        ]),
                      ),
                    );
                    if (who != null) _show(k.updateLead(l.id, ownerId: who));
                  },
                ),
            ]),
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const Key('lead_convert'),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF059669)),
              icon: const Icon(Icons.shopping_bag_rounded),
              label: const Text('Convert to order'),
              onPressed: () async {
                var category = 'Pendant';
                var delivery = DateTime.now().add(const Duration(days: 7));
                final value = TextEditingController(text: l.value > 0 ? '${l.value}' : '');
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => StatefulBuilder(
                    builder: (ctx, set) => AlertDialog(
                      title: Text('Create the ${l.brand} order'),
                      content: Column(mainAxisSize: MainAxisSize.min, children: [
                        TextField(
                            key: const Key('lead_convert_value'),
                            controller: value,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Order value (₹)')),
                        const SizedBox(height: 10),
                        Wrap(spacing: 6, runSpacing: 4, children: [
                          for (final c in const ['Pendant', 'Chain', 'Bracelet', 'Earrings'])
                            ChoiceChip(
                              key: Key('lead_convert_cat_$c'),
                              label: Text(c),
                              selected: category == c,
                              onSelected: (_) => set(() => category = c),
                            ),
                        ]),
                        const SizedBox(height: 6),
                        OutlinedButton.icon(
                          key: const Key('lead_convert_delivery'),
                          icon: const Icon(Icons.local_shipping_rounded, size: 18),
                          label: Text('Delivery by ${delivery.day} ${konarMonths[delivery.month - 1]}'),
                          onPressed: () async {
                            final p = await showDatePicker(
                              context: ctx,
                              initialDate: delivery,
                              firstDate: DateTime.now(),
                              lastDate: DateTime.now().add(const Duration(days: 365)),
                            );
                            if (p != null) set(() => delivery = p);
                          },
                        ),
                      ]),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                        FilledButton(key: const Key('lead_convert_go'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Create order')),
                      ],
                    ),
                  ),
                );
                if (ok != true) return;
                final err = k.convertLead(l.id,
                    category: category, delivery: delivery, value: num.tryParse(value.text.replaceAll(',', '').trim()));
                _show(err, 'Order created in Online Orders.');
              },
            ),
          ] else
            KitCard(
              key: const Key('lead_order_link'),
              onTap: () => openHubScreen(context, OnlineOrdersHandlerScreen(initialOrderId: l.orderId)),
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                const Icon(Icons.receipt_long_rounded, color: Color(0xFFEA580C)),
                const SizedBox(width: 10),
                Expanded(child: Text('Order #${l.orderId} in Online Orders. Open it.', style: kitTitle(14))),
                const Icon(Icons.chevron_right_rounded),
              ]),
            ),
          if (l.orderId.isNotEmpty && k.canManage && eco.onlineOrders.any((o) => o.orderId == l.orderId))
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: const Key('lead_order_delete'),
                style: TextButton.styleFrom(foregroundColor: const Color(0xFFDC2626)),
                onPressed: () => _deleteOrder(eco, l.orderId),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: Text('Delete order #${l.orderId}'),
              ),
            ),
          const SizedBox(height: 16),
          const KitSectionHeader('History'),
          const SizedBox(height: 6),
          for (final h in l.history.reversed)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                '${DateTime.tryParse(h['at'] ?? '') == null ? '' : konarWhen(DateTime.parse(h['at']!))} · ${h['by']}: ${h['text']}',
                style: kitBody(12.5),
              ),
            ),
        ],
      ),
    );
  }
}
