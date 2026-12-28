import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/employee_avatar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/employee_model.dart';

/// The department a person is listed under when choosing people.
String pickerDeptOf(Employee e) => e.isExternalSupport ? 'Outside support' : Employee.normalizeDept(e.dept);

/// Choose people one by one, a whole department at once, or everyone.
/// [selected] is changed in place; [onChanged] follows each change.
class PeoplePicker extends StatefulWidget {
  final List<Employee> people;
  final Set<String> selected;
  final VoidCallback onChanged;

  /// Shown above the people (it scrolls away with them).
  final List<Widget> header;

  const PeoplePicker({
    super.key,
    required this.people,
    required this.selected,
    required this.onChanged,
    this.header = const [],
  });

  @override
  State<PeoplePicker> createState() => _PeoplePickerState();
}

class _PeoplePickerState extends State<PeoplePicker> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _change(VoidCallback f) {
    setState(f);
    widget.onChanged();
  }

  void _toggleAll(List<Employee> people) => _change(() {
        final ids = people.map((e) => e.id).toSet();
        widget.selected.containsAll(ids) ? widget.selected.removeAll(ids) : widget.selected.addAll(ids);
      });

  @override
  Widget build(BuildContext context) {
    final byDept = <String, List<Employee>>{};
    for (final e in [...widget.people]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()))) {
      byDept.putIfAbsent(pickerDeptOf(e), () => []).add(e);
    }
    final depts = byDept.keys.toList()..sort();
    final q = _query.trim().toLowerCase();
    bool matches(Employee e) =>
        q.isEmpty ||
        e.name.toLowerCase().contains(q) ||
        e.role.toLowerCase().contains(q) ||
        e.straightCutRole.toLowerCase().contains(q) ||
        pickerDeptOf(e).toLowerCase().contains(q);
    final shown = {
      for (final d in depts)
        if (byDept[d]!.any(matches)) d: byDept[d]!.where(matches).toList(),
    };

    Widget chip(String key, String label, List<Employee> people) {
      final n = people.where((e) => widget.selected.contains(e.id)).length;
      final all = people.isNotEmpty && n == people.length;
      return FilterChip(
        key: Key(key),
        label: Text('$label ($n/${people.length})'),
        selected: all,
        selectedColor: const Color(0xFFFFE1E8),
        checkmarkColor: AppColors.primary,
        labelStyle: kitTitle(12.5),
        onSelected: (_) => _toggleAll(people),
      );
    }

    return ListView(
      key: const Key('people_picker_list'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        ...widget.header,
        Text('Whole departments', style: kitTitle(14)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 2,
          children: [
            chip('pick_everyone', 'Everyone', widget.people),
            for (final d in depts) chip('pick_dept_$d', d, byDept[d]!),
          ],
        ),
        const SizedBox(height: 14),
        TextField(
          key: const Key('people_search'),
          controller: _search,
          onChanged: (v) => setState(() => _query = v),
          decoration: InputDecoration(
            hintText: 'Search a person, role or department',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.clear_rounded),
                    onPressed: () => setState(() {
                      _search.clear();
                      _query = '';
                    }),
                  ),
            isDense: true,
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.line)),
            enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.line)),
          ),
        ),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text('No one matches "$_query".', textAlign: TextAlign.center, style: kitBody(13.5)),
          ),
        for (final d in shown.entries) ...[
          Padding(padding: const EdgeInsets.fromLTRB(4, 16, 4, 6), child: Text(d.key, style: kitTitle(13))),
          for (final e in d.value)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: PersonRow(
                key: Key('pick_${e.id}'),
                person: e,
                onTap: () => _change(() => widget.selected.contains(e.id)
                    ? widget.selected.remove(e.id)
                    : widget.selected.add(e.id)),
                trailing: Icon(
                  widget.selected.contains(e.id) ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                  color: widget.selected.contains(e.id) ? AppColors.primary : AppColors.textMuted,
                ),
              ),
            ),
        ],
      ],
    );
  }
}

/// One person: photo, name and role.
class PersonRow extends StatelessWidget {
  final Employee person;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  const PersonRow({super.key, required this.person, this.subtitle, this.trailing, this.onTap});

  @override
  Widget build(BuildContext context) => KitCard(
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
        child: Row(
          children: [
            EmployeeAvatar(crownFor: person.id, avatar: person.avatar, initials: person.initials, size: 38),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(person.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: kitTitle(14)),
                  Text(subtitle ?? person.straightCutDesignation,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: kitBody(12.5)),
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          ],
        ),
      );
}

/// The wide button at the bottom of a page of choices.
class PickerDoneBar extends StatelessWidget {
  final Key buttonKey;
  final String label;
  final VoidCallback? onPressed;
  const PickerDoneBar({super.key, required this.buttonKey, required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            key: buttonKey,
            style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary, minimumSize: const Size.fromHeight(50)),
            onPressed: onPressed,
            child: Text(label, textAlign: TextAlign.center),
          ),
        ),
      );
}
