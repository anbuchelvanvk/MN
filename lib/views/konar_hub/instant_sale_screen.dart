import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/instant_sale_model.dart';
import '../../models/instant_sale_options.dart';
import '../../models/konar_models.dart';
import '../../providers/ecosystem_provider.dart';
import '../../providers/konar_store.dart';
import '../shell/role_hub_widgets.dart';
import 'instant_sale_detail_screen.dart';
import 'instant_scheme_detail_screen.dart';
import 'instant_sale_settings_screen.dart';
import 'instant_sale_widgets.dart';
import 'online_team_hub.dart';

/// Correct a saved sale's VA (tag and bill %): the incentive and the sheet
/// row are worked out again.
Future<void> fixSaleVa(BuildContext context, KonarStore k, InstantSale s) async {
  final nums = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];
  final tag = TextEditingController(text: InstantSale.vaNotPct(s.actualVa) ? '' : s.actualVa.replaceAll('%', ''));
  final bill = TextEditingController(text: InstantSale.vaNotPct(s.making) ? '' : s.making.replaceAll('%', ''));
  String? err;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Text('Bill ${s.billNo}: correct the VA'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${s.productCell} · ${konarNumber(s.saleValue, unit: '₹')}. Type the VA in %, not rupees.',
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              textInputAction: TextInputAction.next,
              key: const Key('fix_va_tag'),
              controller: tag,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: nums,
              decoration: const InputDecoration(
                labelText: 'Actual VA on the tag',
                suffixText: '%',
                hintText: 'e.g. 18',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              textInputAction: TextInputAction.next,
              key: const Key('fix_va_bill'),
              controller: bill,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: nums,
              decoration: const InputDecoration(labelText: 'VA on the bill', suffixText: '%', hintText: 'e.g. 16'),
            ),
            if (err != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  err!,
                  key: const Key('fix_va_error'),
                  style: const TextStyle(color: Color(0xFFB91C1C)),
                ),
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            key: const Key('fix_va_save'),
            onPressed: () {
              final e = k.correctSaleVa(s.id, actualVa: tag.text, billVa: bill.text);
              if (e != null) return set(() => err = e);
              Navigator.pop(ctx, true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  final now = k.instantSales.firstWhere((x) => x.id == s.id);
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('Bill ${s.billNo}: ${now.incentiveText} = ₹${now.earn}. The sheet row is being updated.')),
  );
}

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
      appBar: MnAppBar(
        title: 'Instant Sale',
        subtitle: "Straight to this month's sheet",
        actions: [
          if (context.watch<EcosystemProvider>().konar.canManage)
            IconButton(
              key: const Key('instant_sale_settings'),
              tooltip: 'Questions and choices',
              icon: const Icon(Icons.tune_rounded),
              onPressed: () =>
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const InstantSaleSettingsScreen())),
            ),
        ],
      ),
      floatingActionButton: k.canAddInstantSale
          ? FloatingActionButton.extended(
              key: Key(sales ? 'instant_sale_add' : 'instant_scheme_add'),
              heroTag: null,
              onPressed: () => sales ? startSale(context) : openHubScreen(context, const InstantSchemeFormScreen()),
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
                color: AppColors.primary,
              ),
            ])
          else
            KitMiniStatRow([
              KitMiniStat(
                value: '${grams.toStringAsFixed(3)} g',
                label: '$mon deposits',
                color: const Color(0xFFD97706),
              ),
              KitMiniStat(
                value: konarNumber(amount, unit: '₹'),
                label: 'Monthly schemes',
                color: AppColors.primary,
              ),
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
              icon: Icons.point_of_sale_rounded,
              title: 'No sale yet',
              message: 'Tap "Add a sale" after billing.',
            ),
          if (!sales && k.instantSchemes.isEmpty)
            const KitEmptyState(
              icon: Icons.savings_rounded,
              title: 'No scheme yet',
              message: 'Tap "Add a scheme" when someone joins.',
            ),
          if (sales)
            for (final s in k.instantSales.take(100)) ...[
              _RecordCard(
                id: s.id,
                kind: 'sale',
                onTap: () => openHubScreen(context, InstantSaleDetailScreen(s.id)),
                title: s.productCell,
                tags: [s.brand, if (s.totalGrams > 0) InstantSale.gramsText(s.totalGrams)].join(' · '),
                value: konarNumber(s.saleValue, unit: '₹'),
                line:
                    'Bill ${s.billNo}${s.lineNo > 1 ? ' (product ${s.lineNo})' : ''} · ${s.billDate.day} ${konarMonths[s.billDate.month - 1]} · ${s.handledByName}'
                    ' · ${s.platform}',
                earn: s.isScheme ? 'Scheme member' : '${s.incentiveText} = ₹${s.earn}',
                earnBad: s.vaNeedsFix,
                status: s.sheetStatus,
                tab: s.sheetTab,
                row: s.sheetRow,
                error: s.sheetError,
                onRetry: () => k.retrySaleSheet(s.id),
                photos: s.photosStatus,
                photosError: s.photosError,
                photoCount: s.billPhotoIds.length + s.productPhotoIds.length,
                onRetryPhotos: () => k.retrySalePhotos(s.id),
              ),
              // Only a VA that cannot be right is flagged here; any sale's VA
              // can be corrected from its details.
              if (s.vaNeedsFix && k.canFixSaleVa(s))
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: OutlinedButton.icon(
                    key: Key('sale_fix_va_${s.id}'),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: s.vaNeedsFix ? const Color(0xFFFEF2F2) : Colors.white,
                      foregroundColor: s.vaNeedsFix ? const Color(0xFFB91C1C) : null,
                    ),
                    icon: Icon(s.vaNeedsFix ? Icons.error_outline_rounded : Icons.edit_rounded, size: 18),
                    label: Text(
                      s.vaNeedsFix
                          ? 'VA typed wrong (${s.actualVa}): correct it'
                          : 'Correct the VA (tag ${s.actualVa.isEmpty ? '-' : '${s.actualVa}%'}, bill ${s.vaText})',
                    ),
                    onPressed: () => fixSaleVa(context, k, s),
                  ),
                ),
              if (s.awaitsDelivery && k.canAddInstantSale)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: OutlinedButton.icon(
                    key: Key('sale_delivered_${s.id}'),
                    style: OutlinedButton.styleFrom(backgroundColor: Colors.white),
                    icon: const Icon(Icons.local_shipping_rounded, size: 18),
                    label: const Text('Customer received it (0.50%)'),
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Customer received it?'),
                          content: Text(
                            'Bill ${s.billNo}: ${s.productCell}. It becomes a one to one sale and earns 0.50%; '
                            'the sheet row is updated.',
                          ),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                            FilledButton(
                              key: const Key('sale_delivered_go'),
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text('Yes, received'),
                            ),
                          ],
                        ),
                      );
                      if (ok != true || !context.mounted) return;
                      final err = k.markSaleDelivered(s.id);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(err ?? 'Updated. The sheet row now shows one to one, 0.50%.')),
                      );
                    },
                  ),
                ),
            ]
          else
            for (final s in k.instantSchemes.take(100))
              _RecordCard(
                id: s.id,
                kind: 'scheme',
                onTap: () => openHubScreen(context, InstantSchemeDetailScreen(s.id)),
                title: s.scheme,
                value: s.isDeposit ? '${s.grams.toStringAsFixed(3)} g' : konarNumber(s.amount, unit: '₹'),
                line: '${s.billNo} · ${s.date.day} ${konarMonths[s.date.month - 1]} · ${s.handledByName}'
                    ' · ${s.payment} · ${s.platform}',
                earn: '${InstantSale.pctText(s.incentivePct)} = ₹${s.earn}',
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
  final String photos;
  final String photosError;
  final int photoCount;
  final String? Function()? onRetryPhotos;
  final VoidCallback? onTap;
  final String tags;
  final String earn;
  final bool earnBad;
  const _RecordCard({
    this.earn = '',
    this.earnBad = false,
    this.onTap,
    this.tags = '',
    this.photos = '',
    this.photosError = '',
    this.photoCount = 0,
    this.onRetryPhotos,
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
          const Color(0xFF059669),
        ),
      'failed' => ('Not on the sheet', const Color(0xFFDC2626)),
      _ => ('Sending to the sheet…', const Color(0xFFD97706)),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: KitCard(
        key: Key('${kind}_$id'),
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(title, style: kitTitle(14.5), maxLines: 2, overflow: TextOverflow.ellipsis)),
                const SizedBox(width: 10),
                Text(value, style: kitTitle(14.5)),
              ],
            ),
            if (tags.isNotEmpty) Text(tags, style: kitBody(12.5).copyWith(color: AppColors.textDark)),
            const SizedBox(height: 2),
            Text(line, style: kitBody(12)),
            if (onTap != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Row(children: [
                  Text('View details',
                      style: kitBody(12).copyWith(color: AppColors.primary, fontWeight: FontWeight.w700)),
                  const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.primary),
                ]),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (earn.isNotEmpty)
                  KitPill(earn, earnBad ? const Color(0xFFDC2626) : const Color(0xFF7C3AED),
                      key: Key('${kind}_earn_$id')),
                KitPill(label, color, key: Key('${kind}_status_$id')),
                if (status == 'failed' && error.isNotEmpty)
                  Text(error, style: kitBody(11.5).copyWith(color: const Color(0xFFDC2626))),
                if (status == 'failed')
                  TextButton.icon(
                    key: Key('${kind}_retry_$id'),
                    onPressed: () {
                      final err = onRetry();
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text(err ?? 'Sending it to the sheet again.')));
                    },
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Try again'),
                  ),
                if (photos.isNotEmpty) ...[
                  KitPill(
                    switch (photos) {
                      'added' => '$photoCount photo${photoCount == 1 ? '' : 's'}',
                      'failed' => 'Photos not in Drive',
                      'waiting' => 'Photos waiting for Drive',
                      _ => 'Sending $photoCount photo${photoCount == 1 ? '' : 's'} to Drive…',
                    },
                    switch (photos) {
                      'added' => const Color(0xFF059669),
                      'failed' => const Color(0xFFDC2626),
                      _ => const Color(0xFFD97706),
                    },
                    key: Key('${kind}_photos_$id'),
                  ),
                  if ((photos == 'failed' || photos == 'waiting') && photosError.isNotEmpty)
                    Text(photosError, style: kitBody(11.5).copyWith(color: const Color(0xFFDC2626))),
                  if ((photos == 'failed' || photos == 'waiting') && onRetryPhotos != null)
                    TextButton.icon(
                      key: Key('${kind}_photos_retry_$id'),
                      onPressed: () {
                        final err = onRetryPhotos!();
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text(err ?? 'Sending the photos again.')));
                      },
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Try again'),
                    ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// "Add a sale": asks whether it is a new bill or another product on a
/// bill already saved; for an existing bill, lists the bills to pick from.
Future<void> startSale(BuildContext context) async {
  final k = context.read<EcosystemProvider>().konar;
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Add the sale to', style: kitTitle(16)),
          const SizedBox(height: 6),
          ListTile(
            key: const Key('sale_start_new'),
            leading: const Icon(Icons.receipt_long_rounded),
            title: const Text('New bill'),
            subtitle: const Text('A new bill number, with one or more products'),
            onTap: () => Navigator.pop(ctx, 'new'),
          ),
          ListTile(
            key: const Key('sale_start_existing'),
            leading: const Icon(Icons.playlist_add_rounded),
            title: const Text('Existing bill'),
            subtitle: const Text('Another product on a bill already saved'),
            onTap: () => Navigator.pop(ctx, 'existing'),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  if (choice == 'new') {
    openHubScreen(context, const InstantSaleFormScreen());
    return;
  }
  final bills = k.recentBills();
  if (bills.isEmpty) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('No bills saved in the last 60 days. Add it as a new bill.')));
    return;
  }
  final picked = await showModalBottomSheet<InstantSale>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _BillPicker(bills: bills, store: k),
  );
  if (picked != null && context.mounted) {
    openHubScreen(context, InstantSaleFormScreen(existingBill: picked));
  }
}

/// The saved bills to add a product to, newest first, with a search by
/// bill number, product or who handled it.
class _BillPicker extends StatefulWidget {
  final List<InstantSale> bills;
  final KonarStore store;
  const _BillPicker({required this.bills, required this.store});

  @override
  State<_BillPicker> createState() => _BillPickerState();
}

class _BillPickerState extends State<_BillPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final shown = widget.bills.where((b) {
      if (q.isEmpty) return true;
      final lines = widget.store.billLines(b.brand, b.billNo);
      return b.billNo.toLowerCase().contains(q) ||
          b.handledByName.toLowerCase().contains(q) ||
          lines.any((l) => l.product.toLowerCase().contains(q));
    }).toList();
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.75,
      child: Column(
        children: [
          Text('Pick the bill', style: kitTitle(16)),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: TextField(
              textInputAction: TextInputAction.next,
              key: const Key('sale_bill_search'),
              decoration: const InputDecoration(
                hintText: 'Search bill no, product or name',
                prefixIcon: Icon(Icons.search_rounded),
                isDense: true,
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          Expanded(
            child: ListView(
              children: [
                for (final b in shown)
                  Builder(
                    builder: (_) {
                      final lines = widget.store.billLines(b.brand, b.billNo);
                      final total = lines.fold<num>(0, (s, x) => s + x.saleValue);
                      return ListTile(
                        key: Key('sale_pick_bill_${b.billNo}'),
                        leading: const Icon(Icons.receipt_rounded),
                        title: Text('Bill ${b.billNo} · ${b.brand}'),
                        subtitle: Text(
                          '${b.billDate.day} ${konarMonths[b.billDate.month - 1]} · ${b.handledByName} · '
                          '${lines.length} product${lines.length == 1 ? '' : 's'}: ${lines.map((l) => l.product).join(', ')}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Text(konarNumber(total, unit: '₹')),
                        onTap: () => Navigator.pop(context, b),
                      );
                    },
                  ),
                if (shown.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: Text('No bill matches.')),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A saved number as it is typed in a box ('' for none, "4.5", "10000").
String _boxText(num v) => v <= 0 ? '' : (v == v.roundToDouble() ? '${v.toInt()}' : '$v');

/// [options] with the [saved] choice too, when it was taken off the list
/// since (an edit must not change it by itself).
List<String> _withSaved(List<String> options, String? saved) =>
    saved == null || saved.isEmpty || options.contains(saved) ? options : [...options, saved];

/// The earliest day a date picker offers: last year, or [d] when older.
DateTime _firstDay(DateTime d) {
  final from = DateTime(DateTime.now().year - 1);
  return d.isBefore(from) ? DateTime(d.year, d.month, d.day) : from;
}

DateTime _lastDay(DateTime d) => d.isAfter(DateTime.now()) ? d : DateTime.now();

/// One product on the bill being typed: its own answers and photos.
class _Line {
  final product = TextEditingController();
  final value = TextEditingController();
  final making = TextEditingController();
  final grams = TextEditingController();
  final gramsEach = TextEditingController();
  final qty = TextEditingController(text: '1');
  final actualVa = TextEditingController();
  final fixedPrice = TextEditingController();
  String metal = 'Gold';

  /// One of InstantSale.kinds; only that kind's rule counts.
  String kind = 'regular';
  bool priceOffer = false;

  /// Silver: 'jewellery' or 'articles'.
  String silverType = 'jewellery';
  bool get coin => kind == 'coin';
  bool get offer => kind == 'offer';
  String detail;
  String weightMode = 'grams';
  String saleType = 'One to one';
  String vaLevel = 'full';
  String coinTag = '2';
  List<Uint8List> photos = const [];

  _Line({required this.detail});

  /// Another product: the same kind of sale as [o] to start with.
  factory _Line.after(_Line o) => _Line(detail: o.detail)
    ..metal = o.metal
    ..saleType = o.saleType
    ..kind = o.kind
    ..priceOffer = o.priceOffer
    ..silverType = o.silverType
    ..vaLevel = o.vaLevel
    ..weightMode = o.weightMode;

  /// A saved product, to change it.
  factory _Line.of(InstantSale s) => _Line(detail: s.detail)
    ..product.text = s.product
    ..value.text = _boxText(s.saleValue)
    ..making.text = s.making.replaceAll('%', '').trim()
    ..actualVa.text = s.actualVa.replaceAll('%', '').trim()
    ..grams.text = _boxText(s.grams)
    ..gramsEach.text = _boxText(s.gramsEach)
    ..qty.text = '${s.quantity}'
    ..fixedPrice.text = _boxText(s.fixedPrice)
    ..metal = s.metal
    ..kind = s.saleKind
    ..priceOffer = s.priceOffer
    ..silverType = s.silverType.isEmpty ? 'jewellery' : s.silverType
    ..weightMode = s.weightMode
    ..saleType = s.saleType
    ..vaLevel = s.vaLevel
    ..coinTag = s.coinTag;

  List<TextEditingController> get controllers => [product, value, making, grams, gramsEach, qty, actualVa, fixedPrice];

  void dispose() {
    for (final c in controllers) {
      c.dispose();
    }
  }
}

/// The questions for one bill. The bill's details (number, date, brand, who
/// handled it, payment, platform, scheme) are asked once; each product on
/// it ("Add another product") has its own answers, photos and incentive,
/// and becomes its own row on the sheet with the same Bill No. With
/// [existingBill] (a saved bill's first product) the products are added to
/// that bill. With [edit] (a saved sale) the same questions, filled in,
/// change that sale; its bill's details change on every product of the
/// bill. Choices are tapped (not typed) wherever the sheet has a fixed
/// set, and the incentive is worked out from the sheet's rules as you go.
class InstantSaleFormScreen extends StatefulWidget {
  final InstantSale? existingBill;
  final InstantSale? edit;
  const InstantSaleFormScreen({super.key, this.existingBill, this.edit});

  @override
  State<InstantSaleFormScreen> createState() => _InstantSaleFormScreenState();
}

class _InstantSaleFormScreenState extends State<InstantSaleFormScreen> {
  final _bill = TextEditingController();
  final _schemeName = TextEditingController();
  final _schemeValue = TextEditingController();
  final _notes = TextEditingController();
  final _extraCtrls = <String, TextEditingController>{};
  final _lines = <_Line>[];

  List<Uint8List> _billPhotos = const [];
  final _answers = <String, String>{};

  String _handler = '';
  String _leadId = '';
  String _brand = InstantSale.brands.first;
  DateTime _date = DateTime.now();
  String _payment = InstantSale.payments.first;
  bool _oldGold = false;
  String _platform = 'WhatsApp';
  bool _scheme = false;

  InstantSale? get _existing => widget.existingBill;
  InstantSale? get _edit => widget.edit;

  /// Whether an optional question is asked. Editing shows them all: what
  /// was saved can always be seen and changed.
  bool _asks(InstantSaleOptions o, String q) => _edit != null ? q != 'lead' : o.asks(q);

  @override
  void initState() {
    super.initState();
    final k = context.read<EcosystemProvider>().konar;
    final me = context.read<EcosystemProvider>().currentEmployee.id;
    final handlers = k.saleHandlers;
    _handler = handlers.any((e) => e.id == me) ? me : (handlers.isEmpty ? '' : handlers.first.id);
    final o = k.saleOptions;
    _brand = o.list('brands').first;
    _payment = o.list('payments').first;
    if (!o.list('platforms').contains(_platform)) _platform = o.list('platforms').first;
    final e = _edit;
    final b = _existing ?? e;
    if (b != null) {
      // The bill's details stay as saved.
      _bill.text = b.billNo;
      _brand = b.brand;
      _date = b.billDate;
      _handler = b.handledById;
      _payment = b.payment;
      _oldGold = b.oldGold;
      _platform = b.platform;
      _scheme = b.isScheme;
      _schemeName.text = b.schemeName;
      _answers.addAll(b.answers);
    }
    if (e != null) {
      _notes.text = e.notes;
      // The scheme amount is kept on the bill's first product.
      _schemeValue.text = _boxText(k.billLines(e.brand, e.billNo).firstOrNull?.schemeValue ?? e.schemeValue);
    }
    _bill.addListener(() => setState(() {}));
    _schemeValue.addListener(() => setState(() {}));
    _addLine(first: true);
  }

  void _addLine({bool first = false}) {
    final o = context.read<EcosystemProvider>().konar.saleOptions;
    final e = _edit;
    final l = _lines.isNotEmpty
        ? _Line.after(_lines.last)
        : e != null
            ? _Line.of(e)
            : _Line(detail: o.list('details').first);
    final b = _existing;
    if (_lines.isEmpty && b != null) {
      l
        ..saleType = b.saleType
        ..kind = b.saleKind == 'offer' ? 'offer' : 'regular';
    }
    for (final c in l.controllers) {
      c.addListener(() => setState(() {}));
    }
    if (first) {
      _lines.add(l);
    } else {
      setState(() => _lines.add(l));
    }
  }

  void _removeLine(int i) {
    final l = _lines.removeAt(i);
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => l.dispose());
  }

  @override
  void dispose() {
    for (final c in [_bill, _schemeName, _schemeValue, _notes, ..._extraCtrls.values]) {
      c.dispose();
    }
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  static num _num(TextEditingController c) => num.tryParse(c.text.replaceAll(',', '').trim()) ?? 0;

  /// Keys: the first product keeps the plain ones ("sale_value"), the next
  /// ones get "_l1", "_l2" ...
  static String _k(int i, String base) => i == 0 ? base : '${base}_l$i';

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
        .where(
          (l) =>
              l.ownerId == _handler &&
              !billed.contains(l.id) &&
              l.label != 'Not Interested' &&
              l.updatedAt.isAfter(since),
        )
        .toList();
  }

  void _pickLead(KonarLead? l) {
    setState(() {
      _leadId = l?.id ?? '';
      if (l == null) return;
      if (context.read<EcosystemProvider>().konar.saleOptions.list('brands').contains(l.brand)) _brand = l.brand;
      _platform = platformFor(l.source);
      final first = _lines.first;
      if (first.value.text.trim().isEmpty && l.value > 0) first.value.text = '${l.value}';
      if (first.product.text.trim().isEmpty && l.requirement.isNotEmpty) first.product.text = l.requirement;
    });
  }

  InstantSale _draft(EcosystemProvider eco, _Line l) => InstantSale(
        id: '',
        billNo: _bill.text.trim(),
        billDate: DateTime(_date.year, _date.month, _date.day),
        brand: _brand,
        saleValue: _num(l.value),
        metal: l.metal,
        isCoin: l.coin,
        product: l.product.text.trim(),
        detail: l.detail,
        payment: _payment,
        oldGold: _oldGold,
        making: l.making.text.trim(),
        isOffer: l.offer,
        platform: _platform,
        handledById: _handler,
        handledByName: eco.allEmployees.where((e) => e.id == _handler).firstOrNull?.name ?? '',
        saleType: l.saleType,
        vaLevel: l.vaLevel,
        coinTag: l.coinTag,
        actualVa: l.metal == 'Gold' && l.kind == 'regular' && _asks(eco.konar.saleOptions, 'making')
            ? l.actualVa.text.trim()
            : '',
        kind: l.kind,
        fixedPrice: l.kind == 'price' || l.metal == 'Silver' ? _num(l.fixedPrice) : 0,
        silverType: l.metal == 'Silver' ? l.silverType : '',
        priceOffer: l.kind == 'price' && l.priceOffer,
        isScheme: _scheme,
        schemeName: _schemeName.text.trim(),
        schemeValue: _num(_schemeValue),
        leadId: _existing == null ? _leadId : '',
        notes: _notes.text.trim(),
        createdBy: eco.currentEmployee.id,
        createdByName: eco.currentEmployee.name,
        createdAt: DateTime.now(),
        weightMode: _asks(eco.konar.saleOptions, 'weight') ? l.weightMode : 'grams',
        grams: l.weightMode == 'grams' ? _num(l.grams) : 0,
        quantity: l.weightMode == 'quantity' ? _num(l.qty).toInt() : 1,
        gramsEach: l.weightMode == 'quantity' ? _num(l.gramsEach) : 0,
        answers: {
          for (final q in eco.konar.saleOptions.questionsFor('sale'))
            if ((_answers[q.label] ?? '').trim().isNotEmpty) q.label: _answers[q.label]!.trim(),
        },
      );

  void _submit() {
    final eco = context.read<EcosystemProvider>();
    final e = _edit;
    if (e != null) {
      final err = eco.konar.editInstantSale(e.id, _draft(eco, _lines.first));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: Key(err == null ? 'instant_sale_edited' : 'instant_sale_error'),
          content: Text(err ?? 'Changes saved. Updating the sheet now.'),
        ),
      );
      if (err == null) Navigator.pop(context);
      return;
    }
    final err = eco.konar.addInstantBill(
      [for (final l in _lines) (_draft(eco, l), l.photos)],
      billPhotos: _billPhotos,
      toExistingBill: _existing != null,
    );
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err), key: const Key('instant_sale_error')));
      return;
    }
    final n = _lines.length;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Saved ${n == 1 ? 'the product' : '$n products'} on bill ${_bill.text.trim()}. '
          'Adding ${n == 1 ? 'it' : 'them'} to the sheet now.',
        ),
      ),
    );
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

  Widget _chips(
    String keyPrefix,
    List<String> options,
    String selected,
    ValueChanged<String> onPick, {
    Map<String, String>? labels,
  }) =>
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

  /// What this product's kind works out to, as the person types.
  static String _ruleText(InstantSale d, {required bool askVa}) {
    num n(String v) => num.tryParse(v.replaceAll('%', '').replaceAll(',', '').trim()) ?? 0;
    if (d.isSilverRule) {
      final share = d.paidShare;
      if (share == null) return 'Write the full price before any discount.';
      final paid = 'Paid ${(share * 100).floor()}% of the full price';
      final jew = d.silverType == 'jewellery';
      if (d.silverOneToOne) {
        return switch (d.paidBand) {
          'full' => '$paid, one to one: ${jew ? '₹20 per gram' : '1.50%'}.',
          'mid' => '$paid (80% to 99%), one to one: ${jew ? '₹5 per gram' : '0.75%'}.',
          _ => '$paid: below 80%, no incentive.',
        };
      }
      if (d.paidBand != 'full') return '$paid: a direct, offer, reference or coin sale needs 100%, so no incentive.';
      if (!jew) return '$paid: 0.25%.';
      return '$paid: ${d.saleKind == 'coin' ? '₹0.25 per gram' : '₹5 per gram'}.';
    }
    switch (d.saleKind) {
      case 'price':
        if (d.fixedPrice <= 0) return 'Write the fixed price.';
        if (!d.atFixedPrice) return 'Below the fixed price: 0%.';
        return d.priceOffer ? 'Full fixed price in offer time: 0.15%.' : 'Full fixed price: 1.50%.';
      case 'reference':
        return "Director's reference: 0.15%.";
      case 'offer':
        return d.saleType == 'One to one' ? 'Offer sale, one to one: 0.15%.' : 'Offer sale, direct: 0.05%.';
      case 'coin':
        if (d.isGold && d.making.trim().isEmpty) return 'Write the VA on the bill.';
        return switch (d.effectiveCoinTag) {
          '2' => 'Coin, tag VA kept at 2%: 0.15%.',
          '1.5' => 'Coin, tag VA 1.9% to 1.5%: 0.05%.',
          _ => 'Coin, below 1.5%: no incentive.',
        };
    }
    if (d.saleType == 'Direct Sale') {
      if (d.detail == 'Ready Stock') return 'Direct sale, ready stock: 0.15%.';
      return 'Direct sale, not ready stock: 0.50% after delivery.';
    }
    if (!d.isGold || !askVa) return 'One to one: ${InstantSale.pctText(d.incentivePct ?? 0)}.';
    if (InstantSale.vaNotPct(d.actualVa) || InstantSale.vaNotPct(d.making)) {
      return 'The VA is a % (e.g. 18), not the rupee value. Check the VA boxes.';
    }
    final a = InstantSale.goldLevel(d.actualVa, d.making);
    if (a == null) return 'Write the actual VA and the VA on the bill.';
    final cut = n(d.actualVa) - n(d.making);
    final c = cut <= 0 ? 'Full tag VA' : 'Reduced by ${InstantSale.pctText(cut.toDouble()).trim()}';
    return switch (a) {
      'full' => '$c: 0.50%.',
      'changed' => '$c (up to 3%): 0.35%.',
      'more' => '$c (3% to 4.5%): 0.15%.',
      _ => '$c (more than 4.5%): marginal sale, 0%.',
    };
  }

  /// The answers for product [i].
  List<Widget> _lineFields(EcosystemProvider eco, int i) {
    final l = _lines[i];
    final o = eco.konar.saleOptions;
    final d = _draft(eco, l);
    final p = d.incentivePct;
    final nums = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];
    final details = _withSaved(o.list('details'), _edit?.detail);
    final picks = o.list(l.metal == 'Gold' ? 'productsGold' : 'productsSilver');
    final bill = _bill.text.trim().isEmpty ? '[Bill No]' : _bill.text.trim();
    return [
      _q(
        'Metal',
        Wrap(
          spacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _chips(_k(i, 'sale_metal'), InstantSale.metals, l.metal, (v) {
              l.metal = v;
              // Silver articles have no coin kind.
              if (v == 'Silver' && l.silverType == 'articles' && l.kind == 'coin') l.kind = 'regular';
            }),
          ],
        ),
      ),
      if (l.metal == 'Silver')
        _q(
          'Silver Jewellery or Silver Articles?',
          _chips(_k(i, 'sale_silver'), InstantSale.silverTypes.keys.toList(), l.silverType, (v) {
            l.silverType = v;
            if (v == 'articles' && l.kind == 'coin') l.kind = 'regular';
          }, labels: InstantSale.silverTypes),
        ),
      if (!_scheme)
        _q(
          'Kind of sale (only this one counts)',
          _chips(
            _k(i, 'sale_kind'),
            [
              for (final k in InstantSale.kinds.keys)
                if ((k != 'offer' || _asks(o, 'offer')) &&
                    !(k == 'coin' && l.metal == 'Silver' && l.silverType == 'articles'))
                  k,
            ],
            l.kind,
            (v) => l.kind = v,
            labels: {...InstantSale.kinds, if (l.metal == 'Silver') 'coin': 'Customized coin'},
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
                for (final x in picks)
                  ActionChip(
                    key: Key('${_k(i, 'sale_product')}_$x'),
                    label: Text(x),
                    onPressed: () => setState(() {
                      l.product.text = x;
                      if (x.toLowerCase().contains('coin')) l.kind = 'coin';
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            TextField(
              textInputAction: TextInputAction.next,
              key: Key(_k(i, 'sale_product')),
              controller: l.product,
              decoration: _box('Or type it, e.g. Gold Stud (2)'),
            ),
          ],
        ),
      ),
      if (_asks(o, 'weight'))
        _q(
          'Weight',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                key: Key(_k(i, 'sale_weight_mode')),
                value: l.weightMode,
                isExpanded: true,
                decoration: _box('How to write the weight'),
                items: const [
                  DropdownMenuItem(value: 'grams', child: Text('Grams (total weight)')),
                  DropdownMenuItem(value: 'quantity', child: Text('Quantity (grams of one × how many)')),
                ],
                onChanged: (v) => setState(() => l.weightMode = v ?? 'grams'),
              ),
              const SizedBox(height: 8),
              if (l.weightMode == 'grams')
                TextField(
                  textInputAction: TextInputAction.next,
                  key: Key(_k(i, 'sale_grams')),
                  controller: l.grams,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: nums,
                  decoration: _box('Total grams, e.g. 8.250'),
                )
              else ...[
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        textInputAction: TextInputAction.next,
                        key: Key(_k(i, 'sale_grams_each')),
                        controller: l.gramsEach,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: nums,
                        decoration: _box('Grams of one piece'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        textInputAction: TextInputAction.next,
                        key: Key(_k(i, 'sale_qty')),
                        controller: l.qty,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        decoration: _box('Quantity'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Total: ${InstantSale.gramsText(d.totalGrams)}',
                  key: Key(_k(i, 'sale_total_grams')),
                  style: kitTitle(13).copyWith(color: AppColors.primary),
                ),
              ],
            ],
          ),
        ),
      if (_asks(o, 'detail'))
        _q(
          'Details',
          _chips(
            _k(i, 'sale_detail'),
            details,
            details.contains(l.detail) ? l.detail : details.first,
            (v) => l.detail = v,
          ),
        ),
      _q(
        'Sale value of this product (with GST)',
        TextField(
          textInputAction: TextInputAction.next,
          key: Key(_k(i, 'sale_value')),
          controller: l.value,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: nums,
          decoration: _box('Value on the bill', prefix: '₹ '),
        ),
      ),
      if (_asks(o, 'making') && l.metal == 'Gold' && l.kind == 'regular')
        _q(
          'Actual VA for the product (on the tag, %)',
          TextField(
            textInputAction: TextInputAction.next,
            key: Key(_k(i, 'sale_actual_va')),
            controller: l.actualVa,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: nums,
            decoration: _box('e.g. 13'),
          ),
        ),
      if (l.metal == 'Silver' && l.kind != 'price' && !_scheme)
        _q(
          'Full price before any discount (₹, with GST)',
          TextField(
            textInputAction: TextInputAction.next,
            key: Key(_k(i, 'sale_full_price')),
            controller: l.fixedPrice,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: nums,
            decoration: _box('The tag price, e.g. 12000', prefix: '₹ '),
          ),
        ),
      if (l.kind == 'price' && !_scheme) ...[
        _q(
          'Fixed price of the product (₹, with GST)',
          TextField(
            textInputAction: TextInputAction.next,
            key: Key(_k(i, 'sale_fixed_price')),
            controller: l.fixedPrice,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: nums,
            decoration: _box('e.g. 25000', prefix: '₹ '),
          ),
        ),
        _q(
          'Offer going on?',
          _chips(
            _k(i, 'sale_price_offer'),
            const ['No', 'Yes'],
            l.priceOffer ? 'Yes' : 'No',
            (v) => l.priceOffer = v == 'Yes',
          ),
        ),
      ],
      if (_asks(o, 'making') && !(l.kind == 'price' || l.kind == 'reference') || (_scheme && _asks(o, 'making')))
        _q(
          l.metal == 'Gold' ? 'VA on the bill (%)' : 'MC on the bill (Rs per gram)',
          TextField(
            textInputAction: TextInputAction.next,
            key: Key(_k(i, 'sale_making')),
            controller: l.making,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: nums,
            decoration: _box(l.metal == 'Gold' ? 'e.g. 13' : 'e.g. 400', prefix: l.metal == 'Gold' ? null : 'Rs. '),
          ),
        ),
      if (!_scheme) ...[
        if (l.kind != 'price' && (l.kind != 'reference' || l.metal == 'Silver'))
          _q(
            l.metal == 'Silver' ? 'Sale type (needed help, support or against order = One to one)' : 'Sale type',
            _chips(_k(i, 'sale_type'), InstantSale.saleTypes, l.saleType, (v) => l.saleType = v),
          ),
        if (l.metal == 'Gold' && l.kind == 'regular' && l.saleType == 'Direct Sale' && l.detail != 'Ready Stock')
          Padding(
            key: Key(_k(i, 'sale_direct_note')),
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(
              'Not ready stock: this direct sale becomes one to one. It earns 0.50% once the customer has the '
              'product (tap "Customer received it" on the sale), nothing until then.',
              style: kitBody(12.5),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            _ruleText(d, askVa: _asks(o, 'making')),
            key: Key(_k(i, 'sale_va_level')),
            style: kitBody(13).copyWith(color: AppColors.textDark),
          ),
        ),
      ],
      if (_edit == null) ...[
        SalePhotoSection(
          title: 'Product photos',
          keyPrefix: _k(i, 'sale_product_photos'),
          photos: l.photos,
          min: 1,
          max: KonarStore.maxProductPhotos,
          onChanged: (v) => setState(() => l.photos = v),
        ),
        const SizedBox(height: 4),
        Text('Saved in the Drive folder as ${bill}_ProductImage.', style: kitBody(11.5)),
      ],
      const SizedBox(height: 10),
      Text(
        p == null && d.perGramRate == null
            ? 'Scheme member: no incentive.'
            : d.perGramRate != null
                ? 'Incentive ${d.incentiveText} × ${InstantSale.gramsText(d.totalGrams)} · earns ₹${d.earn}'
                : 'Incentive ${d.incentiveText} · without GST ${konarNumber(d.withoutGst, unit: '₹')}'
                    ' · earns ₹${d.earn}',
        key: Key(_k(i, 'sale_incentive')),
        style: kitBody(13).copyWith(color: AppColors.textDark),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final k = eco.konar;
    final handlers = k.saleHandlers;
    final leads = _leadsFor(k);
    final nums = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];
    final o = k.saleOptions;
    final e = _edit;
    final brands = _withSaved(o.list('brands'), e?.brand);
    final payments = _withSaved(o.list('payments'), e?.payment);
    final platforms = _withSaved(o.list('platforms'), e?.platform);
    final b = _existing;
    final onBill = e == null ? 1 : k.billLines(e.brand, e.billNo).length;
    final saved = b == null ? const <InstantSale>[] : k.billLines(b.brand, b.billNo);
    final drafts = [for (final l in _lines) _draft(eco, l)];
    final total = drafts.fold<num>(0, (s, d) => s + d.saleValue);
    final earn = drafts.fold<num>(0, (s, d) => s + d.earn);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(
        title: e != null
            ? 'Edit bill ${e.billNo}'
            : b == null
                ? 'New bill'
                : 'Add to bill ${b.billNo}',
        subtitle: e != null
            ? 'Change what is wrong, then Save'
            : b == null
                ? 'Fill it in, then Update'
                : '${b.brand} · ${saved.length} product${saved.length == 1 ? '' : 's'} saved',
      ),
      body: ListView(
        key: const Key('instant_sale_form'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          const IncentiveRulesButton(),
          if (onBill > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Text(
                'This bill has $onBill products. The bill details (down to the notes) change on all of them; the '
                'product details below change only on this one.',
                key: const Key('sale_edit_bill_note'),
                style: kitBody(12.5),
              ),
            ),
          if (b != null)
            KitCard(
              key: const Key('sale_existing_bill_card'),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Bill ${b.billNo} · ${b.brand}', style: kitTitle(15)),
                  const SizedBox(height: 2),
                  Text(
                    '${b.billDate.day} ${konarMonths[b.billDate.month - 1]} ${b.billDate.year} · ${b.handledByName}'
                    ' · ${b.payment} · ${b.platform}',
                    style: kitBody(12.5),
                  ),
                  const SizedBox(height: 6),
                  for (final s in saved)
                    Text(
                      '${s.lineNo}. ${s.productCell} · ${konarNumber(s.saleValue, unit: '₹')}',
                      style: kitBody(12.5),
                    ),
                  const SizedBox(height: 6),
                  Text('The new products go on this bill, under its rows on the sheet.', style: kitBody(11.5)),
                ],
              ),
            )
          else ...[
            _q(
              'Handled by',
              DropdownButtonFormField<String>(
                key: const Key('sale_handler'),
                value: handlers.any((e) => e.id == _handler) || e?.handledById == _handler ? _handler : null,
                isExpanded: true,
                decoration: _box('Who sold it'),
                items: [
                  for (final e in handlers)
                    DropdownMenuItem(value: e.id, child: Text('${e.name} · ${EcosystemProvider.workflowRoleOf(e)}')),
                  if (e != null && !handlers.any((x) => x.id == e.handledById))
                    DropdownMenuItem(value: e.handledById, child: Text(e.handledByName)),
                ],
                onChanged: (v) => setState(() {
                  _handler = v ?? '';
                  _leadId = '';
                }),
              ),
            ),
            if (leads.isNotEmpty && _asks(o, 'lead'))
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
                        child: Text('${l.customerName} · ${l.brand} · ${l.source}', overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => _pickLead(leads.where((l) => l.id == v).firstOrNull),
                ),
              ),
            _q(
              'Brand',
              _chips('sale_brand', brands, brands.contains(_brand) ? _brand : brands.first, (v) => _brand = v),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _q(
                    'Bill No',
                    TextField(
                        textInputAction: TextInputAction.next,
                        key: const Key('sale_bill'),
                        controller: _bill,
                        decoration: _box('e.g. 1935')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _q(
                    'Bill date',
                    OutlinedButton.icon(
                      key: const Key('sale_date'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(44),
                        backgroundColor: Colors.white,
                      ),
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _date,
                          firstDate: _firstDay(_date),
                          lastDate: _lastDay(_date),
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
            if (_asks(o, 'scheme'))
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
                              textInputAction: TextInputAction.next,
                              key: const Key('sale_scheme_name'),
                              controller: _schemeName,
                              decoration: _box('Scheme, e.g. 11 Scheme'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              textInputAction: TextInputAction.next,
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
            if (_asks(o, 'payment') || _asks(o, 'oldGold'))
              _q(
                'Mode of payment',
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_asks(o, 'payment'))
                      _chips(
                        'sale_payment',
                        payments,
                        payments.contains(_payment) ? _payment : payments.first,
                        (v) => _payment = v,
                      ),
                    const SizedBox(height: 4),
                    if (_asks(o, 'oldGold'))
                      FilterChip(
                        key: const Key('sale_oldgold'),
                        label: const Text('Old gold exchanged'),
                        selected: _oldGold,
                        onSelected: (v) => setState(() => _oldGold = v),
                      ),
                  ],
                ),
              ),
            if (_asks(o, 'platform'))
              _q(
                'Which platform',
                _chips(
                  'sale_platform',
                  platforms,
                  platforms.contains(_platform) ? _platform : platforms.first,
                  (v) => _platform = v,
                ),
              ),
            SaleExtraQuestions(
              questions: o.questionsFor('sale'),
              answers: _answers,
              controllers: _extraCtrls,
              onAnswer: (label, v) => setState(() => _answers[label] = v),
            ),
            if (_asks(o, 'notes'))
              _q(
                'Notes (not on the sheet)',
                TextField(
                  key: const Key('sale_notes'),
                  controller: _notes,
                  maxLines: 2,
                  decoration: _box('Anything else'),
                ),
              ),
          ],
          if (e != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child:
                  Text('The photos stay as they are.', key: const Key('sale_edit_photos_note'), style: kitBody(12.5)),
            )
          else
            KitCard(
              key: const Key('sale_photos'),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SalePhotoSection(
                    title: b == null ? 'Bill photo' : 'More bill photos (optional)',
                    keyPrefix: 'sale_bill_photos',
                    photos: _billPhotos,
                    min: b == null ? 1 : 0,
                    max: KonarStore.maxBillPhotos,
                    onChanged: (v) => setState(() => _billPhotos = v),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Saved in the Drive folder as ${_bill.text.trim().isEmpty ? '[Bill No]' : _bill.text.trim()}_Bill.',
                    style: kitBody(11.5),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 14),
          for (var i = 0; i < _lines.length; i++) ...[
            KitCard(
              key: Key(_k(i, 'sale_line')),
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Product ${e?.lineNo ?? saved.length + i + 1}${b == null && _lines.length == 1 ? '' : ' on this bill'}',
                          style: kitTitle(15),
                        ),
                      ),
                      if (i > 0)
                        IconButton(
                          key: Key('sale_line_remove_$i'),
                          tooltip: 'Remove this product',
                          icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFDC2626)),
                          onPressed: () => _removeLine(i),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ..._lineFields(eco, i),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (e == null)
            OutlinedButton.icon(
              key: const Key('sale_add_product'),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46), backgroundColor: Colors.white),
              onPressed: _addLine,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add another product to this bill'),
            ),
          const SizedBox(height: 14),
          KitCard(
            key: const Key('sale_preview'),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Worked out for the sheet', style: kitTitle(13)),
                const SizedBox(height: 6),
                Text(
                  '${_lines.length} product${_lines.length == 1 ? '' : 's'} · ${konarNumber(total, unit: '₹')}'
                  ' · earns ₹$earn${_lines.length > 1 ? ' · one row each, same Bill No' : ''}',
                  key: const Key('sale_bill_total'),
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
            icon: Icon(e == null ? Icons.cloud_upload_rounded : Icons.check_rounded),
            label: Text(e == null ? 'Update' : 'Save changes'),
          ),
        ],
      ),
    );
  }
}

/// The questions for one scheme joining (the team's scheme sheet); with
/// [edit] (a saved one) they are filled in, to change it.
class InstantSchemeFormScreen extends StatefulWidget {
  final InstantScheme? edit;
  const InstantSchemeFormScreen({super.key, this.edit});

  @override
  State<InstantSchemeFormScreen> createState() => _InstantSchemeFormScreenState();
}

class _InstantSchemeFormScreenState extends State<InstantSchemeFormScreen> {
  final _bill = TextEditingController();
  final _value = TextEditingController();
  final _depositValue = TextEditingController();
  final _notes = TextEditingController();
  bool _firstTime = false;
  String _handler = '';
  String _scheme = InstantScheme.schemes.first;
  DateTime _date = DateTime.now();
  String _payment = InstantScheme.payments.first;
  String _platform = 'WhatsApp';
  final _answers = <String, String>{};
  final _extraCtrls = <String, TextEditingController>{};

  @override
  void initState() {
    super.initState();
    final eco = context.read<EcosystemProvider>();
    final handlers = eco.konar.saleHandlers;
    final me = eco.currentEmployee.id;
    _handler = handlers.any((e) => e.id == me) ? me : (handlers.isEmpty ? '' : handlers.first.id);
    final o = eco.konar.saleOptions;
    _payment = o.list('schemePayments').first;
    if (!o.list('platforms').contains(_platform)) _platform = o.list('platforms').first;
    final e = _edit;
    if (e != null) {
      _bill.text = e.billNo;
      _date = e.date;
      _scheme = e.scheme;
      _value.text = _boxText(e.isDeposit ? e.grams : e.amount);
      _depositValue.text = _boxText(e.depositValue);
      _firstTime = e.firstTime;
      _payment = e.payment;
      _platform = e.platform;
      _handler = e.handledById;
      _notes.text = e.notes;
      _answers.addAll(e.answers);
    }
    _value.addListener(() => setState(() {}));
  }

  InstantScheme? get _edit => widget.edit;

  @override
  void dispose() {
    for (final c in [_bill, _value, _depositValue, _notes, ..._extraCtrls.values]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _deposit => _scheme == InstantScheme.oneTimeDeposit;

  void _submit() {
    final eco = context.read<EcosystemProvider>();
    final v = num.tryParse(_value.text.replaceAll(',', '').trim()) ?? 0;
    final draft = InstantScheme(
      id: '',
      billNo: _bill.text.trim(),
      date: DateTime(_date.year, _date.month, _date.day),
      scheme: _scheme,
      grams: _deposit ? v : 0,
      amount: _deposit ? 0 : v,
      firstTime: _firstTime,
      depositValue: _deposit ? (num.tryParse(_depositValue.text.replaceAll(',', '').trim()) ?? 0) : 0,
      payment: _payment,
      platform: _platform,
      handledById: _handler,
      handledByName: '',
      notes: _notes.text.trim(),
      createdBy: eco.currentEmployee.id,
      createdByName: eco.currentEmployee.name,
      createdAt: DateTime.now(),
      answers: {
        for (final q in eco.konar.saleOptions.questionsFor('scheme'))
          if ((_answers[q.label] ?? '').trim().isNotEmpty) q.label: _answers[q.label]!.trim(),
      },
    );
    final e = _edit;
    final err = e == null ? eco.konar.addSchemeSale(draft) : eco.konar.editSchemeSale(e.id, draft);
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err), key: const Key('instant_scheme_error')));
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(e == null ? 'Saved. Adding it to the sheet now.' : 'Changes saved. Updating the sheet now.')),
    );
    Navigator.pop(context);
  }

  Widget _q(String label, Widget child) => Padding(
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
    final k = context.watch<EcosystemProvider>().konar;
    final handlers = k.saleHandlers;
    final o = k.saleOptions;
    final e = _edit;
    final payments = _withSaved(o.list('schemePayments'), e?.payment);
    final platforms = _withSaved(o.list('platforms'), e?.platform);
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(
        title: e == null ? 'New scheme' : 'Edit scheme ${e.billNo}',
        subtitle: e == null ? 'Fill it in, then Update' : 'Change what is wrong, then Save',
      ),
      body: ListView(
        key: const Key('instant_scheme_form'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          const IncentiveRulesButton(),
          _q(
            'Handled by',
            DropdownButtonFormField<String>(
              key: const Key('scheme_handler'),
              value: handlers.any((e) => e.id == _handler) || e?.handledById == _handler ? _handler : null,
              isExpanded: true,
              decoration: _box('Who brought them in'),
              items: [
                for (final e in handlers)
                  DropdownMenuItem(value: e.id, child: Text('${e.name} · ${EcosystemProvider.workflowRoleOf(e)}')),
                if (e != null && !handlers.any((x) => x.id == e.handledById))
                  DropdownMenuItem(value: e.handledById, child: Text(e.handledByName)),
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
                  TextField(
                      textInputAction: TextInputAction.next,
                      key: const Key('scheme_bill'),
                      controller: _bill,
                      decoration: _box('e.g. OGE - 179')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _q(
                  'Date',
                  OutlinedButton.icon(
                    key: const Key('scheme_date'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                      backgroundColor: Colors.white,
                    ),
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _date,
                        firstDate: _firstDay(_date),
                        lastDate: _lastDay(_date),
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
            _deposit ? 'Gold deposited (grams)' : 'Scheme amount',
            TextField(
              textInputAction: TextInputAction.next,
              key: const Key('scheme_value'),
              controller: _value,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              decoration: _deposit ? _box('e.g. 56.000', suffix: 'g') : _box('e.g. 5000', prefix: '₹ '),
            ),
          ),
          if (_deposit)
            _q(
              'Value of the deposit (₹)',
              TextField(
                textInputAction: TextInputAction.next,
                key: const Key('scheme_deposit_value'),
                controller: _depositValue,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                onChanged: (_) => setState(() {}),
                decoration: _box('e.g. 400000', prefix: '₹ '),
              ),
            ),
          _q(
            'First time in a scheme at MN Jewel Park?',
            _chips('scheme_first_time', const ['Yes', 'No'], _firstTime ? 'Yes' : 'No', (v) => _firstTime = v == 'Yes'),
          ),
          Builder(
            builder: (_) {
              final n = num.tryParse((_deposit ? _depositValue : _value).text.replaceAll(',', '').trim()) ?? 0;
              final d = InstantScheme(
                id: '',
                billNo: '',
                date: _date,
                scheme: _scheme,
                amount: _deposit ? 0 : n,
                depositValue: _deposit ? n : 0,
                firstTime: _firstTime,
                payment: '',
                platform: '',
                handledById: '',
                handledByName: '',
                createdBy: '',
                createdByName: '',
                createdAt: _date,
              );
              return Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text(
                  '${_firstTime ? 'First-time customer' : 'Already a scheme customer'}: ${InstantSale.pctText(d.incentivePct)}'
                  ' of ${konarNumber(d.withoutGst, unit: '₹')} (without GST) = earns ₹${d.earn}',
                  key: const Key('scheme_incentive'),
                  style: kitBody(13).copyWith(color: AppColors.textDark),
                ),
              );
            },
          ),
          _q(
            'Mode of payment',
            _chips(
              'scheme_payment',
              payments,
              payments.contains(_payment) ? _payment : payments.first,
              (v) => _payment = v,
            ),
          ),
          _q(
            'Which platform',
            _chips(
              'scheme_platform',
              platforms,
              platforms.contains(_platform) ? _platform : platforms.first,
              (v) => _platform = v,
            ),
          ),
          SaleExtraQuestions(
            questions: o.questionsFor('scheme'),
            answers: _answers,
            controllers: _extraCtrls,
            onAnswer: (label, v) => setState(() => _answers[label] = v),
          ),
          _q(
            'Notes',
            TextField(key: const Key('scheme_notes'), controller: _notes, maxLines: 2, decoration: _box('Optional')),
          ),
          FilledButton.icon(
            key: const Key('scheme_update'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: _submit,
            icon: Icon(e == null ? Icons.cloud_upload_rounded : Icons.check_rounded),
            label: Text(e == null ? 'Update' : 'Save changes'),
          ),
        ],
      ),
    );
  }
}

/// "How incentives work": every rule in plain words, the same ones the app
/// uses to work the incentive out.
class IncentiveRulesScreen extends StatelessWidget {
  const IncentiveRulesScreen({super.key});

  static const sections = <(String, String, List<(String, String)>)>[
    (
      'Start here',
      'Each product picks ONE kind of sale. Only that kind\'s rule counts; they are never added together.',
      [
        ('Without GST', '97% of the bill value. Every % below is of this amount.'),
        ('One to one', 'No stock, or the customer needed help or support, or against order.'),
        ('Direct sale', 'Ready stock, no help needed: just check and give.'),
        ('Scheme member', 'A purchase paid from a scheme earns no incentive.'),
      ],
    ),
    (
      'Gold',
      'Type the Actual VA (on the tag) and the VA on the bill. The app works out the cut.',
      [
        ('One to one, full tag VA', '0.50%'),
        ('Cut by any amount up to 3%', '0.35%  (even 13% → 12.9%)'),
        ('Cut by 3% to 4.5%', '0.15%'),
        ('Cut by more than 4.5%', '0%  (marginal sale)'),
        ('Direct sale, ready stock', '0.15%'),
        ('Direct sale, not ready stock', 'Becomes one to one: 0.50% after "Customer received it"'),
        ('Coin: VA kept at 2%', '0.15%'),
        ('Coin: VA 1.9% to 1.5%', '0.05%'),
        ('Coin: VA below 1.5%', 'No incentive'),
        ('Offer sale: direct / one to one', '0.05% / 0.15%'),
        ("Director's reference", '0.15%, always'),
      ],
    ),
    (
      'Silver Jewellery (paid per gram)',
      'Type the full price before any discount. The app works out how much of it was paid.',
      [
        ('One to one, 100% paid', '₹20 per gram'),
        ('One to one, 80% to 99% paid', '₹5 per gram'),
        ('One to one, below 80%', 'No incentive'),
        ('Direct sale, 100% paid', '₹5 per gram'),
        ('Offer sale, 100% paid', '₹5 per gram'),
        ('Reference sale, 100% paid', '₹5 per gram'),
        ('Customized coin, 100% paid', '₹0.25 per gram'),
        ('Needed help or against order', 'Counted as one to one (the first three lines)'),
      ],
    ),
    (
      'Silver Articles (% of the amount without GST)',
      'Type the full price before any discount. The app works out how much of it was paid.',
      [
        ('One to one, 100% paid', '1.50%'),
        ('One to one, 80% to 99% paid', '0.75%'),
        ('One to one, below 80%', 'No incentive'),
        ('Direct sale, 100% paid', '0.25%'),
        ('Offer sale, 100% paid', '0.25%'),
        ('Referral sale, 100% paid', '0.25%'),
        ('Needed help or against order', 'Counted as one to one (the first three lines)'),
      ],
    ),
    (
      'Price-based product',
      'Specific products with a fixed price. When picked, no other rule counts.',
      [
        ('Sold at the full fixed price', '1.50%'),
        ('Full fixed price, in offer time', '0.15%'),
        ('Below the fixed price', 'No incentive'),
      ],
    ),
    (
      'Schemes',
      'Of the scheme amount without GST (a one-time deposit: its rupee value).',
      [('First time in any scheme at MN Jewel Park', '5%'), ('Already a scheme customer', '2.5%')],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'How incentives work', subtitle: 'The app works it out from these'),
      body: ListView(
        key: const Key('incentive_rules'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          for (final (title, note, rows) in sections) ...[
            KitCard(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: kitTitle(15)),
                  const SizedBox(height: 4),
                  Text(note, style: kitBody(12.5)),
                  const SizedBox(height: 8),
                  for (final (cond, gets) in rows)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 3,
                            child: Text(cond, style: kitBody(13).copyWith(color: AppColors.textDark)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: Text(gets, style: kitTitle(13).copyWith(color: AppColors.primary)),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}

/// The "How incentives work" button.
class IncentiveRulesButton extends StatelessWidget {
  const IncentiveRulesButton({super.key});

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const Key('sale_rules'),
          onPressed: () => openHubScreen(context, const IncentiveRulesScreen()),
          icon: const Icon(Icons.help_outline_rounded, size: 18),
          label: const Text('How incentives work'),
        ),
      );
}
