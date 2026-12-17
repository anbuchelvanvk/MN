import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../providers/ecosystem_provider.dart';
import '../theme/app_colors.dart';

/// The CEO or HR adds a department: its name, what it does and (optionally)
/// who leads it. Returns the new department's name, or null if cancelled.
class AddDepartmentSheet {
  static Future<String?> show(BuildContext context) {
    final eco = Provider.of<EcosystemProvider>(context, listen: false);
    final name = TextEditingController();
    final about = TextEditingController();
    String head = '';
    String? error;
    bool saving = false;
    final people = eco.allEmployees.where((e) => e.id.isNotEmpty && e.name.trim().isNotEmpty).toList()
      ..sort((a, b) => a.name.compareTo(b.name));

    InputDecoration box(String label, {String? hint}) => InputDecoration(
          labelText: label,
          hintText: hint,
          isDense: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        );

    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => Container(
          padding: EdgeInsets.only(left: 18, right: 18, top: 14, bottom: MediaQuery.of(ctx).viewInsets.bottom + 20),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.apartment_rounded, color: AppColors.magentaPrimary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('Add Department',
                          style: GoogleFonts.outfit(fontSize: 17, fontWeight: FontWeight.bold, color: AppColors.textDark)),
                    ),
                    IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                  ],
                ),
                Text(
                  'Now: ${eco.availableDepartments.join(', ')}',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const Key('dept_name'),
                  controller: name,
                  textCapitalization: TextCapitalization.words,
                  decoration: box('Department name', hint: 'e.g. Showroom Sales, Workshop, Accounts'),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('dept_about'),
                  controller: about,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: box('What this department does', hint: 'Its work and responsibilities'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const Key('dept_head'),
                  value: head,
                  isExpanded: true,
                  decoration: box('Team lead (optional)'),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Not chosen yet')),
                    for (final e in people)
                      DropdownMenuItem(
                        value: e.id,
                        child: Text('${e.name} · ${e.dept}', maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setState(() => head = v ?? ''),
                ),
                const SizedBox(height: 6),
                const Text(
                  'You can hire a new team lead or staff into it straight after.',
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: const TextStyle(fontSize: 13, color: AppColors.ragRed, fontWeight: FontWeight.w600)),
                ],
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  key: const Key('dept_save'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.magentaPrimary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.add_business_rounded),
                  label: Text(saving ? 'Adding...' : 'Add Department', style: const TextStyle(fontWeight: FontWeight.bold)),
                  onPressed: saving
                      ? null
                      : () async {
                          setState(() => saving = true);
                          final problem = await eco.addDepartment(name: name.text, description: about.text, headEmpId: head);
                          if (!ctx.mounted) return;
                          if (problem != null) {
                            setState(() {
                              error = problem;
                              saving = false;
                            });
                            return;
                          }
                          Navigator.pop(ctx, name.text.trim().replaceAll(RegExp(r'\s+'), ' '));
                        },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A small "+ Add department" link for hire forms and department lists.
class AddDepartmentButton extends StatelessWidget {
  final ValueChanged<String> onAdded;
  const AddDepartmentButton({super.key, required this.onAdded});

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    if (!eco.canAddDepartments) return const SizedBox.shrink();
    return TextButton.icon(
      key: const Key('add_department_button'),
      style: TextButton.styleFrom(
        foregroundColor: AppColors.magentaPrimary,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        visualDensity: VisualDensity.compact,
      ),
      icon: const Icon(Icons.add_business_rounded, size: 16),
      label: const Text('Add department', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
      onPressed: () async {
        final added = await AddDepartmentSheet.show(context);
        if (added == null || !context.mounted) return;
        onAdded(added);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Department "$added" added.')));
      },
    );
  }
}
