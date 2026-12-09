import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/instant_sale_options.dart';

/// Picks photos: from the camera (one) or the gallery (several), made small
/// enough to store (about 1600 px, JPEG).
class SalePhotoPicker {
  SalePhotoPicker._();

  /// Tests: returns these instead of opening the camera / gallery.
  @visibleForTesting
  static Future<List<Uint8List>> Function(bool camera, int max)? debugPick;

  static Future<List<Uint8List>> pick({required bool camera, required int max}) async {
    if (debugPick != null) return debugPick!(camera, max);
    final picker = ImagePicker();
    const w = 1600.0;
    const q = 70;
    if (camera) {
      final x = await picker.pickImage(source: ImageSource.camera, maxWidth: w, maxHeight: w, imageQuality: q);
      return x == null ? const [] : [await x.readAsBytes()];
    }
    final xs = max <= 1
        ? [if (await picker.pickImage(source: ImageSource.gallery, maxWidth: w, maxHeight: w, imageQuality: q) case final x?) x]
        : await picker.pickMultiImage(maxWidth: w, maxHeight: w, imageQuality: q, limit: max);
    return [for (final x in xs.take(max)) await x.readAsBytes()];
  }
}

/// A row of photos with "Camera" and "Gallery" buttons, between [min] and
/// [max] photos.
class SalePhotoSection extends StatelessWidget {
  final String title;
  final String keyPrefix;
  final List<Uint8List> photos;
  final int min;
  final int max;
  final ValueChanged<List<Uint8List>> onChanged;
  const SalePhotoSection({
    super.key,
    required this.title,
    required this.keyPrefix,
    required this.photos,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  Future<void> _add(BuildContext context, bool camera) async {
    final room = max - photos.length;
    if (room <= 0) return;
    try {
      final got = await SalePhotoPicker.pick(camera: camera, max: room);
      if (got.isNotEmpty) onChanged([...photos, ...got.take(room)]);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not open the ${camera ? 'camera' : 'gallery'}: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final full = photos.length >= max;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$title (${min == max ? '$min' : '$min to $max'})', style: kitTitle(13)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < photos.length; i++)
              Stack(
                key: Key('${keyPrefix}_photo_$i'),
                clipBehavior: Clip.none,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.memory(photos[i], width: 72, height: 72, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                              width: 72,
                              height: 72,
                              color: const Color(0xFFF1F5F9),
                              child: const Icon(Icons.image_rounded, color: AppColors.textMuted),
                            )),
                  ),
                  Positioned(
                    right: -6,
                    top: -6,
                    child: InkWell(
                      key: Key('${keyPrefix}_remove_$i'),
                      onTap: () => onChanged([...photos]..removeAt(i)),
                      child: const CircleAvatar(
                        radius: 11,
                        backgroundColor: Color(0xFFDC2626),
                        child: Icon(Icons.close_rounded, size: 14, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            if (!full) ...[
              _AddTile(key: Key('${keyPrefix}_camera'), icon: Icons.photo_camera_rounded, label: 'Camera', onTap: () => _add(context, true)),
              _AddTile(key: Key('${keyPrefix}_gallery'), icon: Icons.photo_library_rounded, label: 'Gallery', onTap: () => _add(context, false)),
            ],
          ],
        ),
        const SizedBox(height: 4),
        Text(
          photos.length < min
              ? 'Add at least $min.'
              : (full ? 'That is the most ($max).' : '${photos.length} added, up to $max.'),
          key: Key('${keyPrefix}_count'),
          style: kitBody(11.5).copyWith(color: photos.length < min ? const Color(0xFFDC2626) : AppColors.textMuted),
        ),
      ],
    );
  }
}

class _AddTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _AddTile({super.key, required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 72,
        height: 72,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.primary.withValues(alpha: 0.4)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: AppColors.primary),
            const SizedBox(height: 2),
            Text(label, style: kitBody(11).copyWith(color: AppColors.primary)),
          ],
        ),
      ),
    );
  }
}

/// The questions the CEO / OTM added, with their answers.
class SaleExtraQuestions extends StatelessWidget {
  final List<SaleQuestion> questions;
  final Map<String, String> answers;
  final void Function(String label, String value) onAnswer;
  final Map<String, TextEditingController> controllers;
  const SaleExtraQuestions({
    super.key,
    required this.questions,
    required this.answers,
    required this.onAnswer,
    required this.controllers,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final q in questions)
          Padding(
            key: Key('extra_q_${q.id}'),
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${q.label}${q.required ? ' *' : ''}', style: kitTitle(13)),
                const SizedBox(height: 6),
                if (q.type == 'choice')
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final o in q.options)
                        ChoiceChip(
                          key: Key('extra_${q.id}_$o'),
                          label: Text(o),
                          selected: answers[q.label] == o,
                          onSelected: (_) => onAnswer(q.label, o),
                        ),
                    ],
                  )
                else
                  TextField(
                    key: Key('extra_${q.id}'),
                    controller: controllers.putIfAbsent(q.id, () => TextEditingController(text: answers[q.label] ?? '')),
                    keyboardType: q.type == 'number' ? const TextInputType.numberWithOptions(decimal: true) : null,
                    inputFormatters: q.type == 'number' ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))] : null,
                    onChanged: (v) => onAnswer(q.label, v),
                    decoration: const InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
