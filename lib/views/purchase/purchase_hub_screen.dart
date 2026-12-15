import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/purchase_models.dart';
import '../../providers/ecosystem_provider.dart';
import '../konar_hub/instant_sale_widgets.dart';
import '../shell/role_hub_widgets.dart';
import 'bill_screens.dart';
import 'inward_screens.dart';
import 'purchase_widgets.dart';

/// Purchase Management: today's numbers, what needs attention, and the four
/// modules (Product Inward, Bills Update, Stock Order, Order Assigning &
/// Follow-up).
class PurchaseHubScreen extends StatelessWidget {
  const PurchaseHubScreen({super.key});

  Future<void> _pickFloor(BuildContext context) async {
    final s = context.read<EcosystemProvider>().purchase;
    final got = await pPickPeople(context,
        title: 'Floor Incharge', people: s.staff, selected: s.floorInchargeIds, keyPrefix: 'floor_person');
    if (got != null && context.mounted) pDone(context, s.setFloorIncharges(got), ok: 'Floor Incharge saved.');
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final s = eco.purchase;
    final ceo = eco.currentEmployee.isCeo;
    final today = DateTime.now();
    final open = s.followUps.where((f) => f.isOpen).length;
    void go(Widget w) => openHubScreen(context, w);
    Widget? target(String key) => switch (key) {
          'billsToEnter' || 'billsBack' => const BillsScreen(tab: 'enter'),
          'billsToVerify' => const BillsScreen(tab: 'accounts'),
          'billsPayable' => const BillsScreen(tab: 'payable'),
          'stockDue' || 'stockLate' => const StockOrdersScreen(),
          'followLate' || 'followDue' => const FollowUpsScreen(),
          'ceoReturns' || 'ceoWeights' || 'ceoReceipts' => const InwardListScreen(stage: 'ceo'),
          'floor' || 'floorWait' => const InwardListScreen(stage: 'floor'),
          'docket' || 'unboxing' || 'products' => InwardListScreen(stage: key),
          'qc' => const InwardListScreen(stage: 'has:qc'),
          'noHallmark' || 'toReturn' || 'tagging' || 'handover' => InwardListScreen(stage: 'has:$key'),
          _ => const InwardListScreen(stage: 'open'),
        };
    final asked = s.openRequests;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Purchase', subtitle: "Today's purchase overview"),
      body: ListView(
        key: const Key('purchase_hub'),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          if (s.canRecordArrival || s.isCollectorMe) ...[
            KitCard(
              key: const Key('parcel_arrival_card'),
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Parcel arrival', style: kitTitle(15)),
                const SizedBox(height: 4),
                Text('Collected the parcel? Take its photo and record who delivered it.', style: kitBody(12.5)),
                const SizedBox(height: 10),
                FilledButton.icon(
                  key: const Key('parcel_new'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                  onPressed: () => go(const ParcelArrivalScreen()),
                  icon: const Icon(Icons.add_a_photo_rounded),
                  label: const Text('New Parcel Arrival Record'),
                ),
                if (s.isCollectorMe) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    key: const Key('collect_ask'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                    onPressed: () => go(const AskCollectScreen()),
                    icon: const Icon(Icons.person_add_alt_1_rounded),
                    label: const Text('Ask someone else to collect'),
                  ),
                  for (final r in asked.take(3)) ...[const SizedBox(height: 8), CollectRequestCard(r)],
                ],
              ]),
            ),
            const SizedBox(height: 16),
          ],
          HubStatsRow(stats: [
            HubStat(Icons.inventory_2_rounded, '${s.parcelsToday}', 'Parcels today', const Color(0xFF2563EB),
                onTap: () => go(const InwardListScreen(stage: 'all'))),
            HubStat(Icons.fact_check_rounded, '${s.pendingQc}', 'Pending QC', const Color(0xFFD97706),
                onTap: () => go(const InwardListScreen(stage: 'has:qc'))),
          ]),
          const SizedBox(height: 10),
          HubStatsRow(stats: [
            HubStat(Icons.verified_rounded, '${s.selectedThisMonth}', 'Passed QC this month', AppColors.ragGreen,
                onTap: () => go(const InwardListScreen(stage: 'all'))),
            HubStat(Icons.keyboard_return_rounded, '${s.rejectedThisMonth}', 'Returned this month', const Color(0xFFDC2626),
                onTap: () => go(const InwardListScreen(stage: 'all'))),
          ]),
          const SizedBox(height: 20),
          const MnSectionTitle('Needs attention'),
          const SizedBox(height: 10),
          if (s.alerts.isEmpty)
            const KitEmptyState(icon: Icons.task_alt_rounded, title: 'All clear', message: 'Nothing is waiting right now.'),
          for (final a in s.alerts)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: KitCard(
                key: Key('purchase_alert_${a.$1}'),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                onTap: () => a.$1 == 'floorNone' ? _pickFloor(context) : go(target(a.$1)!),
                child: Row(children: [
                  Expanded(child: Text(a.$2, style: kitBody(13.5).copyWith(color: AppColors.textDark))),
                  if (a.$1 != 'floorNone')
                    KitPill('${a.$3}', a.$1.contains('Late') || a.$1.startsWith('ceo') ? const Color(0xFFDC2626) : const Color(0xFFD97706), solid: true),
                  const Icon(Icons.chevron_right_rounded),
                ]),
              ),
            ),
          if (ceo) ...[
            const SizedBox(height: 8),
            KitCard(
              key: const Key('floor_incharge_card'),
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                const Icon(Icons.apartment_rounded, color: Color(0xFF7C3AED)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Floor Incharge', style: kitTitle(14)),
                    Text(s.floorIncharges.isEmpty ? 'Not picked yet' : s.floorIncharges.map((e) => e.name).join(', '),
                        style: kitBody(12.5)),
                  ]),
                ),
                TextButton(key: const Key('floor_pick'), onPressed: () => _pickFloor(context), child: const Text('Change')),
              ]),
            ),
          ],
          const SizedBox(height: 14),
          const MnSectionTitle('Purchase modules'),
          const SizedBox(height: 12),
          HubToolGrid(tools: [
            HubTool(Icons.move_to_inbox_rounded, 'Product Inward', '${s.inwards.where((p) => p.isOpen).length} open',
                const Color(0xFF2563EB), () => go(const InwardListScreen())),
            if (s.canSeeBills)
              HubTool(Icons.receipt_long_rounded, 'Bill Update',
                  '${s.billableParcels.length + s.billsIn('entered').length} waiting · ${s.payables.length} payable',
                  const Color(0xFF7C3AED), () => go(const BillsScreen())),
            HubTool(Icons.local_shipping_rounded, 'Stock Order',
                '${s.stockOrders.where((o) => o.isOpen).length} on the way', const Color(0xFF0F766E),
                () => go(const StockOrdersScreen()),
                badge: s.stockOrders.where((o) => o.overdue(today)).length),
            HubTool(Icons.assignment_ind_rounded, 'Orders & Follow-up', '$open open', const Color(0xFFDB2777),
                () => go(const FollowUpsScreen()),
                badge: s.followUps.where((f) => f.overdue(today)).length),
          ]),
          const SizedBox(height: 16),
          const KitHowItWorks(title: 'How a parcel moves', steps: [
            'Parcel arrival: its photo and who delivered it.',
            'Docket and bill number.',
            'Unboxing video in front of two staff.',
            'Each product: photo, weight and the weight proof.',
            'QC: hallmark, design, damage. Returns are approved by the CEO.',
            'Tagging: the weight is checked again.',
            'Handed over for an against order, a Vadivam order or the counter; the staff confirm.',
            'The Floor Incharge confirms it reached the departments.',
            "Bill Update: vendor, HSN and each product priced on today's IBJA rate.",
            'Accounts verify it (green); it is payable until paid with proof.',
          ]),
        ],
      ),
    );
  }
}

// ------------------------------------------------------ stock orders ---

class StockOrdersScreen extends StatelessWidget {
  const StockOrdersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final s = eco.purchase;
    final today = DateTime.now();
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Stock Order', subtitle: 'Ordered from suppliers'),
      floatingActionButton: s.canWork
          ? FloatingActionButton.extended(
              key: const Key('stock_new'),
              onPressed: () => openHubScreen(context, const AddStockOrderScreen()),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Order stock'),
            )
          : null,
      body: ListView(
        key: const Key('stock_list'),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          if (s.stockOrders.isEmpty)
            const KitEmptyState(icon: Icons.local_shipping_outlined, title: 'No stock orders', message: 'Order stock from a supplier.'),
          for (final o in s.stockOrders) ...[
            KitCard(
              key: Key('stock_card_${o.id}'),
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(o.requirement, style: kitTitle(14.5))),
                  KitPill(
                    o.overdue(today) ? 'Overdue ${-o.daysLeft(today)}d' : (o.dueSoon(today) ? 'Due in ${o.daysLeft(today)}d' : o.status),
                    o.overdue(today) ? const Color(0xFFDC2626) : (o.dueSoon(today) ? const Color(0xFFD97706) : pStageColor(o.status)),
                  ),
                ]),
                const SizedBox(height: 4),
                Text(
                  '${o.category} · ${o.supplier}${o.qty > 0 ? ' · ${o.qty} pc' : ''}${o.weight > 0 ? ' · ${pGrams(o.weight)}' : ''}\n'
                  'Ordered ${pDate(o.orderDate)} · expected ${pDate(o.expectedDate)}'
                  '${o.receivedOn == null ? '' : ' · received ${pDate(o.receivedOn!)}'}',
                  style: kitBody(12.5),
                ),
                const SizedBox(height: 8),
                PPhotoStrip(o.photoIds, size: 56),
                if (s.canWork) ...[
                  const SizedBox(height: 6),
                  PChips('stock_status_${o.id}', StockOrder.statuses, o.status,
                      (v) => pDone(context, s.setStockOrderStatus(o.id, v))),
                  if (o.isOpen)
                    Wrap(spacing: 8, children: [
                      TextButton.icon(
                        key: Key('stock_date_${o.id}'),
                        icon: const Icon(Icons.event_repeat_rounded, size: 18),
                        label: const Text('New delivery date'),
                        onPressed: () async {
                          final d = await showDatePicker(
                            context: context,
                            initialDate: o.expectedDate.isBefore(today) ? today : o.expectedDate,
                            firstDate: o.orderDate,
                            lastDate: today.add(const Duration(days: 730)),
                          );
                          if (d != null && context.mounted) pDone(context, s.setStockOrderStatus(o.id, o.status, expectedDate: d));
                        },
                      ),
                      TextButton.icon(
                        key: Key('stock_follow_${o.id}'),
                        icon: const Icon(Icons.assignment_ind_rounded, size: 18),
                        label: const Text('Give to someone to follow up'),
                        onPressed: () => openHubScreen(context, AssignFollowUpScreen(stockOrder: o)),
                      ),
                    ]),
                ],
                if (s.canDeleteAny)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      key: Key('stock_delete_${o.id}'),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Color(0xFFDC2626)),
                      label: const Text('Remove', style: TextStyle(color: Color(0xFFDC2626))),
                      onPressed: () async {
                        if (await pConfirmDelete(context, 'stock order', '${o.requirement} from ${o.supplier}.') &&
                            context.mounted) {
                          pDone(context, s.deleteStockOrder(o.id), ok: 'Stock order removed.');
                        }
                      },
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

class AddStockOrderScreen extends StatefulWidget {
  const AddStockOrderScreen({super.key});

  @override
  State<AddStockOrderScreen> createState() => _AddStockOrderScreenState();
}

class _AddStockOrderScreenState extends State<AddStockOrderScreen> {
  final _need = TextEditingController();
  final _qty = TextEditingController();
  final _weight = TextEditingController();
  final _supplier = TextEditingController();
  String _category = 'Gold';
  DateTime _order = DateTime.now();
  DateTime _expected = DateTime.now().add(const Duration(days: 7));
  List<Uint8List> _photos = [];

  @override
  void dispose() {
    for (final c in [_need, _qty, _weight, _supplier]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<EcosystemProvider>().purchase;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Order stock', subtitle: 'Stock Order'),
      body: ListView(
        key: const Key('stock_form'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          pQ('Stock requirement',
              TextField(key: const Key('stock_need'), controller: _need, decoration: pBox('e.g. 22K chains, 18 inch'))),
          pQ('Product category', PChips('stock_category', InwardItem.metals, _category, (v) => setState(() => _category = v))),
          SalePhotoSection(
            title: 'Reference image (optional)',
            keyPrefix: 'stock_photo',
            photos: _photos,
            min: 0,
            max: 6,
            onChanged: (v) => setState(() => _photos = v),
          ),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: pQ('Required quantity', TextField(
                key: const Key('stock_qty'),
                controller: _qty,
                keyboardType: TextInputType.number,
                inputFormatters: pInts,
                decoration: pBox('pcs'),
              )),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: pQ('Required weight', TextField(
                key: const Key('stock_weight'),
                controller: _weight,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: pNums,
                decoration: pBox('0.000', suffix: 'g'),
              )),
            ),
          ]),
          pQ('Supplier', TextField(key: const Key('stock_supplier'), controller: _supplier, decoration: pBox('Supplier'))),
          Row(children: [
            Expanded(child: pQ('Order date', PDateField('stock_order_date', _order, (d) => setState(() => _order = d)))),
            const SizedBox(width: 10),
            Expanded(child: pQ('Expected delivery', PDateField('stock_expected', _expected, (d) => setState(() => _expected = d)))),
          ]),
          const SizedBox(height: 6),
          FilledButton.icon(
            key: const Key('stock_save'),
            onPressed: () {
              final err = s.addStockOrder(
                requirement: _need.text,
                category: _category,
                photos: _photos,
                qty: pNum(_qty).toInt(),
                weight: pNum(_weight),
                supplier: _supplier.text,
                orderDate: _order,
                expectedDate: _expected,
              );
              if (pDone(context, err, ok: 'Stock order saved.')) Navigator.pop(context);
            },
            icon: const Icon(Icons.check_rounded),
            label: const Text('Save order'),
          ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------- follow-ups ---

class FollowUpsScreen extends StatefulWidget {
  const FollowUpsScreen({super.key});

  @override
  State<FollowUpsScreen> createState() => _FollowUpsScreenState();
}

class _FollowUpsScreenState extends State<FollowUpsScreen> {
  String _filter = 'Open';

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final s = eco.purchase;
    final today = DateTime.now();
    // People who only follow orders up see their own.
    final base = s.canWork || s.canApprove ? s.followUps : s.myFollowUps;
    final counts = <String, int>{
      'New': base.where((f) => f.isNew).length,
      'Assigned': base.where((f) => f.status == 'Assigned').length,
      'In progress': base.where((f) => f.status == 'In progress').length,
      'Overdue': base.where((f) => f.overdue(today)).length,
      'Completed': base.where((f) => f.status == 'Completed').length,
      'Cancelled': base.where((f) => f.status == 'Cancelled').length,
    };
    final shown = switch (_filter) {
      'Open' => base.where((f) => f.isOpen),
      'Mine' => base.where((f) => f.assignedToId == eco.currentEmployee.id),
      'New' => base.where((f) => f.isNew),
      'Overdue' => base.where((f) => f.overdue(today)),
      _ => base.where((f) => f.status == _filter),
    }.toList();
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Orders & Follow-up', subtitle: 'Order assigning'),
      floatingActionButton: s.canWork
          ? FloatingActionButton.extended(
              key: const Key('follow_new'),
              onPressed: () => openHubScreen(context, const AssignFollowUpScreen()),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Assign order'),
            )
          : null,
      body: ListView(
        key: const Key('follow_list'),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final f in ['Open', 'Mine', ...counts.keys])
              ChoiceChip(
                key: Key('follow_filter_$f'),
                label: Text(counts.containsKey(f) ? '$f ${counts[f]}' : f),
                selected: _filter == f,
                onSelected: (_) => setState(() => _filter = f),
              ),
          ]),
          const SizedBox(height: 12),
          if (shown.isEmpty)
            const KitEmptyState(icon: Icons.assignment_outlined, title: 'Nothing here', message: 'Orders given to someone show here.'),
          for (final f in shown) ...[
            KitCard(
              key: Key('follow_card_${f.id}'),
              padding: const EdgeInsets.all(14),
              onTap: () => showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                builder: (_) => ChangeNotifierProvider.value(value: eco, child: FollowUpSheet(f.id)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(f.title, style: kitTitle(14.5))),
                  if (f.priority != 'Normal')
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: KitPill(f.priority, f.priority == 'Urgent' ? const Color(0xFFDC2626) : const Color(0xFFD97706)),
                    ),
                  KitPill(f.overdue(today) ? 'Overdue' : f.status, f.overdue(today) ? const Color(0xFFDC2626) : pStageColor(f.status)),
                ]),
                const SizedBox(height: 4),
                Text(
                  '${f.type} · ${f.assignedToName} · deadline ${pDate(f.deadline)} · next follow-up ${pDate(f.nextFollowUp)}',
                  style: kitBody(12.5),
                ),
                if (f.remarks.isNotEmpty) Text('Last: ${f.remarks.last.text}', style: kitBody(12.5), maxLines: 2, overflow: TextOverflow.ellipsis),
              ]),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

class AssignFollowUpScreen extends StatefulWidget {
  final StockOrder? stockOrder;
  const AssignFollowUpScreen({super.key, this.stockOrder});

  @override
  State<AssignFollowUpScreen> createState() => _AssignFollowUpScreenState();
}

class _AssignFollowUpScreenState extends State<AssignFollowUpScreen> {
  late final _title = TextEditingController(
      text: widget.stockOrder == null ? '' : '${widget.stockOrder!.requirement} from ${widget.stockOrder!.supplier}');
  final _details = TextEditingController();
  late String _type = widget.stockOrder == null ? 'Customer order' : 'Stock order';
  String _priority = 'Normal';
  String? _who;
  late DateTime _deadline = widget.stockOrder?.expectedDate ?? DateTime.now().add(const Duration(days: 3));
  DateTime _next = DateTime.now().add(const Duration(days: 1));

  @override
  void dispose() {
    _title.dispose();
    _details.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EcosystemProvider>().purchase;
    final people = s.assignable;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Assign order', subtitle: 'Order Assigning & Follow-up'),
      body: ListView(
        key: const Key('follow_form'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          pQ('Order type', PChips('follow_type', PurchaseFollowUp.types, _type, (v) => setState(() => _type = v))),
          pQ('Order', TextField(key: const Key('follow_title'), controller: _title, decoration: pBox('e.g. Customer ring, size 14'))),
          pQ('Details', TextField(key: const Key('follow_details'), controller: _details, maxLines: 3, minLines: 1, decoration: pBox('Optional'))),
          pQ(
            'Assigned to',
            DropdownButtonFormField<String>(
              key: const Key('follow_who'),
              value: _who,
              isExpanded: true,
              decoration: pBox('Pick a person'),
              items: [for (final e in people) DropdownMenuItem(value: e.id, child: Text('${e.name} · ${e.straightCutRole}'))],
              onChanged: (v) => setState(() => _who = v),
            ),
          ),
          Row(children: [
            Expanded(child: pQ('Delivery deadline', PDateField('follow_deadline', _deadline, (d) => setState(() => _deadline = d)))),
            const SizedBox(width: 10),
            Expanded(child: pQ('Next follow-up', PDateField('follow_next', _next, (d) => setState(() => _next = d)))),
          ]),
          pQ('Priority', PChips('follow_priority', PurchaseFollowUp.priorities, _priority, (v) => setState(() => _priority = v))),
          const SizedBox(height: 6),
          FilledButton.icon(
            key: const Key('follow_save'),
            onPressed: () {
              final err = s.assignFollowUp(
                type: _type,
                title: _title.text,
                details: _details.text,
                assignedToId: _who ?? '',
                deadline: _deadline,
                nextFollowUp: _next,
                priority: _priority,
                stockOrderId: widget.stockOrder?.id ?? '',
              );
              if (pDone(context, err, ok: 'Assigned. They have been told.')) Navigator.pop(context);
            },
            icon: const Icon(Icons.send_rounded),
            label: const Text('Assign'),
          ),
        ],
      ),
    );
  }
}

/// A follow-up: its remarks, and updating it.
class FollowUpSheet extends StatelessWidget {
  final String id;
  const FollowUpSheet(this.id, {super.key});

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final s = eco.purchase;
    final f = s.followUp(id);
    if (f == null) return const SizedBox(height: 120, child: Center(child: Text('Not found.')));
    final can = s.canUpdate(f);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 16, 18, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(
            key: const Key('follow_sheet'),
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(f.title, style: kitTitle(17)),
              const SizedBox(height: 4),
              Text(
                '${f.type} · ${f.priority} · ${f.assignedToName}\nDeadline ${pDate(f.deadline)} · next follow-up ${pDate(f.nextFollowUp)}'
                '\nGiven by ${f.createdByName} on ${pDate(f.createdAt)}',
                style: kitBody(13),
              ),
              if (f.details.isNotEmpty) ...[const SizedBox(height: 6), Text(f.details, style: kitBody(13))],
              const SizedBox(height: 12),
              Text('Follow-up remarks', style: kitTitle(13.5)),
              if (f.remarks.isEmpty) Text('None yet.', style: kitBody(12.5)),
              for (final r in f.remarks.reversed)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('${pDate(r.at)} · ${r.byName}: ${r.text}', style: kitBody(12.5)),
                ),
              if (can) ...[
                const SizedBox(height: 12),
                Text('Status', style: kitTitle(13.5)),
                const SizedBox(height: 6),
                PChips('follow_status', PurchaseFollowUp.statuses, f.status, (v) async {
                  String? remark;
                  if (v == 'Completed' || v == 'Cancelled') {
                    remark = await pAsk(context, v == 'Completed' ? 'What was done?' : 'Why is it cancelled?');
                    if (remark == null) return;
                  }
                  if (context.mounted) pDone(context, s.updateFollowUp(f.id, status: v, remark: remark));
                }),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 6, children: [
                  OutlinedButton.icon(
                    key: const Key('follow_remark'),
                    icon: const Icon(Icons.edit_note_rounded, size: 18),
                    label: const Text('Add remark'),
                    onPressed: () async {
                      final t = await pAsk(context, 'Follow-up remark', hint: 'Called the supplier: ships Friday');
                      if (t != null && context.mounted) pDone(context, s.updateFollowUp(f.id, remark: t));
                    },
                  ),
                  OutlinedButton.icon(
                    key: const Key('follow_next_date'),
                    icon: const Icon(Icons.event_repeat_rounded, size: 18),
                    label: const Text('Next follow-up date'),
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: DateTime.now(),
                        firstDate: DateTime.now().subtract(const Duration(days: 1)),
                        lastDate: DateTime.now().add(const Duration(days: 365)),
                      );
                      if (d != null && context.mounted) pDone(context, s.updateFollowUp(f.id, nextFollowUp: d));
                    },
                  ),
                ]),
                if (s.canWork) ...[
                  const SizedBox(height: 10),
                  Text('Priority', style: kitTitle(13.5)),
                  const SizedBox(height: 6),
                  PChips('follow_set_priority', PurchaseFollowUp.priorities, f.priority,
                      (v) => pDone(context, s.updateFollowUp(f.id, priority: v))),
                ],
              ],
              if (s.canDeleteAny) ...[
                const SizedBox(height: 10),
                TextButton.icon(
                  key: const Key('follow_delete'),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Color(0xFFDC2626)),
                  label: const Text('Remove this follow-up', style: TextStyle(color: Color(0xFFDC2626))),
                  onPressed: () async {
                    if (await pConfirmDelete(context, 'follow-up', '${f.title} (${f.assignedToName}).') &&
                        context.mounted &&
                        pDone(context, s.deleteFollowUp(f.id), ok: 'Follow-up removed.')) {
                      Navigator.pop(context);
                    }
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
