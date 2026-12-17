import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../theme/app_colors.dart';
import 'pillar_kit.dart';

/// One choice in the sort menu: [key] is what the page sorts by, [label]
/// what the person reads.
class DateSortOption {
  final String key;
  final String label;
  final IconData icon;
  const DateSortOption(this.key, this.label, [this.icon = Icons.sort_rounded]);

  static const newest = DateSortOption('newest', 'Newest first', Icons.arrow_downward_rounded);
  static const oldest = DateSortOption('oldest', 'Oldest first', Icons.arrow_upward_rounded);
}

/// A from–to day range (both days included) and how to sort what falls in it.
@immutable
class DateRangeFilter {
  /// 'today' | '7d' | '30d' | 'month' | 'all' | 'custom'
  final String preset;
  final DateTime from; // start of the first day
  final DateTime to; // start of the last day
  final String sort;

  const DateRangeFilter._(this.preset, this.from, this.to, this.sort);

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  /// The first day "All dates" starts from.
  static final DateTime allStart = DateTime(2020, 1, 1);

  factory DateRangeFilter.preset(String preset, {DateTime? now, String sort = 'newest'}) {
    final today = _day(now ?? DateTime.now());
    switch (preset) {
      case 'today':
        return DateRangeFilter._(preset, today, today, sort);
      case '30d':
        return DateRangeFilter._(preset, today.subtract(const Duration(days: 29)), today, sort);
      case 'month':
        return DateRangeFilter._(preset, DateTime(today.year, today.month, 1), today, sort);
      case 'all':
        return DateRangeFilter._(preset, allStart, today, sort);
      case '7d':
      default:
        return DateRangeFilter._('7d', today.subtract(const Duration(days: 6)), today, sort);
    }
  }

  /// A range the person picked. The days are swapped if given the wrong way round.
  factory DateRangeFilter.custom(DateTime from, DateTime to, {String sort = 'newest'}) {
    var a = _day(from), b = _day(to);
    if (a.isAfter(b)) (a, b) = (b, a);
    return DateRangeFilter._('custom', a, b, sort);
  }

  DateRangeFilter withSort(String s) => DateRangeFilter._(preset, from, to, s);

  /// Keeps at most [maxDays] days, ending on [to].
  DateRangeFilter clampedTo(int maxDays) {
    if (dayCount <= maxDays) return this;
    return DateRangeFilter._('custom', to.subtract(Duration(days: maxDays - 1)), to, sort);
  }

  bool get newestFirst => sort != 'oldest';
  bool get isSingleDay => from == to;

  int get dayCount =>
      DateTime.utc(to.year, to.month, to.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays + 1;

  /// True when [d] falls on any day from [from] to [to].
  bool contains(DateTime d) {
    final day = _day(d);
    return !day.isBefore(from) && !day.isAfter(to);
  }

  /// Every day in the range as yyyy-MM-dd, in the chosen date order.
  List<String> dayKeys() {
    final out = <String>[];
    for (var i = 0; i < dayCount; i++) {
      final d = DateTime(from.year, from.month, from.day + i);
      out.add(DateFormat('yyyy-MM-dd').format(d));
    }
    return newestFirst ? out.reversed.toList() : out;
  }

  /// Short words for the range: "Today", "Last 7 days", "1 Dec – 16 Dec 2026".
  String get label {
    switch (preset) {
      case 'today':
        return 'Today';
      case '7d':
        return 'Last 7 days';
      case '30d':
        return 'Last 30 days';
      case 'month':
        return 'This month';
      case 'all':
        return 'All dates';
    }
    if (isSingleDay) return DateFormat('d MMM yyyy').format(from);
    final sameYear = from.year == to.year;
    return '${DateFormat(sameYear ? 'd MMM' : 'd MMM yyyy').format(from)} – ${DateFormat('d MMM yyyy').format(to)}';
  }

  /// Items in the range, sorted by date (newest or oldest first). For any
  /// other sort, [compare] decides, with the newest first on a tie.
  List<T> apply<T>(Iterable<T> items, DateTime Function(T) dateOf, {int Function(T a, T b)? compare}) {
    final list = items.where((e) => contains(dateOf(e))).toList();
    list.sort((a, b) {
      if (sort == 'oldest') return dateOf(a).compareTo(dateOf(b));
      if (sort != 'newest' && compare != null) {
        final c = compare(a, b);
        if (c != 0) return c;
      }
      return dateOf(b).compareTo(dateOf(a));
    });
    return list;
  }

  @override
  bool operator ==(Object other) =>
      other is DateRangeFilter && other.preset == preset && other.from == from && other.to == to && other.sort == sort;

  @override
  int get hashCode => Object.hash(preset, from, to, sort);
}

/// Quick ranges, From and To days, and a sort menu, for pages that list
/// what people logged day by day.
class DateRangeSortBar extends StatelessWidget {
  final DateRangeFilter value;
  final ValueChanged<DateRangeFilter> onChanged;
  final List<DateSortOption> sortOptions;

  /// Which quick ranges to offer, from: today, 7d, 30d, month, all.
  final List<String> presets;

  /// Longest range allowed (null: no limit). A longer pick keeps the last days.
  final int? maxDays;

  /// A short line under the pickers, e.g. "12 entries".
  final String? summary;

  const DateRangeSortBar({
    super.key,
    required this.value,
    required this.onChanged,
    this.sortOptions = const [DateSortOption.newest, DateSortOption.oldest],
    this.presets = const ['today', '7d', '30d', 'month', 'all'],
    this.maxDays,
    this.summary,
  });

  static const _presetLabels = {
    'today': 'Today',
    '7d': '7 days',
    '30d': '30 days',
    'month': 'This month',
    'all': 'All',
  };

  DateTime get _today {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  void _emit(BuildContext context, DateRangeFilter f) {
    final max = maxDays;
    if (max != null && f.dayCount > max) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Up to $max days at a time: showing the last $max days of that range.')));
      onChanged(f.clampedTo(max));
      return;
    }
    onChanged(f);
  }

  Future<void> _pick(BuildContext context, {required bool isFrom}) async {
    final today = _today;
    final picked = await showDatePicker(
      context: context,
      initialDate: isFrom ? value.from : value.to,
      firstDate: isFrom ? DateRangeFilter.allStart : value.from,
      lastDate: isFrom ? value.to : today,
      helpText: isFrom ? 'FROM DATE' : 'TO DATE',
    );
    if (picked == null || !context.mounted) return;
    _emit(
      context,
      isFrom
          ? DateRangeFilter.custom(picked, value.to, sort: value.sort)
          : DateRangeFilter.custom(value.from, picked, sort: value.sort),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = sortOptions.firstWhere((o) => o.key == value.sort, orElse: () => sortOptions.first);
    return KitCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.date_range_rounded, size: 18, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  value.label,
                  key: const Key('range_label'),
                  style: kitTitle(14),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              PopupMenuButton<String>(
                key: const Key('range_sort'),
                tooltip: 'Sort',
                initialValue: value.sort,
                onSelected: (s) => onChanged(value.withSort(s)),
                itemBuilder: (_) => [
                  for (final o in sortOptions)
                    PopupMenuItem(
                      value: o.key,
                      key: Key('range_sort_${o.key}'),
                      child: Row(
                        children: [
                          Icon(o.icon, size: 18, color: o.key == value.sort ? AppColors.primary : AppColors.textMuted),
                          const SizedBox(width: 10),
                          Text(
                            o.label,
                            style: GoogleFonts.outfit(
                              fontSize: 14,
                              fontWeight: o.key == value.sort ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                child: Container(
                  constraints: const BoxConstraints(minHeight: 40),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.swap_vert_rounded, size: 17, color: AppColors.primary),
                      const SizedBox(width: 4),
                      Text(
                        current.label,
                        style:
                            GoogleFonts.outfit(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.primary),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final p in presets)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      key: Key('range_preset_$p'),
                      label: Text(_presetLabels[p] ?? p),
                      selected: value.preset == p,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      labelStyle: GoogleFonts.outfit(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: value.preset == p ? Colors.white : AppColors.textDark,
                      ),
                      selectedColor: AppColors.primary,
                      backgroundColor: Colors.white,
                      side: BorderSide(color: value.preset == p ? AppColors.primary : const Color(0xFFE5E7EB)),
                      onSelected: (_) => _emit(context, DateRangeFilter.preset(p, sort: value.sort)),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _dayButton(context, 'From', value.from, const Key('range_from'), isFrom: true)),
              const SizedBox(width: 8),
              Expanded(child: _dayButton(context, 'To', value.to, const Key('range_to'), isFrom: false)),
            ],
          ),
          if (summary != null) ...[
            const SizedBox(height: 8),
            Text(summary!, key: const Key('range_summary'), style: kitBody(12)),
          ],
        ],
      ),
    );
  }

  Widget _dayButton(BuildContext context, String label, DateTime day, Key key, {required bool isFrom}) {
    final allStart = isFrom && value.preset == 'all';
    return Semantics(
      button: true,
      label: '$label date',
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(12),
        onTap: () => _pick(context, isFrom: isFrom),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE5E7EB)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label.toUpperCase(),
                        style: kitBody(10.5).copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.5)),
                    Text(
                      allStart ? 'First entry' : DateFormat('d MMM yyyy').format(day),
                      style: kitTitle(13),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.calendar_month_rounded, size: 18, color: AppColors.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Today", "Yesterday" or "Mon, 14 Dec 2026", for a day heading.
String dayHeading(DateTime d, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final day = DateTime(d.year, d.month, d.day);
  final today = DateTime(n.year, n.month, n.day);
  if (day == today) return 'Today';
  if (day == today.subtract(const Duration(days: 1))) return 'Yesterday';
  return DateFormat('EEE, d MMM yyyy').format(day);
}
