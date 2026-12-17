import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/date_range_sort_bar.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/person_avatar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/employee_model.dart';
import '../../models/task_model.dart';
import '../../providers/ecosystem_provider.dart';
import '../../services/firebase_employee_service.dart';

/// Day-by-day to-do lists for a chosen range of days (last 7 by default):
/// what was done, what was not, and what moved to the next day. Staff see their own; a team lead sees their
/// team (and outside support); the CEO and HR see everyone they manage.
class TodoHistoryScreen extends StatefulWidget {
  final String? initialEmpId;
  const TodoHistoryScreen({super.key, this.initialEmpId});

  @override
  State<TodoHistoryScreen> createState() => _TodoHistoryScreenState();
}

class _TodoHistoryScreenState extends State<TodoHistoryScreen> {
  late String _empId;
  late List<String> _days; // the chosen days, in date order
  String _day = '';
  Map<String, Map<String, dynamic>> _history = {};
  bool _loading = false;
  final _service = FirebaseEmployeeService();
  DateRangeFilter _range = DateRangeFilter.preset('7d');
  int _loadId = 0;

  /// Each day is read on its own, so a range is kept to a month.
  static const maxDays = 31;
  static const _sortOptions = [
    DateSortOption.newest,
    DateSortOption.oldest,
    DateSortOption('missed', 'Most not done', Icons.report_gmailerrorred_rounded),
  ];

  String get _todayKey => TaskItem.dayKey(DateTime.now());

  @override
  void initState() {
    super.initState();
    _days = _range.dayKeys();
    _day = _days.contains(_todayKey) ? _todayKey : _days.first;
    final eco = context.read<EcosystemProvider>();
    _empId = widget.initialEmpId ?? (eco.currentEmployee.id.isNotEmpty ? eco.currentEmployee.id : eco.activeEmpId);
    _load();
  }

  Future<void> _load() async {
    final id = ++_loadId;
    setState(() => _loading = true);
    try {
      final h = await _service.loadDailyHistory(_empId, _days.where((d) => d != _todayKey).toList());
      if (mounted && id == _loadId) setState(() => _history = h);
    } catch (_) {
    } finally {
      if (mounted && id == _loadId) setState(() => _loading = false);
    }
  }

  void _setRange(DateRangeFilter f) {
    final sameDays = f.from == _range.from && f.to == _range.to;
    setState(() {
      _range = f;
      _days = f.dayKeys();
      if (!_days.contains(_day)) _day = _days.contains(_todayKey) ? _todayKey : _days.first;
    });
    if (!sameDays) _load();
  }

  /// One day's to-dos: today live from the app, earlier days from the saved snapshots.
  List<Map<String, dynamic>> _tasksFor(String key, EcosystemProvider eco) => key == _todayKey
      ? eco.dailyReportTasks(empId: _empId)
      : ((_history[key]?['tasks'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

  bool _absentOn(String key) => (_history[key]?['dayAttendance'] ?? _history[key]?['attendance']) == 'absent';

  List<Employee> _people(EcosystemProvider eco) {
    final me = eco.currentEmployee;
    final list = <Employee>[me];
    if (me.isCeo || eco.isHr || eco.activeRole.toLowerCase() == 'hr') {
      list.addAll(eco.employeesInMyScope.where((e) => e.id != me.id && !e.isCeo));
    } else if (me.isTeamLead || eco.isTeamLead) {
      list.addAll(eco.myTeamWithSupport.where((e) => e.id != me.id));
    }
    final seen = <String>{};
    return list.where((e) => seen.add(e.id)).toList();
  }

  static const _m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static const _w = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final people = _people(eco);
    final person = people.firstWhere((e) => e.id == _empId, orElse: () => eco.currentEmployee);
    final isToday = _day == _todayKey;

    final rec = _history[_day];
    final attendance = (rec?['dayAttendance'] ?? rec?['attendance'])?.toString();
    final List<Map<String, dynamic>> tasks = _tasksFor(_day, eco);

    // Totals for the whole range, and the day order for "Most not done".
    final perDay = {for (final k in _days) k: _tasksFor(k, eco)};
    int notDoneOn(String k) => perDay[k]!.where((t) => t['status'] != 'done').length;
    final rangeTotal = perDay.values.fold(0, (s, l) => s + l.length);
    final rangeDone = perDay.values.fold(0, (s, l) => s + l.where((t) => t['status'] == 'done').length);
    final absentDays = _days.where(_absentOn).length;
    final days = [..._days];
    if (_range.sort == 'missed') {
      days.sort((a, b) {
        final c = notDoneOn(b).compareTo(notDoneOn(a));
        return c != 0 ? c : b.compareTo(a);
      });
    }

    final done = tasks.where((t) => t['status'] == 'done').toList();
    final notDone = tasks.where((t) => t['status'] != 'done').toList();
    final carried = notDone.where((t) => t['daily'] != true).toList();

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(title: 'To-Do History', subtitle: _range.label),
      body: RefreshIndicator(
        color: AppColors.primary,
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
          children: [
            if (people.length > 1) ...[
              KitCard(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    key: const Key('history_person'),
                    isExpanded: true,
                    value: person.id,
                    items: [
                      for (final e in people)
                        DropdownMenuItem(
                          value: e.id,
                          child: Row(
                            children: [
                              PersonAvatar(empId: e.id, name: e.name, size: 28),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  e.id == eco.currentEmployee.id ? '${e.name} (you)' : e.name,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.outfit(fontSize: 14, fontWeight: FontWeight.w600),
                                ),
                              ),
                              if (e.isExternalSupport) const KitPill('Outside', Color(0xFF7C3AED)),
                            ],
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v == null || v == _empId) return;
                      setState(() {
                        _empId = v;
                        _history = {};
                      });
                      _load();
                    },
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            DateRangeSortBar(
              key: const Key('history_range'),
              value: _range,
              onChanged: _setRange,
              sortOptions: _sortOptions,
              presets: const ['today', '7d', '30d', 'month'],
              maxDays: maxDays,
              summary: _loading
                  ? 'Loading ${_days.length} ${_days.length == 1 ? 'day' : 'days'}…'
                  : '${_days.length} ${_days.length == 1 ? 'day' : 'days'} · $rangeDone of $rangeTotal to-dos done'
                      '${absentDays > 0 ? ' · $absentDays absent' : ''}',
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 74,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: days.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final key = days[i];
                  final d = DateTime.parse(key);
                  final on = key == _day;
                  final absent = _absentOn(key);
                  final has = key == _todayKey || _history[key]?['tasks'] != null;
                  final dot = absent
                      ? const Color(0xFFDC2626)
                      : (has ? const Color(0xFF059669) : const Color(0xFFCBD5E1));
                  return InkWell(
                    key: Key('history_day_$i'),
                    onTap: () => setState(() => _day = key),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      width: 56,
                      decoration: BoxDecoration(
                        color: on ? AppColors.primary : Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: on ? AppColors.primary : const Color(0xFFE5E7EB)),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(key == _todayKey ? 'Today' : _w[d.weekday - 1],
                              style: GoogleFonts.outfit(
                                  fontSize: 12, fontWeight: FontWeight.w600, color: on ? Colors.white70 : AppColors.textMuted)),
                          Text('${d.day}',
                              style: GoogleFonts.outfit(
                                  fontSize: 18, fontWeight: FontWeight.w800, color: on ? Colors.white : AppColors.textDark)),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(width: 6, height: 6, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
                              const SizedBox(width: 3),
                              Text(_m[d.month - 1],
                                  style: GoogleFonts.outfit(
                                      fontSize: 11, fontWeight: FontWeight.w600, color: on ? Colors.white70 : AppColors.textMuted)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 14),
            Builder(builder: (_) {
              final d = DateTime.parse(_day);
              return Text('${person.name} · ${d.day} ${_m[d.month - 1]} ${d.year}', style: kitTitle(16));
            }),
            const SizedBox(height: 10),
            if (_loading && !isToday)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (attendance == 'absent')
              KitCard(
                child: Row(
                  children: [
                    const Icon(Icons.event_busy_rounded, color: Color(0xFFDC2626)),
                    const SizedBox(width: 10),
                    Expanded(child: Text('${person.name} was absent this day.', style: kitBody(14))),
                  ],
                ),
              )
            else if (tasks.isEmpty)
              const KitEmptyState(
                icon: Icons.history_rounded,
                title: 'No record for this day',
                message: 'Days are saved from the app as people tick their to-dos.',
              )
            else ...[
              KitCard(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                child: Row(
                  children: [
                    _stat('${tasks.length}', 'To-dos', AppColors.primary),
                    _stat('${done.length}', 'Done', const Color(0xFF059669)),
                    _stat('${notDone.length}', 'Not done', const Color(0xFFDC2626)),
                    _stat('${carried.length}', 'Carried', const Color(0xFFB45309)),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _section('Completed', const Color(0xFF059669), done, Icons.check_circle_rounded),
              _section('Not completed', const Color(0xFFDC2626), notDone, Icons.radio_button_unchecked),
              _section(isToday ? 'Carries forward to tomorrow' : 'Carried forward to the next day',
                  const Color(0xFFB45309), carried, Icons.redo_rounded),
            ],
          ],
        ),
      ),
    );
  }

  Widget _stat(String v, String l, Color c) => Expanded(
        child: Column(children: [
          Text(v, style: kitValue(20).copyWith(color: c)),
          Text(l, style: kitBody(11.5)),
        ]),
      );

  Widget _section(String title, Color c, List<Map<String, dynamic>> items, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: KitCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${title.toUpperCase()} (${items.length})',
                style: GoogleFonts.outfit(fontSize: 12.5, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: c)),
            const SizedBox(height: 6),
            if (items.isEmpty)
              Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('None', style: kitBody(12.5))),
            for (final t in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, size: 16, color: c),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${t['title']}',
                              style: GoogleFonts.outfit(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textDark)),
                          Text(
                            [
                              if ('${t['due'] ?? ''}'.isNotEmpty) '${t['due']}',
                              if (t['daily'] == true) 'Daily',
                              if (t['status'] == 'later') 'Moved to later',
                              if (t['status'] == 'notdone' && '${t['reason'] ?? ''}'.isNotEmpty) 'Reason: ${t['reason']}',
                              if (t['status'] == 'notdone' && '${t['movedTo'] ?? ''}'.isNotEmpty && t['daily'] != true)
                                'Moved to ${t['movedTo']}',
                              if (t['carriedFrom'] != null) 'From ${t['carriedFrom']}',
                              if (t['assignedBy'] != null) 'By ${t['assignedBy']}',
                            ].join(' · '),
                            style: kitBody(11.5),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
