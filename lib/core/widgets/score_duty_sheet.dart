import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';

import '../../models/task_model.dart';
import '../../providers/ecosystem_provider.dart';
import '../../providers/konar_store.dart';
import '../../services/image_optimization_service.dart';
import '../theme/app_colors.dart';
import 'todo_actions.dart';

/// "Done 2 of 3" (and the campaign's spend and leads) for a scorecard duty's
/// to-do; null for any other to-do.
String? scoreDutyProgress(TaskItem t) {
  final d = KonarStore.scoreDutyOf(t.id);
  if (d == null) return null;
  final parts = [
    'Done ${t.doneCount > 0 ? t.doneCount : (t.isCompleted ? 1 : 0)} of ${d.target}',
    if (t.spend != null) '₹${_money(t.spend!)} spent',
    if (t.leads != null) '${t.leads} leads',
  ];
  return parts.join(' · ');
}

String _money(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

/// Opens the counter for a scorecard duty's to-do: how many were done today
/// (it is done at the day's target and can go past it), and for a campaign
/// today's spend and leads. Each count adds to the daily and monthly
/// scorecard.
Future<void> showScoreDutySheet(BuildContext context, EcosystemProvider eco, TaskItem task) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => ScoreDutySheet(eco: eco, task: task),
  );
}

class ScoreDutySheet extends StatefulWidget {
  final EcosystemProvider eco;
  final TaskItem task;
  const ScoreDutySheet({super.key, required this.eco, required this.task});

  @override
  State<ScoreDutySheet> createState() => _ScoreDutySheetState();
}

class _ScoreDutySheetState extends State<ScoreDutySheet> {
  late final ScoreDuty _duty = KonarStore.scoreDutyOf(widget.task.id)!;
  late int _count = widget.task.scoreCount;
  late final _note = TextEditingController(text: widget.task.proof?.content ?? '');
  late final _spend = TextEditingController(text: widget.task.spend == null ? '' : _money(widget.task.spend!));
  late final _leads = TextEditingController(text: widget.task.leads?.toString() ?? '');
  CompressedImageResult? _photo;
  String? _error;

  bool get _hasPhoto => _photo != null || (widget.task.proof?.photoUrl ?? '').isNotEmpty;

  @override
  void dispose() {
    _note.dispose();
    _spend.dispose();
    _leads.dispose();
    super.dispose();
  }

  void _set(int v) => setState(() {
        _count = v.clamp(0, 99);
        _error = null;
      });

  Future<void> _pick(ImageSource source) async {
    final res = await ImageOptimizationService.pickAndCompressImage(source: source);
    if (!mounted || res == null) return;
    setState(() => _photo = res);
  }

  void _save() {
    final spend = _spend.text.trim().isEmpty ? null : num.tryParse(_spend.text.trim().replaceAll(',', ''));
    final leads = _leads.text.trim().isEmpty ? null : int.tryParse(_leads.text.trim());
    if (_spend.text.trim().isNotEmpty && spend == null) return setState(() => _error = 'Write the spend as a number.');
    if (_leads.text.trim().isNotEmpty && leads == null) return setState(() => _error = 'Write the leads as a number.');
    final err = widget.eco.recordScoreDuty(
      widget.task.id,
      count: _count,
      note: _note.text,
      photoUrl: _photo?.dataUrl,
      spend: spend,
      leads: leads,
    );
    if (err != null) return setState(() => _error = err);
    Navigator.pop(context);
    final reached = _count >= _duty.target;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: reached ? AppColors.ragGreen : AppColors.primary,
      content: Text(_count == 0
          ? '${_duty.name}: set back to 0.'
          : reached
              ? '${_duty.name}: $_count done today. Added to the scorecard.'
              : '${_duty.name}: $_count of ${_duty.target} done. Added to the scorecard.'),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final target = _duty.target;
    final reached = _count >= target;
    final needPhoto = widget.task.needsPhotoProof && _count > 0 && !_hasPhoto;
    Widget round(IconData icon, String key, VoidCallback? onTap) => Material(
          color: onTap == null ? AppColors.line : AppColors.primary,
          shape: const CircleBorder(),
          child: InkWell(
            key: Key(key),
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Padding(padding: const EdgeInsets.all(12), child: Icon(icon, color: Colors.white, size: 26)),
          ),
        );
    InputDecoration box(String label, {String? prefix}) => InputDecoration(
          labelText: label,
          prefixText: prefix,
          isDense: true,
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        );

    return Container(
      padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(context).viewInsets.bottom + 22),
      decoration: const BoxDecoration(
        color: AppColors.burgundyCard,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.task.title,
                style: GoogleFonts.outfit(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.textDark)),
            const SizedBox(height: 4),
            Text(
              target > 1
                  ? 'Target: $target a day. Add each one as you do it; you can go past $target. '
                      'Every one counts on the daily and monthly scorecard.'
                  : 'Counts on the daily and monthly scorecard. Did more than one? Add them all.',
              style: GoogleFonts.outfit(fontSize: 13, color: AppColors.textSecondary, height: 1.3),
            ),
            const SizedBox(height: 10),
            TodoActionBar(eco: widget.eco, task: widget.task),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                round(Icons.remove_rounded, 'duty_minus', _count > 0 ? () => _set(_count - 1) : null),
                const SizedBox(width: 22),
                Column(
                  children: [
                    Text('$_count',
                        key: const Key('duty_count'),
                        style: GoogleFonts.outfit(
                            fontSize: 44,
                            fontWeight: FontWeight.w800,
                            color: reached ? AppColors.ragGreen : AppColors.textDark)),
                    Text(reached ? (_count > target ? 'Past the target' : 'Target reached') : 'of $target today',
                        style: GoogleFonts.outfit(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: reached ? AppColors.ragGreen : AppColors.textSecondary)),
                  ],
                ),
                const SizedBox(width: 22),
                round(Icons.add_rounded, 'duty_plus', () {
                  HapticFeedback.selectionClick();
                  _set(_count + 1);
                }),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: target == 0 ? 1 : (_count / target).clamp(0, 1).toDouble(),
                minHeight: 7,
                backgroundColor: AppColors.line,
                color: reached ? AppColors.ragGreen : AppColors.primary,
              ),
            ),
            if (_duty.campaign) ...[
              const SizedBox(height: 18),
              Text("Today's campaign", style: GoogleFonts.outfit(fontSize: 14, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('duty_spend'),
                      controller: _spend,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: box('Spent today', prefix: '₹ '),
                      onChanged: (_) => setState(() => _error = null),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      key: const Key('duty_leads'),
                      controller: _leads,
                      keyboardType: TextInputType.number,
                      decoration: box('Leads today'),
                      onChanged: (_) => setState(() => _error = null),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            TextField(
              key: const Key('duty_note'),
              controller: _note,
              maxLines: 2,
              decoration: box(_duty.campaign ? 'Comment (which campaign, how it went)' : 'Note (optional)'),
            ),
            if (widget.task.needsPhotoProof) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.camera_alt_outlined, size: 16),
                      label: const Text('Take Photo'),
                      onPressed: () => _pick(ImageSource.camera),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.photo_library_outlined, size: 16),
                      label: const Text('Choose Image'),
                      onPressed: () => _pick(ImageSource.gallery),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                _photo != null
                    ? 'Photo added.'
                    : _hasPhoto
                        ? 'A photo is already there. You can add a newer one.'
                        : 'A photo is needed as proof with the first one.',
                style: GoogleFonts.outfit(
                    fontSize: 12.5,
                    color: needPhoto ? AppColors.ragRed : AppColors.textMuted,
                    fontWeight: FontWeight.w600),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!,
                  key: const Key('duty_error'),
                  style: GoogleFonts.outfit(fontSize: 13, color: AppColors.ragRed, fontWeight: FontWeight.w700)),
            ],
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('duty_save'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _save,
              child: Text('Save $_count', style: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }
}
