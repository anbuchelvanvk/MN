import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../providers/ecosystem_provider.dart';
import '../theme/app_colors.dart';
import 'pillar_kit.dart';

// For people who work in more than one department (main + secondary): they
// choose which department they are working in, and their work pages (to-dos,
// blockers, the Konar book ...) show that department only.

IconData _deptIcon(String d) {
  final k = d.toLowerCase();
  if (k.contains('online')) return Icons.public_rounded;
  if (k.contains('sales')) return Icons.storefront_rounded;
  if (k.contains('media')) return Icons.video_camera_back_rounded;
  if (k.contains('account')) return Icons.account_balance_rounded;
  if (k.contains('admin')) return Icons.admin_panel_settings_rounded;
  if (k.contains('tech')) return Icons.memory_rounded;
  return Icons.apartment_rounded;
}

/// The department buttons (main first). Tapping one sets it.
class _DeptOptions extends StatelessWidget {
  final ValueChanged<String>? onPicked;
  const _DeptOptions({this.onPicked});

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final depts = eco.myDepts;
    final chosen = eco.needsDeptChoice ? null : eco.workingDept;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < depts.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: chosen != null && EcosystemProvider.sameDept(chosen, depts[i])
                  ? AppColors.primary.withOpacity(0.10)
                  : Colors.white,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                key: Key('work_dept_${depts[i]}'),
                borderRadius: BorderRadius.circular(16),
                onTap: () {
                  eco.setWorkingDept(depts[i]);
                  onPicked?.call(depts[i]);
                },
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    children: [
                      KitIcon(_deptIcon(depts[i]), i == 0 ? AppColors.primary : const Color(0xFF0369A1), size: 42),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(depts[i], style: kitTitle(15.5)),
                            Text(i == 0 ? 'Main department' : 'Also works here', style: kitBody(12)),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Bottom sheet to choose (or change) the working department.
Future<void> showWorkDeptChooser(BuildContext context) {
  final eco = context.read<EcosystemProvider>();
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.canvas,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => ChangeNotifierProvider.value(
      value: eco,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Which department are you working in?', style: kitTitle(18)),
              const SizedBox(height: 4),
              Text('Your to-dos, blockers and work pages show that department only.', style: kitBody(12.5)),
              const SizedBox(height: 14),
              _DeptOptions(onPicked: (_) => Navigator.pop(ctx)),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The question itself, shown in place of the work until a department is
/// chosen (e.g. on the My Work tab, or above the Home to-do list).
class WorkDeptPrompt extends StatelessWidget {
  final bool compact;
  const WorkDeptPrompt({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    return KitCard(
      key: const Key('work_dept_prompt'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const KitIcon(Icons.swap_horiz_rounded, Color(0xFF7C3AED)),
              const SizedBox(width: 12),
              Expanded(child: Text('Which department are you working in?', style: kitTitle(compact ? 15 : 17))),
            ],
          ),
          const SizedBox(height: 6),
          Text('You work in more than one department. Pick one to see its to-dos and work.', style: kitBody(12.5)),
          const SizedBox(height: 12),
          const _DeptOptions(),
        ],
      ),
    );
  }
}

/// "Working in: Sales ⇄": shows the chosen department and changes it. Hidden
/// for people with one department.
class WorkDeptChip extends StatelessWidget {
  const WorkDeptChip({super.key});

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    if (!eco.worksInManyDepts) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.centerLeft,
      child: Material(
        color: const Color(0xFFEDE9FE),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          key: const Key('work_dept_chip'),
          borderRadius: BorderRadius.circular(20),
          onTap: () => showWorkDeptChooser(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 7, 10, 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.apartment_rounded, size: 16, color: Color(0xFF6D28D9)),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    eco.needsDeptChoice ? 'Pick a department' : 'Working in: ${eco.workingDept}',
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.outfit(fontSize: 12.5, fontWeight: FontWeight.w700, color: const Color(0xFF6D28D9)),
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.swap_horiz_rounded, size: 16, color: Color(0xFF6D28D9)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A whole work page: asks for the department first (full page), then shows
/// [child].
class WorkDeptGate extends StatelessWidget {
  final Widget child;
  const WorkDeptGate({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    if (!eco.needsDeptChoice) return child;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
      children: const [WorkDeptPrompt()],
    );
  }
}
