import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../models/chat_message_model.dart';
import '../../providers/ecosystem_provider.dart';
import 'chat_group_screens.dart';

/// The automatic 9 PM to-do reports. The CEO (and HR) see everyone's, a
/// team lead their team's, anyone else their own. Search finds one person's
/// reports; the CEO and team leads can pick several (long-press) and delete
/// them.
class DailyReportsScreen extends StatefulWidget {
  const DailyReportsScreen({super.key});

  @override
  State<DailyReportsScreen> createState() => _DailyReportsScreenState();
}

enum _Day { all, today, yesterday, picked }

class _DailyReportsScreenState extends State<DailyReportsScreen> {
  final _search = TextEditingController();
  String _query = '';
  _Day _day = _Day.all;
  DateTime? _picked;
  final Set<String> _selected = {};
  final Set<String> _open = {};

  bool get _selecting => _selected.isNotEmpty;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<EcosystemProvider>().markConversationAsRead(ChatMessage.dailyReportsId);
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  static String _key(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  String _dayHeading(String key) {
    final d = DateTime.tryParse(key);
    if (d == null) return key.isEmpty ? 'Earlier' : key;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(DateTime(d.year, d.month, d.day)).inDays;
    final label = '${_weekdays[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]} ${d.year}';
    return diff == 0 ? 'Today · $label' : (diff == 1 ? 'Yesterday · $label' : label);
  }

  /// The person a report is for: their name from the staff list, or the
  /// first words of the report.
  String _nameOf(EcosystemProvider eco, ChatMessage m) {
    final id = (m.reportFor ?? '').toLowerCase();
    for (final e in eco.allEmployees) {
      if (e.id.toLowerCase() == id) return e.name;
    }
    final first = m.text.split('\n').first;
    final dash = first.indexOf(' - ');
    return (dash > 0 ? first.substring(0, dash) : first).replaceAll('*', '').trim();
  }

  String _deptOf(EcosystemProvider eco, ChatMessage m) {
    final id = (m.reportFor ?? '').toLowerCase();
    for (final e in eco.allEmployees) {
      if (e.id.toLowerCase() == id) return [e.role, e.dept].where((x) => x.trim().isNotEmpty).join(' · ');
    }
    return '';
  }

  bool _dayMatches(ChatMessage m) {
    final now = DateTime.now();
    final key = m.reportDate ?? _key(m.timestamp);
    return switch (_day) {
      _Day.all => true,
      _Day.today => key == _key(now),
      _Day.yesterday => key == _key(now.subtract(const Duration(days: 1))),
      _Day.picked => _picked != null && key == _key(_picked!),
    };
  }

  List<ChatMessage> _shown(EcosystemProvider eco) {
    final q = _query.trim().toLowerCase();
    return [
      for (final m in eco.dailyReports)
        if (_dayMatches(m) &&
            (q.isEmpty ||
                _nameOf(eco, m).toLowerCase().contains(q) ||
                (m.reportFor ?? '').toLowerCase().contains(q) ||
                _deptOf(eco, m).toLowerCase().contains(q)))
          m,
    ];
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _picked ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: now,
    );
    if (d == null || !mounted) return;
    setState(() {
      _picked = d;
      _day = _Day.picked;
    });
  }

  void _toggle(String id) => setState(() => _selected.contains(id) ? _selected.remove(id) : _selected.add(id));

  Future<void> _delete(EcosystemProvider eco) async {
    final n = _selected.length;
    final everyone = eco.deletesReportsForEveryone;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(n == 1 ? 'Delete this report?' : 'Delete $n reports?'),
        content: Text(everyone
            ? 'They are deleted for everyone (the person and their team lead too). This cannot be undone.'
            : 'They are removed from your list only. The CEO still has them.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            key: const Key('reports_confirm_delete'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.ragRed),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final removed = eco.deleteDailyReports(_selected);
    setState(_selected.clear);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: AppColors.ragGreen,
      content: Text(removed == 1 ? '1 report deleted.' : '$removed reports deleted.'),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final shown = _shown(eco);
    final canDelete = eco.canDeleteReports;
    final everyone = eco.isCeo || eco.isHr;
    final scope = everyone ? 'Everyone' : 'Your team';
    final manyPeople = everyone || eco.reportTeamIds.isNotEmpty;
    // Drop picks that are no longer shown (deleted elsewhere, filtered out).
    final shownIds = shown.map((m) => m.id).toSet();
    _selected.removeWhere((id) => !shownIds.contains(id));

    final groups = <String, List<ChatMessage>>{};
    for (final m in shown) {
      groups.putIfAbsent(m.reportDate ?? _key(m.timestamp), () => []).add(m);
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(
        backgroundColor: _selecting ? const Color(0xFF334155) : const Color(0xFF047857),
        foregroundColor: Colors.white,
        // The app's theme has dark titles and icons (for white bars), which
        // win over foregroundColor: white is set here for each.
        iconTheme: const IconThemeData(color: Colors.white),
        actionsIconTheme: const IconThemeData(color: Colors.white),
        titleTextStyle: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white),
        leading: _selecting
            ? IconButton(
                key: const Key('reports_clear_selection'),
                icon: const Icon(Icons.close_rounded),
                tooltip: 'Cancel',
                onPressed: () => setState(_selected.clear),
              )
            : null,
        title: _selecting
            ? Text('${_selected.length} selected', key: const Key('reports_selected_count'))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Daily Reports',
                      style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white)),
                  Text('$scope · every day at 9:00 PM',
                      style: GoogleFonts.outfit(fontSize: 12.5, color: Colors.white)),
                ],
              ),
        actions: [
          if (_selecting) ...[
            TextButton(
              key: const Key('reports_select_all'),
              onPressed: () => setState(() =>
                  _selected.length == shown.length ? _selected.clear() : _selected.addAll(shown.map((m) => m.id))),
              child: Text(_selected.length == shown.length ? 'None' : 'All',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            ),
            IconButton(
              key: const Key('reports_delete'),
              icon: const Icon(Icons.delete_outline_rounded),
              tooltip: 'Delete',
              onPressed: () => _delete(eco),
            ),
          ] else ...[
            if (canDelete && shown.isNotEmpty)
              IconButton(
                key: const Key('reports_select'),
                icon: const Icon(Icons.checklist_rounded),
                tooltip: 'Select reports to delete',
                onPressed: () => setState(() => _selected.add(shown.first.id)),
              ),
            if (eco.canChooseReportPeople)
              IconButton(
                key: const Key('reports_people'),
                icon: const Icon(Icons.manage_accounts_rounded),
                tooltip: 'Add or remove people',
                onPressed: () =>
                    Navigator.push(context, MaterialPageRoute(builder: (_) => const ReportPeopleScreen())),
              ),
          ],
        ],
      ),
      body: Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Column(
              children: [
                if (manyPeople)
                  TextField(
                    key: const Key('reports_search'),
                    controller: _search,
                    onChanged: (v) => setState(() => _query = v),
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Search a person, role or department',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.clear_rounded),
                              tooltip: 'Clear',
                              onPressed: () => setState(() {
                                _search.clear();
                                _query = '';
                              }),
                            ),
                      isDense: true,
                      filled: true,
                      fillColor: const Color(0xFFF1F5F9),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                  ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final (d, label) in [
                        (_Day.all, 'All days'),
                        (_Day.today, 'Today'),
                        (_Day.yesterday, 'Yesterday'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            key: Key('reports_day_${d.name}'),
                            label: Text(label),
                            selected: _day == d,
                            onSelected: (_) => setState(() => _day = d),
                          ),
                        ),
                      ChoiceChip(
                        key: const Key('reports_day_pick'),
                        avatar: const Icon(Icons.event_rounded, size: 16),
                        label: Text(_day == _Day.picked && _picked != null
                            ? '${_picked!.day} ${_months[_picked!.month - 1]}'
                            : 'Pick a date'),
                        selected: _day == _Day.picked,
                        onSelected: (_) => _pickDay(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (canDelete && !_selecting && shown.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text('Long-press a report to pick several and delete them.',
                  style: GoogleFonts.outfit(fontSize: 12.5, color: AppColors.textMuted)),
            ),
          Expanded(
            child: shown.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        !eco.iAmInDailyReports
                            ? 'You are not in the Daily Reports group.'
                            : _query.isNotEmpty
                            ? 'No reports for "$_query"${_day == _Day.all ? '' : ' on this day'}.'
                            : 'No reports yet. They come in every day at 9:00 PM.',
                        key: const Key('reports_empty'),
                        textAlign: TextAlign.center,
                        style: GoogleFonts.outfit(fontSize: 14, color: AppColors.textSecondary),
                      ),
                    ),
                  )
                : ListView(
                    key: const Key('reports_list'),
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                    children: [
                      for (final g in groups.entries) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(_dayHeading(g.key),
                                    style: GoogleFonts.outfit(
                                        fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.textSecondary)),
                              ),
                              Text('${g.value.length} ${g.value.length == 1 ? 'person' : 'people'}',
                                  style: GoogleFonts.outfit(fontSize: 12.5, color: AppColors.textMuted)),
                            ],
                          ),
                        ),
                        for (final m in g.value) _card(eco, m, canDelete),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _card(EcosystemProvider eco, ChatMessage m, bool canDelete) {
    final picked = _selected.contains(m.id);
    final open = _open.contains(m.id);
    final name = _nameOf(eco, m);
    final sub = _deptOf(eco, m);
    final lines = m.text.split('\n');
    final body = lines.length > 1 ? lines.sublist(1).join('\n').trim() : m.text;
    final absent = m.text.contains('- Absent on') || m.text.contains('- Week off on');
    final long = '\n'.allMatches(body).length > 5 || body.length > 280;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: picked ? const Color(0xFFE0F2F1) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          key: Key('report_${m.id}'),
          borderRadius: BorderRadius.circular(16),
          onLongPress: canDelete ? () => _toggle(m.id) : null,
          onTap: () {
            if (_selecting) return _toggle(m.id);
            setState(() => open ? _open.remove(m.id) : _open.add(m.id));
          },
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: picked ? const Color(0xFF0F766E) : AppColors.line, width: picked ? 1.6 : 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (_selecting)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Icon(picked ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                            color: picked ? const Color(0xFF0F766E) : AppColors.textMuted),
                      ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name, style: GoogleFonts.outfit(fontSize: 15.5, fontWeight: FontWeight.w800)),
                          if (sub.isNotEmpty)
                            Text(sub,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.outfit(fontSize: 12.5, color: AppColors.textMuted)),
                        ],
                      ),
                    ),
                    if (absent)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration:
                            BoxDecoration(color: const Color(0xFFFEE2E2), borderRadius: BorderRadius.circular(20)),
                        child: Text(m.text.contains('Week off') ? 'Week off' : 'Absent',
                            style: GoogleFonts.outfit(
                                fontSize: 12, fontWeight: FontWeight.w700, color: const Color(0xFFB91C1C))),
                      )
                    else if (!_selecting && _query.isEmpty)
                      TextButton(
                        key: Key('report_only_${m.id}'),
                        style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                        onPressed: () => setState(() {
                          _search.text = name;
                          _query = name;
                          _day = _Day.all;
                        }),
                        child: const Text('All days'),
                      ),
                  ],
                ),
                if (!absent && body.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    body,
                    maxLines: open ? null : 6,
                    overflow: open ? null : TextOverflow.fade,
                    style: GoogleFonts.outfit(fontSize: 13.5, height: 1.35, color: AppColors.textDark),
                  ),
                  if (long)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(open ? 'Show less' : 'Show all',
                          style: GoogleFonts.outfit(
                              fontSize: 12.5, fontWeight: FontWeight.w700, color: const Color(0xFF047857))),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
