import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/instant_sale_model.dart';
import '../../models/konar_models.dart';
import '../../providers/ecosystem_provider.dart';
import '../../providers/konar_store.dart';
import '../shell/role_hub_widgets.dart';
import 'online_team_hub.dart';

/// The sales and scheme joinings typed on the Instant Sale page and whether
/// each reached the sheet (each month on its own tab).
class InstantSaleScreen extends StatefulWidget {
  /// 0: sales, 1: schemes.
  final int initialTab;
  const InstantSaleScreen({super.key, this.initialTab = 0});

  @override
  State<InstantSaleScreen> createState() => _InstantSaleScreenState();
}

class _InstantSaleScreenState extends State<InstantSaleScreen> {
  late int _tab = widget.initialTab;

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final k = eco.konar;
    final now = DateTime.now();
    final thisMonth = DateTime(now.year, now.month);
    final mon = konarMonths[now.month - 1];
    final sales = _tab == 0;
    final monthSales = k.salesIn(thisMonth);
    final (grams, amount) = k.schemeTotalsIn(thisMonth);
    final failedSales = k.instantSales.where((s) => s.sheetFailed).toList();
    final failedSchemes = k.instantSchemes.where((s) => s.sheetFailed).toList();
    final failed = sales ? failedSales.length : failedSchemes.length;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Instant Sale', subtitle: "Straight to this month's sheet"),
      floatingActionButton: k.canAddInstantSale
          ? FloatingActionButton.extended(
              key: Key(sales ? 'instant_sale_add' : 'instant_scheme_add'),
              heroTag: null,
              onPressed: () =>
                  openHubScreen(context, sales ? const InstantSaleFormScreen() : const InstantSchemeFormScreen()),
              icon: const Icon(Icons.add_rounded),
              label: Text(sales ? 'Add a sale' : 'Add a scheme'),
            )
          : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
        children: [
          KitChoiceChips(
            key: const Key('instant_tabs'),
            labels: const ['Sales', 'Schemes'],
            selected: _tab,
            counts: [k.instantSales.length, k.instantSchemes.length],
            onSelected: (i) => setState(() => _tab = i),
          ),
          const SizedBox(height: 12),
          if (sales)
            KitMiniStatRow([
              KitMiniStat(value: '${monthSales.length}', label: '$mon sales', color: const Color(0xFF059669)),
              KitMiniStat(
                  value: konarNumber(monthSales.fold<num>(0, (s, x) => s + x.saleValue), unit: '₹'),
                  label: 'Value',
                  color: AppColors.primary),
            ])
          else
            KitMiniStatRow([
              KitMiniStat(value: '${grams.toStringAsFixed(3)} g', label: '$mon deposits', color: const Color(0xFFD97706)),
              KitMiniStat(value: konarNumber(amount, unit: '₹'), label: 'Monthly schemes', color: AppColors.primary),
            ]),
          if (failed > 0) ...[
            const SizedBox(height: 10),
            HubAlertBanner(
              icon: Icons.sync_problem_rounded,
              color: const Color(0xFFDC2626),
              title: '$failed ${sales ? 'sale' : 'scheme'}${failed == 1 ? '' : 's'} not on the sheet yet',
              subtitle: 'Saved in the app. Tap "Try again" on each.',
              actionLabel: 'Retry all',
              onAction: () {
                if (sales) {
                  for (final s in failedSales) {
                    k.retrySaleSheet(s.id);
                  }
                } else {
                  for (final s in failedSchemes) {
                    k.retrySchemeSheet(s.id);
                  }
                }
              },
            ),
          ],
          const SizedBox(height: 14),
          KitSectionHeader(sales ? 'Sales' : 'Schemes', subtitle: 'Newest first'),
          const SizedBox(height: 8),
          if (sales && k.instantSales.isEmpty)
            const KitEmptyState(
                icon: Icons.point_of_sale_rounded, title: 'No sale yet', message: 'Tap "Add a sale" after billing.'),
          if (!sales && k.instantSchemes.isEmpty)
            const KitEmptyState(
                icon: Icons.savings_rounded, title: 'No scheme yet', message: 'Tap "Add a scheme" when someone joins.'),
          if (sales)
            for (final s in k.instantSales.take(100))
              _RecordCard(
                id: s.id,
                kind: 'sale',
                title: '${s.product} · ${s.brand}',
                value: konarNumber(s.saleValue, unit: '₹'),
                line: 'Bill ${s.billNo} · ${s.billDate.day} ${konarMonths[s.billDate.month - 1]} · ${s.handledByName}'
                    ' · ${s.platform} · '
                    '${s.incentivePct == null ? 'scheme' : '${InstantSale.pctText(s.incentivePct!)} = ₹${s.earn}'}',
                status: s.sheetStatus,
                tab: s.sheetTab,
                row: s.sheetRow,
                error: s.sheetError,
                onRetry: () => k.retrySaleSheet(s.id),
              )
          else
            for (final s in k.instantSchemes.take(100))
              _RecordCard(
                id: s.id,
                kind: 'scheme',
                title: s.scheme,
                value: s.isDeposit ? '${s.grams.toStringAsFixed(3)} g' : konarNumber(s.amount, unit: '₹'),
                line: '${s.billNo} · ${s.date.day} ${konarMonths[s.date.month - 1]} · ${s.handledByName}'
                    ' · ${s.payment} · ${s.platform}',
                status: s.sheetStatus,
                tab: s.sheetTab,
                row: s.sheetRow,
                error: s.sheetError,
                onRetry: () => k.retrySchemeSheet(s.id),
              ),
        ],
      ),
    );
  }
}

class _RecordCard extends StatelessWidget {
  final String id;
  final String kind;
  final String title;
  final String value;
  final String line;
  final String status;
  final String tab;
  final int? row;
  final String error;
  final String? Function() onRetry;
  const _RecordCard({
    required this.id,
    required this.kind,
    required this.title,
    required this.value,
    required this.line,
    required this.status,
    required this.tab,
    required this.row,
    required this.error,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      'added' => (
          'On the sheet${tab.isEmpty ? '' : ' · $tab'}${row == null ? '' : ' · row $row'}',
          const Color(0xFF059669)
        ),
      'failed' => ('Not on the sheet', const Color(0xFFDC2626)),
      _ => ('Sending to the sheet…', const Color(0xFFD97706)),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: KitCard(
        key: Key('${kind}_$id'),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(title, style: kitTitle(14))),
                Text(value, style: kitTitle(14)),
              ],
            ),
            const SizedBox(height: 2),
            Text(line, style: kitBody(12)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                KitPill(label, color, key: Key('${kind}_status_$id')),
                if (status == 'failed' && error.isNotEmpty)
                  Text(error, style: kitBody(11.5).copyWith(color: const Color(0xFFDC2626))),
                if (status == 'failed')
                  TextButton.icon(
                    key: Key('${kind}_retry_$id'),
                    onPressed: () {
                      final err = onRetry();
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text(err ?? 'Sending it to the sheet again.')));
                    },
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Try again'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The questions for one sale. Choices are tapped (not typed) wherever the
/// sheet has a fixed set, and the incentive is worked out from the sheet's
/// rules as you go.
class InstantSaleFormScreen extends StatefulWidget {
  const InstantSaleFormScreen({super.key});

  @override
  State<InstantSaleFormScreen> createState() => _InstantSaleFormScreenState();
}

class _InstantSaleFormScreenState extends State<InstantSaleFormScreen> {
  final _bill = TextEditingController();
  final _value = TextEditingController();
  final _product = TextEditingController();
  final _making = TextEditingController();
  final _schemeName = TextEditingController();
  final _schemeValue = TextEditingController();
  final _notes = TextEditingController();

  String _handler = '';
  String _leadId = '';
  String _brand = InstantSale.brands.first;
  DateTime _date = DateTime.now();
  String _metal = 'Gold';
  bool _coin = false;
  String _detail = InstantSale.details.first;
  String _payment = InstantSale.payments.first;
  bool _oldGold = false;
  bool _offer = false;
  String _platform = 'WhatsApp';
  String _saleType = 'One to one';
  String _vaLevel = 'full';
  String _coinTag = '2';
  bool _scheme = false;

  @override
  void initState() {
    super.initState();
    final k = context.read<EcosystemProvider>().konar;
    final me = context.read<EcosystemProvider>().currentEmployee.id;
    final handlers = k.saleHandlers;
    _handler = handlers.any((e) => e.id == me) ? me : (handlers.isEmpty ? '' : handlers.first.id);
    for (final c in [_value, _making, _schemeValue]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_bill, _value, _product, _making, _schemeName, _schemeValue, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  static String platformFor(String source) {
    if (source.startsWith('WhatsApp')) return 'WhatsApp';
    if (InstantSale.platforms.contains(source)) return source;
    if (source == 'Call / Walk-in') return 'Offline';
    return 'Other';
  }

  /// Leads of the person who handled it, still open or converted lately, to
  /// close with this sale.
  List<KonarLead> _leadsFor(KonarStore k) {
    final since = DateTime.now().subtract(const Duration(days: 60));
    final billed = {for (final s in k.instantSales) s.leadId};
    return k.leads
        .where((l) =>
            l.ownerId == _handler &&
            !billed.contains(l.id) &&
            l.label != 'Not Interested' &&
            l.updatedAt.isAfter(since))
        .toList();
  }

  void _pickLead(KonarLead? l) {
    setState(() {
      _leadId = l?.id ?? '';
      if (l == null) return;
      if (InstantSale.brands.contains(l.brand)) _brand = l.brand;
      _platform = platformFor(l.source);
      if (_value.text.trim().isEmpty && l.value > 0) _value.text = '${l.value}';
      if (_product.text.trim().isEmpty && l.requirement.isNotEmpty) _product.text = l.requirement;
    });
  }

  InstantSale _draft(EcosystemProvider eco) => InstantSale(
        id: '',
        billNo: _bill.text.trim(),
        billDate: DateTime(_date.year, _date.month, _date.day),
        brand: _brand,
        saleValue: num.tryParse(_value.text.replaceAll(',', '').trim()) ?? 0,
        metal: _metal,
        isCoin: _coin,
        product: _product.text.trim(),
        detail: _detail,
        payment: _payment,
        oldGold: _oldGold,
        making: _making.text.trim(),
        isOffer: _offer,
        platform: _platform,
        handledById: _handler,
        handledByName: eco.allEmployees.where((e) => e.id == _handler).firstOrNull?.name ?? '',
        saleType: _saleType,
        vaLevel: _vaLevel,
        coinTag: _coinTag,
        isScheme: _scheme,
        schemeName: _schemeName.text.trim(),
        schemeValue: num.tryParse(_schemeValue.text.replaceAll(',', '').trim()) ?? 0,
        leadId: _leadId,
        notes: _notes.text.trim(),
        createdBy: eco.currentEmployee.id,
        createdByName: eco.currentEmployee.name,
        createdAt: DateTime.now(),
      );

  void _submit() {
    final eco = context.read<EcosystemProvider>();
    final err = eco.konar.addInstantSale(_draft(eco));
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err), key: const Key('instant_sale_error')));
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved. Adding it to the sheet now.')));
    Navigator.pop(context);
  }

  Widget _q(String label, Widget child, {Key? key}) => Padding(
        key: key,
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: kitTitle(13)),
            const SizedBox(height: 6),
            child,
          ],
        ),
      );

  Widget _chips(String keyPrefix, List<String> options, String selected, ValueChanged<String> onPick,
          {Map<String, String>? labels}) =>
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final o in options)
            ChoiceChip(
              key: Key('${keyPrefix}_$o'),
              label: Text(labels?[o] ?? o),
              selected: selected == o,
              onSelected: (_) => setState(() => onPick(o)),
            ),
        ],
      );

  InputDecoration _box(String hint, {String? prefix}) => InputDecoration(
        hintText: hint,
        prefixText: prefix,
        isDense: true,
        filled: true,
        fillColor: Colors.white,
        border: const OutlineInputBorder(),
      );

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final k = eco.konar;
    final handlers = k.saleHandlers;
    final leads = _leadsFor(k);
    final d = _draft(eco);
    final p = d.incentivePct;
    final nums = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'New sale', subtitle: 'Fill it in, then Update'),
      body: ListView(
        key: const Key('instant_sale_form'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          _q(
            'Handled by',
            DropdownButtonFormField<String>(
              key: const Key('sale_handler'),
              value: handlers.any((e) => e.id == _handler) ? _handler : null,
              isExpanded: true,
              decoration: _box('Who sold it'),
              items: [
                for (final e in handlers)
                  DropdownMenuItem(value: e.id, child: Text('${e.name} · ${EcosystemProvider.workflowRoleOf(e)}')),
              ],
              onChanged: (v) => setState(() {
                _handler = v ?? '';
                _leadId = '';
              }),
            ),
          ),
          if (leads.isNotEmpty)
            _q(
              'Did this sale close a lead? (fills in the brand, platform and value)',
              DropdownButtonFormField<String>(
                key: const Key('sale_lead'),
                value: _leadId.isEmpty ? '' : _leadId,
                isExpanded: true,
                decoration: _box('No lead'),
                items: [
                  const DropdownMenuItem(value: '', child: Text('No lead')),
                  for (final l in leads)
                    DropdownMenuItem(
                        value: l.id,
                        child: Text('${l.customerName} · ${l.brand} · ${l.source}', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => _pickLead(leads.where((l) => l.id == v).firstOrNull),
              ),
            ),
          _q('Brand', _chips('sale_brand', InstantSale.brands, _brand, (v) => _brand = v)),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _q(
                  'Bill No',
                  TextField(key: const Key('sale_bill'), controller: _bill, decoration: _box('e.g. 1935')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _q(
                  'Bill date',
                  OutlinedButton.icon(
                    key: const Key('sale_date'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44), backgroundColor: Colors.white),
                    onPressed: () async {
                      final now = DateTime.now();
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _date,
                        firstDate: DateTime(now.year - 1),
                        lastDate: now,
                      );
                      if (picked != null) setState(() => _date = picked);
                    },
                    icon: const Icon(Icons.event_rounded, size: 18),
                    label: Text('${_date.day} ${konarMonths[_date.month - 1]} ${_date.year}'),
                  ),
                ),
              ),
            ],
          ),
          _q(
            'Metal',
            Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _chips('sale_metal', InstantSale.metals, _metal, (v) => _metal = v),
                FilterChip(
                  key: const Key('sale_coin'),
                  label: const Text('Coin'),
                  selected: _coin,
                  onSelected: (v) => setState(() => _coin = v),
                ),
              ],
            ),
          ),
          _q(
            'Product',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final x in InstantSale.productPicks[_metal]!)
                      ActionChip(
                        key: Key('sale_product_$x'),
                        label: Text(x),
                        onPressed: () => setState(() {
                          _product.text = x;
                          if (x.toLowerCase().contains('coin')) _coin = true;
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                TextField(
                  key: const Key('sale_product'),
                  controller: _product,
                  decoration: _box('Or type it, e.g. Gold Stud (2)'),
                ),
              ],
            ),
          ),
          _q('Details', _chips('sale_detail', InstantSale.details, _detail, (v) => _detail = v)),
          _q(
            'Sale value (with GST)',
            TextField(
              key: const Key('sale_value'),
              controller: _value,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: nums,
              decoration: _box('Bill total', prefix: '₹ '),
            ),
          ),
          _q(
            _metal == 'Gold' ? 'VA on the bill (%)' : 'MC on the bill (Rs per gram)',
            TextField(
              key: const Key('sale_making'),
              controller: _making,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: nums,
              decoration: _box(_metal == 'Gold' ? 'e.g. 13' : 'e.g. 400', prefix: _metal == 'Gold' ? null : 'Rs. '),
            ),
          ),
          _q(
            'Scheme member?',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _chips('sale_scheme', const ['No', 'Yes'], _scheme ? 'Yes' : 'No', (v) => _scheme = v == 'Yes'),
                if (_scheme) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('sale_scheme_name'),
                          controller: _schemeName,
                          decoration: _box('Scheme, e.g. 11 Scheme'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          key: const Key('sale_scheme_value'),
                          controller: _schemeValue,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: nums,
                          decoration: _box('Scheme amount', prefix: '₹ '),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (!_scheme) ...[
            _q('Sale type', _chips('sale_type', InstantSale.saleTypes, _saleType, (v) => _saleType = v)),
            _q(
              'Offer sale?',
              _chips('sale_offer', const ['No', 'Yes'], _offer ? 'Yes' : 'No', (v) => _offer = v == 'Yes'),
            ),
            if (!_offer && _coin)
              _q('Coin tag', _chips('sale_cointag', InstantSale.coinTags.keys.toList(), _coinTag, (v) => _coinTag = v,
                  labels: InstantSale.coinTags)),
            if (!_offer && !_coin && _saleType == 'One to one')
              _q(
                _metal == 'Gold' ? 'VA kept from the tag' : 'MC kept from the tag',
                _chips('sale_va', InstantSale.vaLevels.keys.toList(), _vaLevel, (v) => _vaLevel = v,
                    labels: InstantSale.vaLevels),
              ),
          ],
          _q(
            'Mode of payment',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _chips('sale_payment', InstantSale.payments, _payment, (v) => _payment = v),
                const SizedBox(height: 4),
                FilterChip(
                  key: const Key('sale_oldgold'),
                  label: const Text('Old gold exchanged'),
                  selected: _oldGold,
                  onSelected: (v) => setState(() => _oldGold = v),
                ),
              ],
            ),
          ),
          _q('Which platform', _chips('sale_platform', InstantSale.platforms, _platform, (v) => _platform = v)),
          _q(
            'Notes (not on the sheet)',
            TextField(key: const Key('sale_notes'), controller: _notes, maxLines: 2, decoration: _box('Anything else')),
          ),
          KitCard(
            key: const Key('sale_preview'),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Worked out for the sheet', style: kitTitle(13)),
                const SizedBox(height: 6),
                Text(
                  p == null
                      ? 'Scheme member: no incentive.'
                      : 'Incentive ${InstantSale.pctText(p)} · without GST ${konarNumber(d.withoutGst, unit: '₹')}'
                          ' · earns ₹${d.earn}',
                  key: const Key('sale_incentive'),
                  style: kitBody(13).copyWith(color: AppColors.textDark),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const Key('sale_update'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: _submit,
            icon: const Icon(Icons.cloud_upload_rounded),
            label: const Text('Update'),
          ),
        ],
      ),
    );
  }
}

/// The questions for one scheme joining (the team's scheme sheet).
class InstantSchemeFormScreen extends StatefulWidget {
  const InstantSchemeFormScreen({super.key});

  @override
  State<InstantSchemeFormScreen> createState() => _InstantSchemeFormScreenState();
}

class _InstantSchemeFormScreenState extends State<InstantSchemeFormScreen> {
  final _bill = TextEditingController();
  final _value = TextEditingController();
  final _notes = TextEditingController();
  String _handler = '';
  String _scheme = InstantScheme.schemes.first;
  DateTime _date = DateTime.now();
  String _payment = InstantScheme.payments.first;
  String _platform = 'WhatsApp';

  @override
  void initState() {
    super.initState();
    final eco = context.read<EcosystemProvider>();
    final handlers = eco.konar.saleHandlers;
    final me = eco.currentEmployee.id;
    _handler = handlers.any((e) => e.id == me) ? me : (handlers.isEmpty ? '' : handlers.first.id);
  }

  @override
  void dispose() {
    for (final c in [_bill, _value, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _deposit => _scheme == InstantScheme.oneTimeDeposit;

  void _submit() {
    final eco = context.read<EcosystemProvider>();
    final v = num.tryParse(_value.text.replaceAll(',', '').trim()) ?? 0;
    final err = eco.konar.addSchemeSale(InstantScheme(
      id: '',
      billNo: _bill.text.trim(),
      date: DateTime(_date.year, _date.month, _date.day),
      scheme: _scheme,
      grams: _deposit ? v : 0,
      amount: _deposit ? 0 : v,
      payment: _payment,
      platform: _platform,
      handledById: _handler,
      handledByName: '',
      notes: _notes.text.trim(),
      createdBy: eco.currentEmployee.id,
      createdByName: eco.currentEmployee.name,
      createdAt: DateTime.now(),
    ));
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err), key: const Key('instant_scheme_error')));
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved. Adding it to the sheet now.')));
    Navigator.pop(context);
  }

  Widget _q(String label, Widget child) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [Text(label, style: kitTitle(13)), const SizedBox(height: 6), child],
        ),
      );

  Widget _chips(String keyPrefix, List<String> options, String selected, ValueChanged<String> onPick) => Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final o in options)
            ChoiceChip(
              key: Key('${keyPrefix}_$o'),
              label: Text(o),
              selected: selected == o,
              onSelected: (_) => setState(() => onPick(o)),
            ),
        ],
      );

  InputDecoration _box(String hint, {String? prefix, String? suffix}) => InputDecoration(
        hintText: hint,
        prefixText: prefix,
        suffixText: suffix,
        isDense: true,
        filled: true,
        fillColor: Colors.white,
        border: const OutlineInputBorder(),
      );

  @override
  Widget build(BuildContext context) {
    final handlers = context.watch<EcosystemProvider>().konar.saleHandlers;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'New scheme', subtitle: 'Fill it in, then Update'),
      body: ListView(
        key: const Key('instant_scheme_form'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          _q(
            'Handled by',
            DropdownButtonFormField<String>(
              key: const Key('scheme_handler'),
              value: handlers.any((e) => e.id == _handler) ? _handler : null,
              isExpanded: true,
              decoration: _box('Who brought them in'),
              items: [
                for (final e in handlers)
                  DropdownMenuItem(value: e.id, child: Text('${e.name} · ${EcosystemProvider.workflowRoleOf(e)}')),
              ],
              onChanged: (v) => setState(() => _handler = v ?? ''),
            ),
          ),
          _q('Scheme', _chips('scheme_type', InstantScheme.schemes, _scheme, (v) => _scheme = v)),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _q(
                  'Bill / receipt No',
                  TextField(key: const Key('scheme_bill'), controller: _bill, decoration: _box('e.g. OGE - 179')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _q(
                  'Date',
                  OutlinedButton.icon(
                    key: const Key('scheme_date'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44), backgroundColor: Colors.white),
                    onPressed: () async {
                      final now = DateTime.now();
                      final picked = await showDatePicker(
                          context: context, initialDate: _date, firstDate: DateTime(now.year - 1), lastDate: now);
                      if (picked != null) setState(() => _date = picked);
                    },
                    icon: const Icon(Icons.event_rounded, size: 18),
                    label: Text('${_date.day} ${konarMonths[_date.month - 1]} ${_date.year}'),
                  ),
                ),
              ),
            ],
          ),
          _q(
            _deposit ? 'Gold deposited (grams)' : 'Scheme amount',
            TextField(
              key: const Key('scheme_value'),
              controller: _value,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              decoration: _deposit ? _box('e.g. 56.000', suffix: 'g') : _box('e.g. 5000', prefix: '₹ '),
            ),
          ),
          _q('Mode of payment', _chips('scheme_payment', InstantScheme.payments, _payment, (v) => _payment = v)),
          _q('Which platform', _chips('scheme_platform', InstantSale.platforms, _platform, (v) => _platform = v)),
          _q('Notes', TextField(key: const Key('scheme_notes'), controller: _notes, maxLines: 2, decoration: _box('Optional'))),
          FilledButton.icon(
            key: const Key('scheme_update'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: _submit,
            icon: const Icon(Icons.cloud_upload_rounded),
            label: const Text('Update'),
          ),
        ],
      ),
    );
  }
}
