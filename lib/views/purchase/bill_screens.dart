import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/purchase_models.dart';
import '../../providers/ecosystem_provider.dart';
import '../../providers/purchase_store.dart';
import '../../services/firebase_employee_service.dart';
import '../konar_hub/instant_sale_widgets.dart';
import '../shell/role_hub_widgets.dart';
import 'purchase_widgets.dart';

/// Bill Update: bills of completed parcels, Accounts' verification (green),
/// payables and payments. For the Purchase Department, Accounts and the CEO
/// only.

Color billColor(String status) => switch (status) {
      'verified' => AppColors.ragGreen,
      'paid' => const Color(0xFF0F766E),
      'sentBack' => const Color(0xFFDC2626),
      _ => const Color(0xFFD97706),
    };

Widget _locked(String title) => Scaffold(
      key: const Key('bills_locked'),
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(title: title),
      body: const KitEmptyState(
        icon: Icons.lock_outline_rounded,
        title: 'Purchase and Accounts only',
        message: 'Bills and payments are seen only by the Purchase Department, Accounts and the CEO.',
      ),
    );

class BillsScreen extends StatefulWidget {
  /// 'enter', 'accounts', 'payable' or 'paid'.
  final String tab;
  const BillsScreen({super.key, this.tab = ''});

  @override
  State<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends State<BillsScreen> {
  late String _tab = widget.tab;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EcosystemProvider>().purchase;
    if (!s.canSeeBills) return _locked('Bill Update');
    final tabs = {
      'enter': 'To enter (${s.billableParcels.length + s.billsIn('sentBack').length})',
      'accounts': 'With Accounts (${s.billsIn('entered').length})',
      'payable': 'Payable (${s.payables.length})',
      'paid': 'Paid (${s.billsIn('paid').length})',
    };
    final tab = tabs.containsKey(_tab) ? _tab : (s.canVerifyBills && !s.canProcess ? 'accounts' : 'enter');
    final shown = switch (tab) {
      'enter' => s.billsIn('sentBack'),
      'accounts' => s.billsIn('entered'),
      'payable' => s.payables,
      _ => s.billsIn('paid'),
    };
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Bill Update', subtitle: 'Bills, verification and payments'),
      body: ListView(
        key: const Key('bills_screen'),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          const RatesCard(),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final e in tabs.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    key: Key('bills_tab_${e.key}'),
                    label: Text(e.value),
                    selected: tab == e.key,
                    onSelected: (_) => setState(() => _tab = e.key),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 12),
          if (tab == 'payable' && s.payables.isNotEmpty) ...[
            KitCard(
              key: const Key('payable_total'),
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                const Icon(Icons.account_balance_wallet_rounded, color: AppColors.ragGreen),
                const SizedBox(width: 10),
                Expanded(child: Text('To pay vendors', style: kitTitle(14))),
                Text(pPaise(s.payableTotal), style: kitTitle(16)),
              ]),
            ),
            const SizedBox(height: 10),
          ],
          if (tab == 'enter')
            for (final p in s.billableParcels) ...[
              KitCard(
                key: Key('bill_parcel_${p.id}'),
                padding: const EdgeInsets.all(14),
                onTap: () => openHubScreen(context, BillEntryScreen(p.id)),
                child: Row(children: [
                  const Icon(Icons.receipt_long_rounded, color: Color(0xFF7C3AED)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.id, style: kitTitle(14.5)),
                      Text(
                        '${p.title} · bill no. ${p.billNo.isEmpty ? '–' : p.billNo} · completed ${pDate(p.completedAt ?? p.updatedAt)}',
                        style: kitBody(12.5),
                      ),
                    ]),
                  ),
                  const KitPill('Enter bill', Color(0xFF7C3AED)),
                ]),
              ),
              const SizedBox(height: 8),
            ],
          if (shown.isEmpty && (tab != 'enter' || s.billableParcels.isEmpty))
            KitEmptyState(
              icon: Icons.receipt_long_outlined,
              title: 'Nothing here',
              message: switch (tab) {
                'enter' => 'A parcel shows here once all its steps are completed.',
                'accounts' => 'No bills waiting for Accounts.',
                'payable' => 'No verified bills to pay.',
                _ => 'No paid bills yet.',
              },
            ),
          for (final b in shown) ...[BillCard(b), const SizedBox(height: 8)],
        ],
      ),
    );
  }
}

class BillCard extends StatelessWidget {
  final PurchaseBill b;
  const BillCard(this.b, {super.key});

  @override
  Widget build(BuildContext context) => KitCard(
        key: Key('bill_card_${b.id}'),
        padding: const EdgeInsets.all(14),
        onTap: () => openHubScreen(context, BillDetailScreen(b.id)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(b.vendorName, style: kitTitle(14.5), maxLines: 2, overflow: TextOverflow.ellipsis),
                Text('Bill ${b.billNo} · ${pDate(b.billDate)}', style: kitBody(12.5).copyWith(color: AppColors.textDark)),
              ]),
            ),
            const SizedBox(width: 10),
            Text(pPaise(b.amount), style: kitTitle(14.5)),
          ]),
          const SizedBox(height: 4),
          Text(
            '${b.orderType} · parcel ${b.inwardId}'
            '${b.payments.isNotEmpty && !b.isPaid ? ' · balance ${pPaise(b.balance)}' : ''}',
            style: kitBody(12),
          ),
          const SizedBox(height: 8),
          KitPill(b.statusLabel, billColor(b.status), solid: b.isVerified),
          if (b.status == 'sentBack' && b.accountsRemarks.isNotEmpty)
            Text('Accounts: ${b.accountsRemarks}', style: kitBody(12.5).copyWith(color: const Color(0xFFDC2626))),
        ]),
      );
}

/// Today's IBJA rates (per gram) and the diamond rate per carat.
class RatesCard extends StatefulWidget {
  const RatesCard({super.key});

  @override
  State<RatesCard> createState() => _RatesCardState();
}

class _RatesCardState extends State<RatesCard> {
  bool _busy = false;

  Future<void> _refresh() async {
    if (!FirebaseEmployeeService.isFirebaseAvailable) return;
    setState(() => _busy = true);
    String? err;
    try {
      await FirebaseFunctions.instanceFor(region: 'asia-south1').httpsCallable('refreshMetalRates').call();
    } on FirebaseFunctionsException catch (e) {
      err = e.message ?? 'Could not refresh the rates.';
    } catch (e) {
      err = 'Could not refresh the rates.';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    pDone(context, err, ok: 'Rates refreshed.');
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EcosystemProvider>().purchase;
    final r = s.rates;
    String v(String k) => (r.perGram[k] ?? 0) > 0 ? pPaise(r.perGram[k]!) : '–';
    return KitCard(
      key: const Key('rates_card'),
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.trending_up_rounded, color: Color(0xFFB45309)),
          const SizedBox(width: 8),
          Expanded(child: Text("Today's rates (per gram)", style: kitTitle(14.5))),
          if (s.canEnterBills)
            _busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : IconButton(
                    key: const Key('rates_refresh'),
                    tooltip: 'Refresh from IBJA',
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: _refresh,
                  ),
        ]),
        Text(
          r.hasRates
              ? 'IBJA ${r.date == null ? '' : pDate(r.date!)} ${r.session} · without GST'
              : 'Waiting for the rates from IBJA.',
          style: kitBody(12),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 14, runSpacing: 6, children: [
          for (final k in MetalRates.keys)
            Text('$k: ${v(k)}', key: Key('rate_$k'), style: kitBody(13).copyWith(color: AppColors.textDark)),
          Text(
            'Diamond: ${r.diamondPerCarat > 0 ? '${pPaise(r.diamondPerCarat)} / ct' : 'not set'}',
            key: const Key('rate_Diamond'),
            style: kitBody(13).copyWith(color: AppColors.textDark),
          ),
        ]),
        if (s.canEnterBills)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('rate_diamond_set'),
              icon: const Icon(Icons.diamond_outlined, size: 18),
              label: const Text('Set diamond rate (per carat)'),
              onPressed: () async {
                final t = await pAsk(context, 'Diamond rate per carat (₹)', hint: 'e.g. 65000', go: 'Save');
                if (t != null && context.mounted) {
                  pDone(context, s.setDiamondRate(num.tryParse(t.replaceAll(',', '').trim()) ?? 0), ok: 'Diamond rate saved.');
                }
              },
            ),
          ),
      ]),
    );
  }
}

// ---------------------------------------------------------- entry ---

/// One product line being typed.
class _LineForm {
  final String id;
  final String itemId;
  String metal;
  String purity;
  bool rateEdited = false;
  final name = TextEditingController();
  final design = TextEditingController();
  final grams = TextEditingController();
  final stone = TextEditingController();
  final va = TextEditingController();
  final mc = TextEditingController();
  final hallmark = TextEditingController();
  final stoneRate = TextEditingController();
  final rate = TextEditingController();

  _LineForm(BillLine l)
      : id = l.id,
        itemId = l.itemId,
        metal = l.metal,
        purity = l.purity {
    String t(num v) => v == 0 ? '' : '$v';
    name.text = l.name;
    design.text = l.design;
    grams.text = t(l.grams);
    stone.text = t(l.stoneWeight);
    va.text = t(l.vaPercent);
    mc.text = t(l.mcPerGram);
    hallmark.text = t(l.hallmark);
    stoneRate.text = t(l.stonePerGram);
    rate.text = t(l.rate);
  }

  List<TextEditingController> get all => [name, design, grams, stone, va, mc, hallmark, stoneRate, rate];

  BillLine get line => BillLine(
        id: id,
        itemId: itemId,
        metal: metal,
        purity: purity,
        name: name.text.trim(),
        design: design.text.trim(),
        grams: pNum(grams),
        stoneWeight: pNum(stone),
        vaPercent: pNum(va),
        mcPerGram: pNum(mc),
        hallmark: pNum(hallmark),
        stonePerGram: pNum(stoneRate),
        rate: pNum(rate),
      );

  void dispose() {
    for (final c in all) {
      c.dispose();
    }
  }
}

/// Enter (or correct) the bill of a completed parcel: details, then
/// "Product Category" with the price of each product.
class BillEntryScreen extends StatefulWidget {
  final String inwardId;
  const BillEntryScreen(this.inwardId, {super.key});

  @override
  State<BillEntryScreen> createState() => _BillEntryScreenState();
}

class _BillEntryScreenState extends State<BillEntryScreen> {
  int _page = 0;
  final _billNo = TextEditingController();
  final _hsn = TextEditingController();
  late DateTime _billDate;
  late DateTime _delivery;
  String _vendorId = '';
  String _type = '';
  bool? _matched;
  final List<_LineForm> _lines = [];
  List<Uint8List> _photos = [];
  int _added = 0;

  PurchaseStore get _s => context.read<EcosystemProvider>().purchase;

  @override
  void initState() {
    super.initState();
    final s = _s;
    final p = s.inward(widget.inwardId);
    final old = s.billFor(widget.inwardId);
    final today = DateTime.now();
    _billDate = old?.billDate ?? today;
    _delivery = old?.deliveryDate ?? (p?.arrivedAt ?? today);
    _billNo.text = old?.billNo ?? p?.billNo ?? '';
    if (old != null) {
      _vendorId = old.vendorId;
      _type = old.orderType;
      _matched = s.checkBillOrderType(widget.inwardId, _type) == null;
      _hsn.text = old.hsn;
    }
    for (final l in old?.lines ?? s.suggestedLines(widget.inwardId)) {
      _lines.add(_LineForm(l));
    }
  }

  @override
  void dispose() {
    _billNo.dispose();
    _hsn.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  String? _detailsProblem() {
    final p = _s.inward(widget.inwardId);
    if ((p?.billNo ?? '').isEmpty && _billNo.text.trim().isEmpty) return 'Write the bill number.';
    if (_vendorId.isEmpty) return 'Pick the vendor (or add a new one).';
    if (_type.isEmpty) return 'Pick what the purchase is for.';
    if (_matched != true) return PurchaseStore.orderMismatch;
    if (!RegExp(r'^[0-9]{4}([0-9]{2}){0,2}$').hasMatch(_hsn.text.replaceAll(' ', ''))) {
      return 'Write the HSN code (4, 6 or 8 digits, e.g. 7113).';
    }
    return null;
  }

  void _save() {
    String? newId;
    final err = _s.saveBill(
      inwardId: widget.inwardId,
      billNo: _billNo.text,
      billDate: _billDate,
      vendorId: _vendorId,
      deliveryDate: _delivery,
      orderType: _type,
      hsn: _hsn.text,
      lines: [for (final l in _lines) l.line],
      photos: _photos,
      onId: (id) => newId = id,
    );
    if (!pDone(context, err, ok: 'Bill saved. Sent to Accounts to verify.')) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => ChangeNotifierProvider.value(value: context.read<EcosystemProvider>(), child: BillDetailScreen(newId!)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EcosystemProvider>().purchase;
    if (!s.canEnterBills) return _locked('Bill Update');
    final p = s.inward(widget.inwardId);
    if (p == null) {
      return const Scaffold(body: KitEmptyState(icon: Icons.search_off_rounded, title: 'Not found', message: ''));
    }
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(title: _page == 0 ? 'Bill Update' : 'Product Category', subtitle: p.id),
      body: _page == 0 ? _details(s, p) : _products(s),
    );
  }

  Widget _details(PurchaseStore s, PurchaseInward p) {
    final fixedNo = p.billNo.trim().isNotEmpty;
    final old = s.billFor(p.id);
    return ListView(
      key: const Key('bill_form'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        if (old?.status == 'sentBack')
          KitCard(
            padding: const EdgeInsets.all(12),
            child: Text('Sent back by ${old!.accountsByName}: ${old.accountsRemarks}',
                style: kitBody(13).copyWith(color: const Color(0xFFDC2626))),
          ),
        pQ(
          'Bill number',
          TextField(
            key: const Key('bill_no'),
            controller: _billNo,
            readOnly: fixedNo,
            decoration: pBox(fixedNo ? '' : 'Not entered at the docket step: write it').copyWith(
              helperText: fixedNo ? 'From the docket & bill step' : null,
            ),
          ),
        ),
        pQ('Bill date', PDateField('bill_date', _billDate, (d) => setState(() => _billDate = d), last: DateTime.now())),
        pQ(
          'Vendor',
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DropdownButtonFormField<String>(
              key: const Key('bill_vendor'),
              value: s.vendors.any((v) => v.id == _vendorId) ? _vendorId : null,
              isExpanded: true,
              decoration: pBox(s.vendors.isEmpty ? 'No vendors yet: add one' : 'Pick the vendor'),
              items: [
                for (final v in s.vendors)
                  DropdownMenuItem(value: v.id, child: Text('${v.name} · ${v.gstNo}', overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _vendorId = v ?? ''),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('vendor_add'),
                icon: const Icon(Icons.add_business_rounded, size: 18),
                label: const Text('Add new vendor'),
                onPressed: () async {
                  final id = await Navigator.push<String>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ChangeNotifierProvider.value(
                          value: context.read<EcosystemProvider>(), child: const VendorFormScreen()),
                    ),
                  );
                  if (id != null && mounted) setState(() => _vendorId = id);
                },
              ),
            ),
          ]),
        ),
        pQ('Delivery date', PDateField('bill_delivery', _delivery, (d) => setState(() => _delivery = d), last: DateTime.now())),
        pQ(
          'Purchase for',
          PChips('bill_type', PurchaseBill.orderTypes, _type, (t) {
            setState(() {
              _type = t;
              _matched = s.checkBillOrderType(p.id, t) == null;
            });
          }),
        ),
        if (_matched == false)
          Container(
            key: const Key('bill_type_error'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFEE2E2),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFCA5A5)),
            ),
            child: Row(children: [
              const Icon(Icons.error_outline_rounded, color: Color(0xFFDC2626)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(PurchaseStore.orderMismatch,
                    style: kitBody(13).copyWith(color: const Color(0xFF991B1B), fontWeight: FontWeight.w600)),
              ),
            ]),
          ),
        if (_matched == true) ...[
          pQ(
            'HSN code',
            TextField(
              key: const Key('bill_hsn'),
              controller: _hsn,
              keyboardType: TextInputType.number,
              inputFormatters: pInts,
              maxLength: 8,
              decoration: pBox('e.g. 7113'),
            ),
          ),
          FilledButton.icon(
            key: const Key('bill_next'),
            onPressed: () {
              if (pDone(context, _detailsProblem())) setState(() => _page = 1);
            },
            icon: const Icon(Icons.arrow_forward_rounded),
            label: const Text('Next'),
          ),
        ],
      ],
    );
  }

  Widget _products(PurchaseStore s) {
    final total = _lines.fold<num>(0, (t, l) => t + l.line.total);
    return ListView(
      key: const Key('bill_products'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        Text('Each product: metal, name, design, grams, stone, VA, making charge, hallmark and stone rate. '
            "The rate is today's IBJA rate (change it if the vendor billed another rate).", style: kitBody(12.5)),
        const SizedBox(height: 10),
        for (var i = 0; i < _lines.length; i++) ...[
          _LineCard(
            index: i,
            form: _lines[i],
            rates: s.rates,
            onChanged: () => setState(() {}),
            onRemove: () => setState(() => _lines.removeAt(i).dispose()),
          ),
          const SizedBox(height: 10),
        ],
        OutlinedButton.icon(
          key: const Key('line_add'),
          onPressed: () => setState(() {
            _added++;
            _lines.add(_LineForm(BillLine(id: 'NEW$_added', rate: s.rates.rateFor('Gold', '22K'))));
          }),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add product'),
        ),
        const SizedBox(height: 14),
        SalePhotoSection(
          title: 'Bill photo',
          keyPrefix: 'bill_photo',
          photos: _photos,
          min: 0,
          max: 4,
          onChanged: (v) => setState(() => _photos = v),
        ),
        const SizedBox(height: 14),
        KitCard(
          key: const Key('bill_total'),
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Expanded(child: Text('Bill total (${_lines.length} products)', style: kitTitle(15))),
            Text(pPaise(total), style: kitTitle(17)),
          ]),
        ),
        const SizedBox(height: 12),
        Row(children: [
          OutlinedButton(onPressed: () => setState(() => _page = 0), child: const Text('Back')),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton.icon(
              key: const Key('bill_save'),
              onPressed: _save,
              icon: const Icon(Icons.check_rounded),
              label: const Text('Save bill'),
            ),
          ),
        ]),
      ],
    );
  }
}

class _LineCard extends StatelessWidget {
  final int index;
  final _LineForm form;
  final MetalRates rates;
  final VoidCallback onChanged;
  final VoidCallback onRemove;
  const _LineCard({
    required this.index,
    required this.form,
    required this.rates,
    required this.onChanged,
    required this.onRemove,
  });

  void _setRate() {
    if (form.rateEdited) return;
    final r = rates.rateFor(form.metal, form.purity);
    form.rate.text = r > 0 ? '$r' : '';
  }

  Widget _num(String key, String label, TextEditingController c, {String? suffix, String? prefix}) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: TextField(
          key: Key('line_${index}_$key'),
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: pNums,
          onChanged: (_) {
            if (key == 'rate') form.rateEdited = true;
            onChanged();
          },
          decoration: pBox(label, suffix: suffix, prefix: prefix).copyWith(labelText: label),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final l = form.line;
    Widget row(String a, String b, {bool bold = false}) => Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Row(children: [
            Expanded(child: Text(a, style: kitBody(12.5))),
            Text(b, style: (bold ? kitTitle(14) : kitBody(12.5)).copyWith(color: AppColors.textDark)),
          ]),
        );
    return KitCard(
      key: Key('line_card_$index'),
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Product ${index + 1}', style: kitTitle(14.5))),
          IconButton(
            key: Key('line_${index}_remove'),
            tooltip: 'Remove',
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: onRemove,
          ),
        ]),
        PChips('line_${index}_metal', BillLine.metals, form.metal, (m) {
          form.metal = m;
          _setRate();
          onChanged();
        }),
        if (form.metal == 'Gold') ...[
          const SizedBox(height: 8),
          PChips('line_${index}_purity', BillLine.goldPurities, form.purity, (p) {
            form.purity = p;
            _setRate();
            onChanged();
          }),
        ],
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: TextField(
            key: Key('line_${index}_name'),
            controller: form.name,
            onChanged: (_) => onChanged(),
            decoration: pBox('Chain, Ring ...').copyWith(labelText: '1. Name of the jewellery'),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: TextField(
            key: Key('line_${index}_design'),
            controller: form.design,
            onChanged: (_) => onChanged(),
            decoration: pBox('Design name').copyWith(labelText: '2. Design name'),
          ),
        ),
        _num('grams', '3. Grams', form.grams, suffix: 'g'),
        _num('stone', '4. Stone weight (if any)', form.stone, suffix: 'g'),
        row('5. Net weight (grams − stone)', pGrams(l.netWeight)),
        Row(children: [
          Expanded(child: _num('va', '6. VA', form.va, suffix: '%')),
          const SizedBox(width: 10),
          Expanded(child: _num('mc', 'MC per gram', form.mc, prefix: '₹ ')),
        ]),
        _num('hallmark', '7. Hallmark', form.hallmark, prefix: '₹ '),
        _num('stone_rate', '8. Stone per gram', form.stoneRate, prefix: '₹ '),
        _num('rate', '${l.rateKey} rate per gram', form.rate, prefix: '₹ '),
        const SizedBox(height: 10),
        const Divider(height: 1),
        const SizedBox(height: 6),
        row('VA weight (net × ${l.vaPercent}%)', pGrams(l.vaWeight)),
        row('Net weight with VA', pGrams(l.weightWithVa)),
        row('Metal value (× ${pPaise(l.rate)})', pPaise(l.metalValue)),
        row('Making charge (net × ${pPaise(l.mcPerGram)})', pPaise(l.makingCharge)),
        if (l.hallmark > 0) row('Hallmark', pPaise(l.hallmark)),
        if (l.stoneValue > 0) row('Stone (${pGrams(l.stoneWeight)} × ${pPaise(l.stonePerGram)})', pPaise(l.stoneValue)),
        Container(
          key: Key('line_${index}_total'),
          child: row('Product total', pPaise(l.total), bold: true),
        ),
      ]),
    );
  }
}

// --------------------------------------------------------- vendors ---

class VendorFormScreen extends StatefulWidget {
  const VendorFormScreen({super.key});

  @override
  State<VendorFormScreen> createState() => _VendorFormScreenState();
}

class _VendorFormScreenState extends State<VendorFormScreen> {
  final _name = TextEditingController();
  final _gst = TextEditingController();
  final _address = TextEditingController();
  final _mobile = TextEditingController();

  @override
  void dispose() {
    for (final c in [_name, _gst, _address, _mobile]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: const MnAppBar(title: 'Add new vendor'),
        body: ListView(
          key: const Key('vendor_form'),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
          children: [
            pQ('Vendor name', TextField(key: const Key('vendor_name'), controller: _name, decoration: pBox('e.g. Sri Ganesh Jewellers'))),
            pQ(
              'GST No.',
              TextField(
                key: const Key('vendor_gst'),
                controller: _gst,
                textCapitalization: TextCapitalization.characters,
                maxLength: 15,
                decoration: pBox('e.g. 33ABCDE1234F1Z5'),
              ),
            ),
            pQ(
              'Vendor address',
              TextField(key: const Key('vendor_address'), controller: _address, maxLines: 3, minLines: 2, decoration: pBox('Address')),
            ),
            pQ(
              'Mobile number',
              TextField(
                key: const Key('vendor_mobile'),
                controller: _mobile,
                keyboardType: TextInputType.phone,
                inputFormatters: pInts,
                maxLength: 10,
                decoration: pBox('10-digit number'),
              ),
            ),
            FilledButton.icon(
              key: const Key('vendor_save'),
              onPressed: () {
                String? id;
                final err = context.read<EcosystemProvider>().purchase.addVendor(
                      name: _name.text,
                      gstNo: _gst.text,
                      address: _address.text,
                      mobile: _mobile.text,
                      onId: (x) => id = x,
                    );
                if (pDone(context, err, ok: 'Vendor saved.')) Navigator.pop(context, id);
              },
              icon: const Icon(Icons.check_rounded),
              label: const Text('Save vendor'),
            ),
          ],
        ),
      );
}

// ---------------------------------------------------------- detail ---

class BillDetailScreen extends StatelessWidget {
  final String billId;
  const BillDetailScreen(this.billId, {super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EcosystemProvider>().purchase;
    if (!s.canSeeBills) return _locked('Bill');
    final b = s.bill(billId);
    if (b == null) {
      return const Scaffold(
          body: KitEmptyState(icon: Icons.search_off_rounded, title: 'Bill not found', message: 'It may have been removed.'));
    }
    final me = context.read<EcosystemProvider>().currentEmployee;
    // Label on the left, value on the right; a thin line between rows.
    var first = true;
    Widget kv(String k, String v) {
      final top = first;
      first = false;
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          border: top ? null : const Border(top: BorderSide(color: Color(0xFFF1E7EA))),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 5, child: Text(k, style: kitBody(13))),
          const SizedBox(width: 12),
          Expanded(
            flex: 7,
            child: Text(v,
                textAlign: TextAlign.right,
                style: kitBody(13.5).copyWith(color: AppColors.textDark, fontWeight: FontWeight.w600)),
          ),
        ]),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(title: 'Bill ${b.billNo}', subtitle: b.vendorName),
      body: ListView(
        key: const Key('bill_detail'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          KitCard(
            key: const Key('bill_status'),
            padding: const EdgeInsets.all(14),
            borderColor: b.isVerified ? AppColors.ragGreen : null,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(pPaise(b.amount), style: kitTitle(20))),
                KitPill(b.statusLabel, billColor(b.status), solid: true),
              ]),
              if (b.payments.isNotEmpty) Text('Paid ${pPaise(b.paid)} · balance ${pPaise(b.balance)}', style: kitBody(13)),
              if (b.accountsByName.isNotEmpty)
                Text(
                  '${b.status == 'sentBack' ? 'Sent back' : 'Verified'} by ${b.accountsByName}'
                  '${b.accountsAt == null ? '' : ' on ${pDate(b.accountsAt!)}'}'
                  '${b.accountsRemarks.isEmpty ? '' : ': ${b.accountsRemarks}'}',
                  style: kitBody(12.5),
                ),
            ]),
          ),
          const SizedBox(height: 10),
          KitCard(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              kv('Parcel', b.inwardId),
              kv('Bill no.', b.billNo),
              kv('Bill date', pDate(b.billDate)),
              kv('Vendor', b.vendorName),
              if (b.vendorGst.isNotEmpty) kv('GST', b.vendorGst),
              if (s.vendor(b.vendorId) case final v?) ...[
                kv('Address', v.address),
                kv('Mobile', v.mobile),
              ],
              kv('Delivery date', pDate(b.deliveryDate)),
              kv('Purchase for', b.orderType),
              kv('HSN code', b.hsn),
              kv('Rates', '${b.rateSource.isEmpty ? 'Typed' : b.rateSource} ${b.rateDate == null ? '' : pDate(b.rateDate!)}'),
              kv('Entered by', '${b.createdByName} · ${pDate(b.createdAt)}'),
            ]),
          ),
          const SizedBox(height: 14),
          const MnSectionTitle('Product Category'),
          const SizedBox(height: 8),
          for (final l in b.lines) ...[
            KitCard(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('${l.name} · ${l.design}', style: kitTitle(14))),
                  Text(pPaise(l.total), style: kitTitle(14)),
                ]),
                Text(
                  '${l.metal == 'Gold' ? 'Gold ${l.purity}' : l.metal} · ${pGrams(l.grams)}'
                  '${l.stoneWeight > 0 ? ' − stone ${pGrams(l.stoneWeight)}' : ''} = net ${pGrams(l.netWeight)}',
                  style: kitBody(12.5),
                ),
                Text(
                  'VA ${l.vaPercent}% → ${pGrams(l.weightWithVa)} × ${pPaise(l.rate)} = ${pPaise(l.metalValue)}',
                  style: kitBody(12.5),
                ),
                Text(
                  'MC ${pPaise(l.makingCharge)}'
                  '${l.hallmark > 0 ? ' · hallmark ${pPaise(l.hallmark)}' : ''}'
                  '${l.stoneValue > 0 ? ' · stone ${pPaise(l.stoneValue)}' : ''}',
                  style: kitBody(12.5),
                ),
              ]),
            ),
            const SizedBox(height: 8),
          ],
          if (b.photoIds.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Bill photo', style: kitTitle(13.5)),
            const SizedBox(height: 6),
            PPhotoStrip(b.photoIds, size: 64),
          ],
          if (b.payments.isNotEmpty) ...[
            const SizedBox(height: 14),
            const MnSectionTitle('Payments'),
            const SizedBox(height: 8),
            for (final p in b.payments) ...[
              KitCard(
                key: Key('payment_${p.id}'),
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${pPaise(p.amount)} · ${p.mode}', style: kitTitle(14)),
                  Text('${pDate(p.paidOn)}${p.reference.isEmpty ? '' : ' · ref. ${p.reference}'} · by ${p.byName}',
                      style: kitBody(12.5)),
                  const SizedBox(height: 6),
                  PPhotoStrip(p.proofIds, size: 56),
                ]),
              ),
              const SizedBox(height: 8),
            ],
          ],
          const SizedBox(height: 14),
          if (s.canVerifyBills && b.status == 'entered') ...[
            FilledButton.icon(
              key: const Key('bill_verify'),
              style: FilledButton.styleFrom(backgroundColor: AppColors.ragGreen),
              onPressed: b.createdBy == me.id && !me.isCeo
                  ? null
                  : () => pDone(context, s.verifyBill(b.id), ok: 'Verified. It is now payable.'),
              icon: const Icon(Icons.verified_rounded),
              label: const Text('Verified'),
            ),
            if (b.createdBy == me.id && !me.isCeo)
              Text('You entered this bill: someone else in Accounts (or the CEO) verifies it.', style: kitBody(12)),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('bill_send_back'),
              onPressed: () async {
                final t = await pAsk(context, 'What is wrong on this bill?', go: 'Send back');
                if (t != null && context.mounted) pDone(context, s.sendBackBill(b.id, t), ok: 'Sent back to Purchase.');
              },
              icon: const Icon(Icons.undo_rounded),
              label: const Text('Send back to Purchase'),
            ),
          ],
          if (s.canEnterBills && b.status == 'sentBack')
            FilledButton.icon(
              key: const Key('bill_edit'),
              onPressed: () => openHubScreen(context, BillEntryScreen(b.inwardId)),
              icon: const Icon(Icons.edit_rounded),
              label: const Text('Correct and send again'),
            ),
          if (s.canVerifyBills && b.isPayable)
            FilledButton.icon(
              key: const Key('bill_pay'),
              onPressed: () => openHubScreen(context, BillPaymentScreen(b.id)),
              icon: const Icon(Icons.payments_rounded),
              label: Text('Record payment (${pPaise(b.balance)} due)'),
            ),
          if (s.canDeleteAny) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              key: const Key('bill_delete'),
              onPressed: () async {
                final ok = await pConfirmDelete(
                    context,
                    'bill',
                    'Bill ${b.billNo} (${b.vendorName}): the parcel goes back to "To enter".'
                        '${b.payments.isEmpty ? '' : ' Its ${b.payments.length} payment record(s) go too.'}');
                if (ok && context.mounted && pDone(context, s.deleteBill(b.id), ok: 'Bill removed.')) {
                  Navigator.pop(context);
                }
              },
              icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFDC2626)),
              label: const Text('Remove bill', style: TextStyle(color: Color(0xFFDC2626))),
            ),
          ],
        ],
      ),
    );
  }
}

// --------------------------------------------------------- payment ---

class BillPaymentScreen extends StatefulWidget {
  final String billId;
  const BillPaymentScreen(this.billId, {super.key});

  @override
  State<BillPaymentScreen> createState() => _BillPaymentScreenState();
}

class _BillPaymentScreenState extends State<BillPaymentScreen> {
  final _amount = TextEditingController();
  final _ref = TextEditingController();
  DateTime _on = DateTime.now();
  String _mode = BillPayment.modes.first;
  List<Uint8List> _proof = [];

  @override
  void initState() {
    super.initState();
    final b = context.read<EcosystemProvider>().purchase.bill(widget.billId);
    if (b != null) _amount.text = b.balance.toStringAsFixed(2);
  }

  @override
  void dispose() {
    _amount.dispose();
    _ref.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EcosystemProvider>().purchase;
    final b = s.bill(widget.billId);
    if (!s.canVerifyBills || b == null) return _locked('Payment');
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(title: 'Record payment', subtitle: '${b.vendorName} · bill ${b.billNo}'),
      body: ListView(
        key: const Key('pay_form'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          Text('Balance due: ${pPaise(b.balance)}', style: kitTitle(15)),
          const SizedBox(height: 10),
          pQ(
            'Amount paid',
            TextField(
              key: const Key('pay_amount'),
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: pNums,
              decoration: pBox('0.00', prefix: '₹ '),
            ),
          ),
          pQ('Paid on', PDateField('pay_date', _on, (d) => setState(() => _on = d), first: b.billDate, last: DateTime.now())),
          pQ('Paid by', PChips('pay_mode', BillPayment.modes, _mode, (m) => setState(() => _mode = m))),
          if (_mode != 'Cash')
            pQ(
              _mode == 'Cheque' ? 'Cheque number' : 'Transaction / UTR number',
              TextField(key: const Key('pay_ref'), controller: _ref, decoration: pBox('Reference')),
            ),
          SalePhotoSection(
            title: 'Payment proof (screenshot or receipt)',
            keyPrefix: 'pay_proof',
            photos: _proof,
            min: 1,
            max: 2,
            onChanged: (v) => setState(() => _proof = v),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const Key('pay_save'),
            onPressed: () {
              final err = s.addPayment(
                b.id,
                amount: pNum(_amount),
                paidOn: _on,
                mode: _mode,
                reference: _ref.text,
                proof: _proof,
              );
              if (pDone(context, err, ok: 'Payment saved.')) Navigator.pop(context);
            },
            icon: const Icon(Icons.check_rounded),
            label: const Text('Save payment'),
          ),
        ],
      ),
    );
  }
}
