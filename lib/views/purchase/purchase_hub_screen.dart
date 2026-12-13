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
          'bills' => const PurchaseBillsScreen(),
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
                  onPressed: () => go(const ParcelArrivalScreen()),
                  icon: const Icon(Icons.add_a_photo_rounded),
                  label: const Text('New Parcel Arrival Record'),
                ),
                if (s.isCollectorMe) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    key: const Key('collect_ask'),
                    onPressed: () => go(const AskCollectScreen()),
                    icon: const Icon(Icons.person_add_alt_1_rounded),
                    label: const Text('Not available? Ask someone else to collect'),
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
            HubTool(Icons.receipt_long_rounded, 'Bills Update', '${s.bills.where((b) => !b.isUpdated).length} to update',
                const Color(0xFF7C3AED), () => go(const PurchaseBillsScreen())),
            HubTool(Icons.local_shipping_rounded, 'Stock Order',
                '${s.stockOrders.where((o) => o.isOpen).length} on the way', const Color(0xFF0F766E),
                () => go(const StockOrdersScreen()),
                badge: s.stockOrders.where((o) => o.overdue(today)).length),
            HubTool(Icons.assignment_ind_rounded, 'Orders & Follow-up', '$open open', const Color(0xFFDB2777),
                () => go(const FollowUpsScreen()),
                badge: s.followUps.where((f) => f.overdue(today)).length),
          ]),
          const SizedBox(height: 16),
          Text('Flow: parcel arrival (photo, who delivered it) → docket & bill → unboxing video in front of two staff → '
              'product photo, weight & weight proof → QC (hallmark, design, damage; returns approved by the CEO) → '
              'tagging (weight checked again) → handed over for an against / Vadivam / counter order → staff confirm → '
              'Floor Incharge confirms it reached the departments.', style: kitBody(12)),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------- bills ---

class PurchaseBillsScreen extends StatelessWidget {
  const PurchaseBillsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final s = eco.purchase;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Bills Update', subtitle: 'Supplier bills'),
      floatingActionButton: s.canWork
          ? FloatingActionButton.extended(
              key: const Key('bill_new'),
              onPressed: () => openHubScreen(context, const AddPurchaseBillScreen()),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add bill'),
            )
          : null,
      body: ListView(
        key: const Key('bill_list'),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          if (s.bills.isEmpty)
            const KitEmptyState(icon: Icons.receipt_long_outlined, title: 'No bills yet', message: 'Add each supplier bill.'),
          for (final b in s.bills) ...[
            KitCard(
              key: Key('bill_card_${b.id}'),
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('${b.supplier} · bill ${b.billNo}', style: kitTitle(14.5))),
                  KitPill(b.status, pStageColor(b.status)),
                ]),
                const SizedBox(height: 4),
                Text(
                  '${pDate(b.billDate)} · ${pRupees(b.amount)}'
                  '${b.qty > 0 ? ' · ${b.qty} pc' : ''}${b.grossWeight > 0 ? ' · gross ${pGrams(b.grossWeight)}' : ''}'
                  '${b.netWeight > 0 ? ' · net ${pGrams(b.netWeight)}' : ''}',
                  style: kitBody(12.5),
                ),
                if (b.accountsRemarks.isNotEmpty) Text('Accounts: ${b.accountsRemarks}', style: kitBody(12.5)),
                const SizedBox(height: 8),
                PPhotoStrip(b.photoIds, size: 56),
                const SizedBox(height: 4),
                Wrap(spacing: 8, children: [
                  if (s.canWork && b.accountsStatus != 'approved' && !b.verified)
                    FilledButton(
                      key: Key('bill_verify_${b.id}'),
                      onPressed: () => pDone(context, s.verifyBill(b.id, true), ok: 'Verified. Sent to accounts.'),
                      child: const Text('Bill verified'),
                    ),
                  if (s.canApprove && b.verified && b.accountsStatus == 'pending') ...[
                    FilledButton(
                      key: Key('bill_approve_${b.id}'),
                      style: FilledButton.styleFrom(backgroundColor: AppColors.ragGreen),
                      onPressed: () => pDone(context, s.billAccounts(b.id, approve: true), ok: 'Approved.'),
                      child: const Text('Approve'),
                    ),
                    OutlinedButton(
                      key: Key('bill_reject_${b.id}'),
                      onPressed: () async {
                        final t = await pAsk(context, 'Why is it not approved?', go: 'Not approved');
                        if (t != null && context.mounted) pDone(context, s.billAccounts(b.id, approve: false, remarks: t));
                      },
                      child: const Text('Not approved'),
                    ),
                  ],
                ]),
              ]),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

class AddPurchaseBillScreen extends StatefulWidget {
  const AddPurchaseBillScreen({super.key});

  @override
  State<AddPurchaseBillScreen> createState() => _AddPurchaseBillScreenState();
}

class _AddPurchaseBillScreenState extends State<AddPurchaseBillScreen> {
  final _supplier = TextEditingController();
  final _bill = TextEditingController();
  final _qty = TextEditingController();
  final _gross = TextEditingController();
  final _net = TextEditingController();
  final _amount = TextEditingController();
  DateTime _date = DateTime.now();
  List<Uint8List> _photos = [];
  String _inward = '';

  @override
  void dispose() {
    for (final c in [_supplier, _bill, _qty, _gross, _net, _amount]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Fills the bill from a parcel already received.
  void _fromParcel(PurchaseInward p) => setState(() {
        _inward = p.id;
        if (p.isCompany && _supplier.text.trim().isEmpty) _supplier.text = p.companyName;
        _bill.text = p.billNo;
        _date = p.arrivedAt;
        _qty.text = '${p.pieces}';
        _gross.text = p.grossWeight.toStringAsFixed(3);
        _net.text = p.netWeight.toStringAsFixed(3);
      });

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EcosystemProvider>().purchase;
    final billed = s.bills.map((b) => b.inwardId).toSet();
    final parcels = s.inwards.where((p) => p.items.isNotEmpty && !billed.contains(p.id)).toList();
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Add bill', subtitle: 'Bills Update'),
      body: ListView(
        key: const Key('bill_form'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          if (parcels.isNotEmpty)
            pQ(
              'From a parcel (fills the bill in)',
              DropdownButtonFormField<String>(
                key: const Key('bill_parcel'),
                value: _inward.isEmpty ? null : _inward,
                isExpanded: true,
                decoration: pBox('Pick a parcel'),
                items: [for (final p in parcels) DropdownMenuItem(value: p.id, child: Text('${p.title} · ${pDate(p.arrivedAt)}'))],
                onChanged: (v) => _fromParcel(parcels.firstWhere((p) => p.id == v)),
              ),
            ),
          SalePhotoSection(
            title: 'Bill photo',
            keyPrefix: 'bill_photo',
            photos: _photos,
            min: 1,
            max: 6,
            onChanged: (v) => setState(() => _photos = v),
          ),
          const SizedBox(height: 14),
          pQ('Supplier name', TextField(key: const Key('bill_supplier'), controller: _supplier, decoration: pBox('Supplier'))),
          pQ('Bill number', TextField(key: const Key('bill_no'), controller: _bill, decoration: pBox('e.g. 1452'))),
          pQ('Bill date', PDateField('bill_date', _date, (d) => setState(() => _date = d), last: DateTime.now())),
          Row(children: [
            Expanded(
              child: pQ('Quantity', TextField(
                key: const Key('bill_qty'),
                controller: _qty,
                keyboardType: TextInputType.number,
                inputFormatters: pInts,
                decoration: pBox('pcs'),
              )),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: pQ('Amount', TextField(
                key: const Key('bill_amount'),
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: pNums,
                decoration: pBox('0', prefix: '₹ '),
              )),
            ),
          ]),
          Row(children: [
            Expanded(
              child: pQ('Gross weight', TextField(
                key: const Key('bill_gross'),
                controller: _gross,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: pNums,
                decoration: pBox('0.000', suffix: 'g'),
              )),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: pQ('Net weight', TextField(
                key: const Key('bill_net'),
                controller: _net,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: pNums,
                decoration: pBox('0.000', suffix: 'g'),
              )),
            ),
          ]),
          const SizedBox(height: 6),
          FilledButton.icon(
            key: const Key('bill_save'),
            onPressed: () {
              final err = s.addBill(
                supplier: _supplier.text,
                billNo: _bill.text,
                billDate: _date,
                photos: _photos,
                qty: pNum(_qty).toInt(),
                grossWeight: pNum(_gross),
                netWeight: pNum(_net),
                amount: pNum(_amount),
                inwardId: _inward,
              );
              if (pDone(context, err, ok: 'Bill saved. Verify it to send it to accounts.')) Navigator.pop(context);
            },
            icon: const Icon(Icons.check_rounded),
            label: const Text('Save bill'),
          ),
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
            ],
          ),
        ),
      ),
    );
  }
}
