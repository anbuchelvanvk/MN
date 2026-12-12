import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/pillar_kit.dart';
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
      'completed' || 'Updated' || 'Received' || 'Completed' || 'approved' => AppColors.ragGreen,
      'rejected' || 'Rejected by accounts' || 'Cancelled' => const Color(0xFFDC2626),
      'accounts' || 'Waiting for accounts' => const Color(0xFF7C3AED),
      'qc' || 'products' => const Color(0xFFD97706),
      'tagging' => const Color(0xFF0369A1),
      _ => const Color(0xFF2563EB),
    };
