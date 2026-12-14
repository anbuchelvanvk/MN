import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/employee_model.dart';
import '../../providers/ecosystem_provider.dart';

String pDate(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
String pGrams(num g) => '${g.toStringAsFixed(3)} g';
String pRupees(num v) {
  final s = v.round().toString();
  if (s.length <= 3) return '₹$s';
  final last3 = s.substring(s.length - 3);
  var rest = s.substring(0, s.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '₹${parts.join(',')},$last3';
}

/// Rupees with paise, Indian grouping: ₹1,23,478.38 (bills and payments).
String pPaise(num v) {
  final neg = v < 0;
  final cents = (v.abs() * 100).round();
  final whole = pRupees(cents ~/ 100).substring(1);
  return '${neg ? '−' : ''}₹$whole.${(cents % 100).toString().padLeft(2, '0')}';
}

num pNum(TextEditingController c) => num.tryParse(c.text.replaceAll(',', '').trim()) ?? 0;
final pNums = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];
final pInts = [FilteringTextInputFormatter.digitsOnly];

/// A question with its answer under it.
Widget pQ(String label, Widget child) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Text(label, style: kitTitle(13)), const SizedBox(height: 6), child],
      ),
    );

InputDecoration pBox(String hint, {String? prefix, String? suffix}) => InputDecoration(
      hintText: hint,
      prefixText: prefix,
      suffixText: suffix,
      filled: true,
      fillColor: Colors.white,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AppColors.line)),
      enabledBorder:
          OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AppColors.line)),
    );

/// Choice chips, one picked. Keys: "<key>_<option>".
class PChips extends StatelessWidget {
  final String keyPrefix;
  final List<String> options;
  final String value;
  final ValueChanged<String> onPick;
  final Map<String, Color>? colors;
  const PChips(this.keyPrefix, this.options, this.value, this.onPick, {super.key, this.colors});

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final o in options)
            ChoiceChip(
              key: Key('${keyPrefix}_$o'),
              label: Text(o),
              selected: value == o,
              selectedColor: (colors?[o] ?? AppColors.primary).withOpacity(0.16),
              onSelected: (_) => onPick(o),
            ),
        ],
      );
}

/// A date button that opens the calendar.
class PDateField extends StatelessWidget {
  final String keyName;
  final DateTime value;
  final ValueChanged<DateTime> onPick;
  final DateTime? first;
  final DateTime? last;
  const PDateField(this.keyName, this.value, this.onPick, {super.key, this.first, this.last});

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        key: Key(keyName),
        icon: const Icon(Icons.event_rounded, size: 18),
        label: Text(pDate(value)),
        onPressed: () async {
          final d = await showDatePicker(
            context: context,
            initialDate: value,
            firstDate: first ?? DateTime(2024),
            lastDate: last ?? DateTime.now().add(const Duration(days: 730)),
          );
          if (d != null) onPick(d);
        },
      );
}

/// Saved photos as small squares; a tap shows one big.
class PPhotoStrip extends StatelessWidget {
  final List<String> ids;
  final double size;
  const PPhotoStrip(this.ids, {super.key, this.size = 64});

  @override
  Widget build(BuildContext context) {
    if (ids.isEmpty) return const SizedBox.shrink();
    final store = context.read<EcosystemProvider>().purchase;
    return SizedBox(
      height: size,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: ids.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) => StreamBuilder<Uint8List?>(
          stream: store.photo(ids[i]),
          builder: (context, snap) {
            final bytes = snap.data;
            return GestureDetector(
              onTap: bytes == null
                  ? null
                  : () => showDialog(
                        context: context,
                        builder: (_) => Dialog(
                          insetPadding: const EdgeInsets.all(14),
                          child: InteractiveViewer(child: Image.memory(bytes, fit: BoxFit.contain)),
                        ),
                      ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: size,
                  height: size,
                  color: AppColors.surfaceAlt,
                  child: bytes == null
                      ? Icon(Icons.image_outlined, color: AppColors.textLight)
                      : Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A tick row for a checklist step.
class PCheck extends StatelessWidget {
  final String keyName;
  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;
  const PCheck(this.keyName, this.label, this.value, this.onChanged, {super.key});

  @override
  Widget build(BuildContext context) => CheckboxListTile(
        key: Key(keyName),
        dense: true,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: value,
        onChanged: onChanged == null ? null : (v) => onChanged!(v ?? false),
        title: Text(label, style: kitBody(13.5).copyWith(color: AppColors.textDark)),
      );
}

/// Shows the error from a store call, if any; true when it went through.
bool pDone(BuildContext context, String? err, {String? ok}) {
  final m = ScaffoldMessenger.of(context);
  m.hideCurrentSnackBar();
  if (err != null) {
    m.showSnackBar(SnackBar(content: Text(err), key: const Key('purchase_error')));
    return false;
  }
  if (ok != null) m.showSnackBar(SnackBar(content: Text(ok)));
  return true;
}

/// A short text answer, for a remark or a reason.
Future<String?> pAsk(BuildContext context, String title, {String hint = '', String go = 'Save'}) {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        key: const Key('purchase_ask_text'),
        controller: c,
        autofocus: true,
        maxLines: 3,
        minLines: 1,
        decoration: InputDecoration(hintText: hint),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(key: const Key('purchase_ask_go'), onPressed: () => Navigator.pop(ctx, c.text), child: Text(go)),
      ],
    ),
  );
}

/// Colour for a stage or status.
Color pStageColor(String stage) => switch (stage) {
      'completed' || 'Updated' || 'Received' || 'Completed' || 'approved' || 'handedOver' || 'accepted' || 'done' =>
        AppColors.ragGreen,
      'rejected' || 'Rejected by accounts' || 'Cancelled' || 'returned' || 'returnAsked' || 'toReturn' || 'declined' ||
      'weightAsked' => const Color(0xFFDC2626),
      'accounts' || 'Waiting for accounts' || 'floor' || 'receipts' || 'held' || 'noHallmark' => const Color(0xFF7C3AED),
      'qc' || 'products' || 'docket' || 'unboxing' || 'pending' => const Color(0xFFD97706),
      'tagging' || 'handover' => const Color(0xFF0369A1),
      _ => const Color(0xFF2563EB),
    };

/// Opens a link (a Drive video or photo) outside the app.
Future<void> pOpenLink(BuildContext context, String url) async {
  final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!ok && context.mounted) {
    await Clipboard.setData(ClipboardData(text: url));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open it; the link is copied.')));
    }
  }
}

/// Picks people from [people] (several, or up to [max]). Keys:
/// "<keyPrefix>_<id>" for each person, "<keyPrefix>_done".
Future<List<String>?> pPickPeople(
  BuildContext context, {
  required String title,
  required List<Employee> people,
  List<String> selected = const [],
  int? max,
  String keyPrefix = 'pick',
}) {
  final picked = {...selected};
  var query = '';
  return showDialog<List<String>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final q = query.trim().toLowerCase();
        final shown = people
            .where((e) => q.isEmpty || e.name.toLowerCase().contains(q) || e.dept.toLowerCase().contains(q))
            .toList();
        return AlertDialog(
          title: Text(title),
          contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          content: SizedBox(
            width: 420,
            height: 420,
            child: Column(children: [
              TextField(
                key: Key('${keyPrefix}_search'),
                decoration: const InputDecoration(hintText: 'Search name or department', prefixIcon: Icon(Icons.search_rounded)),
                onChanged: (v) => set(() => query = v),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: ListView(children: [
                  for (final e in shown)
                    CheckboxListTile(
                      key: Key('${keyPrefix}_${e.id}'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: picked.contains(e.id),
                      title: Text(e.name),
                      subtitle: Text([e.role, e.dept].where((x) => x.trim().isNotEmpty).join(' · ')),
                      onChanged: (v) => set(() {
                        if (v == true) {
                          if (max != null && picked.length >= max) {
                            if (max != 1) return;
                            picked.clear();
                          }
                          picked.add(e.id);
                        } else {
                          picked.remove(e.id);
                        }
                      }),
                    ),
                ]),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              key: Key('${keyPrefix}_done'),
              onPressed: () => Navigator.pop(ctx, [for (final e in people) if (picked.contains(e.id)) e.id]),
              child: Text('Done (${picked.length})'),
            ),
          ],
        );
      },
    ),
  );
}

/// "Saved in Drive" for some photos: how many reached the purchase Drive
/// folder, with "Try again" for any that did not.
class PDriveStatus extends StatefulWidget {
  final List<String> ids;
  const PDriveStatus(this.ids, {super.key});

  @override
  State<PDriveStatus> createState() => _PDriveStatusState();
}

class _PDriveStatusState extends State<PDriveStatus> {
  final Map<String, (String, String)> _at = {};
  final List<StreamSubscription> _subs = [];

  @override
  void initState() {
    super.initState();
    final store = context.read<EcosystemProvider>().purchase;
    for (final id in widget.ids) {
      _subs.add(store.photoDrive(id).listen((v) {
        if (mounted) setState(() => _at[id] = v);
      }));
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.ids.isEmpty || _at.isEmpty) return const SizedBox.shrink();
    final added = _at.values.where((v) => v.$1 == 'added').length;
    final failed = [for (final e in _at.entries) if (e.value.$1 == 'failed') e.key];
    final total = widget.ids.length;
    final color = failed.isNotEmpty ? const Color(0xFFDC2626) : (added == total ? AppColors.ragGreen : AppColors.textMuted);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(children: [
        Icon(added == total ? Icons.cloud_done_rounded : Icons.cloud_upload_outlined, size: 15, color: color),
        const SizedBox(width: 4),
        Text(
          added == total ? 'Saved in Drive' : (failed.isNotEmpty ? 'Not saved in Drive' : 'Saving to Drive… $added/$total'),
          style: kitBody(11.5).copyWith(color: color),
        ),
        if (failed.isNotEmpty)
          TextButton(
            onPressed: () {
              final store = context.read<EcosystemProvider>().purchase;
              for (final id in failed) {
                store.retryPhotoDrive(id);
              }
            },
            child: const Text('Try again'),
          ),
      ]),
    );
  }
}


/// "Remove this ...?" with what goes with it; true when confirmed.
Future<bool> pConfirmDelete(BuildContext context, String what, String detail) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Remove this $what?'),
      content: Text('$detail This cannot be undone.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
        FilledButton(
          key: const Key('p_delete_go'),
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Remove'),
        ),
      ],
    ),
  );
  return ok == true;
}
