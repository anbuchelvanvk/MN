import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../theme/app_colors.dart';
import 'liquid_glass.dart';
import 'person_avatar.dart';
import '../../models/ecosystem_models.dart';
import '../../providers/ecosystem_provider.dart';

class CrossDeptBlockerSection extends StatefulWidget {
  /// A ticket's title: the first line of what was written (a leading
  /// "Ticket Title:" is dropped).
  static String titleOf(String issue) {
    final first = issue.split('\n').map((l) => l.trim()).firstWhere((l) => l.isNotEmpty, orElse: () => '');
    final t = first.replaceFirst(RegExp(r'^(ticket\s*)?title\s*[:\-]\s*', caseSensitive: false), '').trim();
    return t.isEmpty ? 'Blocker ticket' : t;
  }

  final String department;
  final bool isCeoView; // When true (CEO or HR), shows ALL enterprise tickets with complete updates

  const CrossDeptBlockerSection({
    super.key,
    required this.department,
    this.isCeoView = false,
  });

  /// The departments a blocker can be raised against: the company's real,
  /// active departments (the CEO adds or removes them), never sample names.
  static List<String> targetDepartments(EcosystemProvider eco, String fromDept) {
    final from = fromDept.toLowerCase();
    return eco.availableDepartments.where((d) => !from.contains(d.toLowerCase())).toList()..sort();
  }

  static void showRaiseBlockerDialog(BuildContext context, {required String defaultFromDept}) {
    final eco = Provider.of<EcosystemProvider>(context, listen: false);
    final activeEmp = eco.currentEmployee;

    // Fixed / locked From: the CEO's own line for the CEO; everyone else
    // raises it from their own department (HR: Administration Department).
    final String fromDept = eco.blockerFromDept(preferred: defaultFromDept);

    final availableTargetDepts = targetDepartments(eco, fromDept);
    if (availableTargetDepts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('There is no other department to raise a blocker against yet.')),
      );
      return;
    }
    String toDept = availableTargetDepts.first;
    final againstIds = <String>{}; // empty = the whole department
    final senderName = activeEmp.name.trim().isEmpty ? 'You' : activeEmp.name.trim();
    final senderRole = activeEmp.straightCutRole.trim().isNotEmpty ? activeEmp.straightCutRole.trim() : activeEmp.role.trim();
    final issueController = TextEditingController();
    DateTime due = defaultDue(DateTime.now());
    String? error;

    InputDecoration box() => InputDecoration(
          filled: true,
          fillColor: AppColors.cardSurface,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.sandBorder)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.sandBorder)),
        );
    const label = TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: AppColors.textDark);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            Widget pickButton({required Key key, required IconData icon, required String text, required VoidCallback onTap}) =>
                Expanded(
                  child: OutlinedButton.icon(
                    key: key,
                    onPressed: onTap,
                    icon: Icon(icon, size: 16, color: AppColors.magentaPrimary),
                    label: Text(text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textDark)),
                    style: OutlinedButton.styleFrom(
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      side: const BorderSide(color: AppColors.sandBorder),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                );
            return Container(
              padding: EdgeInsets.only(left: 18, right: 18, top: 14, bottom: MediaQuery.of(ctx).viewInsets.bottom + 20),
              decoration: const BoxDecoration(
                color: AppColors.burgundyCard,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                border: Border.fromBorderSide(BorderSide(color: AppColors.sandGold, width: 1.2)),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('Raise Blocker',
                              style: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textDark)),
                        ),
                        IconButton(tooltip: 'Close', icon: const Icon(Icons.close, color: AppColors.textMuted), onPressed: () => Navigator.pop(ctx)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Row(children: [
                      Text('From', style: label),
                      SizedBox(width: 4),
                      Icon(Icons.lock_outline, size: 11, color: AppColors.textMuted),
                    ]),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.sandBorder),
                      ),
                      child: Row(
                        children: [
                          Icon(fromDept.startsWith('CEO') ? Icons.workspace_premium : Icons.apartment_rounded,
                              size: 16, color: AppColors.magentaPrimary),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(fromDept,
                                key: const Key('blocker_from'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.outfit(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textDark)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    // Sent in the person's own name.
                    Row(
                      children: [
                        PersonAvatar(empId: activeEmp.id, name: senderName, size: 26),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text.rich(
                            TextSpan(children: [
                              const TextSpan(text: 'Sent by ', style: TextStyle(color: AppColors.textMuted)),
                              TextSpan(text: senderName, style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.textDark)),
                              if (senderRole.isNotEmpty)
                                TextSpan(text: ' · $senderRole', style: const TextStyle(color: AppColors.textMuted)),
                            ]),
                            key: const Key('blocker_sender'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text('Against department', style: label),
                    const SizedBox(height: 4),
                    DropdownButtonFormField<String>(
                      key: const Key('blocker_against'),
                      isExpanded: true,
                      value: toDept,
                      dropdownColor: AppColors.burgundySurface,
                      style: GoogleFonts.outfit(color: AppColors.textDark, fontSize: 13, fontWeight: FontWeight.w600),
                      decoration: box(),
                      selectedItemBuilder: (_) => [
                        for (final d in availableTargetDepts)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(d, maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      items: [
                        for (final d in availableTargetDepts)
                          DropdownMenuItem(
                            value: d,
                            child: Text(d, maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.outfit(fontSize: 13, color: AppColors.textDark)),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setModalState(() {
                            toDept = v;
                            againstIds.clear();
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    const Text('Against staff (pick one or more)', style: label),
                    const SizedBox(height: 6),
                    Builder(builder: (_) {
                      final staff = eco.blockerStaff(toDept);
                      Widget chip({required Key key, required String text, required bool on, required VoidCallback tap, Widget? avatar}) =>
                          FilterChip(
                            key: key,
                            label: Text(text, style: GoogleFonts.outfit(fontSize: 12.5, fontWeight: FontWeight.w600)),
                            avatar: avatar,
                            selected: on,
                            showCheckmark: avatar == null,
                            selectedColor: AppColors.ragRed.withOpacity(0.14),
                            side: BorderSide(color: on ? AppColors.ragRed : AppColors.sandBorder),
                            onSelected: (_) => tap(),
                          );
                      return Wrap(
                        key: ValueKey('blocker_against_staff_$toDept'),
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          chip(
                            key: const Key('blocker_staff_all'),
                            text: 'Whole department (${staff.length})',
                            on: againstIds.isEmpty,
                            tap: () => setModalState(againstIds.clear),
                          ),
                          for (final e in staff)
                            chip(
                              key: Key('blocker_staff_${e.id}'),
                              text: e.name,
                              on: againstIds.contains(e.id),
                              avatar: againstIds.contains(e.id)
                                  ? const Icon(Icons.check_circle, size: 18, color: AppColors.ragRed)
                                  : PersonAvatar(empId: e.id, name: e.name, size: 22),
                              tap: () => setModalState(() {
                                if (!againstIds.remove(e.id)) againstIds.add(e.id);
                              }),
                            ),
                        ],
                      );
                    }),
                    const SizedBox(height: 4),
                    Text(
                      againstIds.isEmpty
                          ? '${eco.blockerRecipients(toDept).length} people in $toDept, its team lead and the CEO will be told.'
                          : '${againstIds.map((id) => eco.allEmployees.where((e) => e.id == id).firstOrNull?.name.split(' ').first ?? id).join(', ')}, '
                              'the team lead of $toDept and the CEO will be told.',
                      key: const Key('blocker_recipients_hint'),
                      style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                    ),
                    const SizedBox(height: 12),
                    const Text('Problem / reason', style: label),
                    const SizedBox(height: 4),
                    TextField(
                      key: const Key('blocker_issue'),
                      controller: issueController,
                      maxLines: 3,
                      style: const TextStyle(color: AppColors.textDark, fontSize: 12.5),
                      decoration: box().copyWith(
                        hintText: 'What is blocked and what you need from them.',
                        hintStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text('Must be solved by', style: label),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        pickButton(
                          key: const Key('blocker_due_date'),
                          icon: Icons.calendar_today_rounded,
                          text: dayLabel(due),
                          onTap: () async {
                            final today = DateTime.now();
                            final d = await showDatePicker(
                              context: ctx,
                              initialDate: due,
                              firstDate: DateTime(today.year, today.month, today.day),
                              lastDate: today.add(const Duration(days: 60)),
                            );
                            if (d != null) setModalState(() => due = DateTime(d.year, d.month, d.day, due.hour, due.minute));
                          },
                        ),
                        const SizedBox(width: 8),
                        pickButton(
                          key: const Key('blocker_due_time'),
                          icon: Icons.schedule_rounded,
                          text: timeLabel(due),
                          onTap: () async {
                            final t = await showTimePicker(context: ctx, initialTime: TimeOfDay.fromDateTime(due));
                            if (t != null) setModalState(() => due = DateTime(due.year, due.month, due.day, t.hour, t.minute));
                          },
                        ),
                      ],
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 8),
                      Text(error!, style: const TextStyle(fontSize: 12.5, color: AppColors.ragRed, fontWeight: FontWeight.w600)),
                    ],
                    const SizedBox(height: 16),
                    LiquidGlassButton(
                      key: const Key('blocker_submit'),
                      label: 'Raise Blocker Ticket',
                      icon: Icons.warning_amber_rounded,
                      color: AppColors.ragRed,
                      onPressed: () {
                        final problem = eco.raiseBlocker(
                          raisedByDept: fromDept,
                          raisedByName: senderRole.isEmpty ? senderName : '$senderName ($senderRole)',
                          blockingDept: toDept,
                          issue: issueController.text,
                          dueAt: due,
                          againstEmpIds: againstIds.toList(),
                        );
                        if (problem != null) {
                          setModalState(() => error = problem);
                          return;
                        }
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Blocker raised against ${eco.blockers.first.againstLabel}. They have been told.'), backgroundColor: AppColors.ragRed),
                        );
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  /// A sensible due time: about two to three hours from now on the hour, or 11 AM tomorrow
  /// when that would be after 7 PM.
  static DateTime defaultDue(DateTime now) {
    final inTwo = DateTime(now.year, now.month, now.day, now.hour + 3);
    if (inTwo.hour >= 19 || inTwo.day != now.day || inTwo.hour < 9) {
      final next = now.hour < 9 ? now : now.add(const Duration(days: 1));
      return DateTime(next.year, next.month, next.day, 11);
    }
    return inTwo;
  }

  static String dayLabel(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day);
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    if (day == today) return 'Today';
    if (day == today.add(const Duration(days: 1))) return 'Tomorrow';
    return '${d.day} ${months[d.month - 1]}';
  }

  static String timeLabel(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour >= 12 ? 'PM' : 'AM'}';
  }

  static void showAnswerWhyDialog(BuildContext context, Blocker blocker) {
    final eco = Provider.of<EcosystemProvider>(context, listen: false);
    final activeEmp = eco.currentEmployee;
    final answerController = TextEditingController(text: blocker.responseText ?? '');
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Container(
              padding: EdgeInsets.only(
                left: 18,
                right: 18,
                top: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              decoration: const BoxDecoration(
                color: AppColors.burgundyCard,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                border: Border.fromBorderSide(BorderSide(color: AppColors.sandGold, width: 1.2)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Respond to Blocker Ticket',
                        style: GoogleFonts.outfit(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textDark),
                      ),
                      IconButton(tooltip: 'Close', icon: const Icon(Icons.close, color: AppColors.textMuted), onPressed: () => Navigator.pop(ctx)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withOpacity(0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFEF4444).withOpacity(0.4)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Raised by ${blocker.raisedByDept} (${blocker.raisedByName}):',
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Color(0xFFEF4444)),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          blocker.issue,
                          style: const TextStyle(fontSize: 12.5, color: AppColors.textDark),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Your Reply & Solution:',
                    style: TextStyle(fontSize: 12, color: AppColors.sandLight),
                  ),
                  const SizedBox(height: 4),
                  TextField(
                    controller: answerController,
                    maxLines: 3,
                    style: const TextStyle(color: AppColors.textDark, fontSize: 13),
                    decoration: InputDecoration(
                      hintText: 'Explain why and when it will be done.',
                      hintStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 12.5),
                      filled: true,
                      fillColor: AppColors.cardSurface,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.sandBorder)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${blocker.raisedByName.isEmpty ? 'The person who raised it' : blocker.raisedByName} closes the ticket once it is solved. '
                    'If not, it comes back to you.',
                    style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                  const SizedBox(height: 12),
                  LiquidGlassButton(
                    key: const Key('blocker_answer_send'),
                    label: 'Send Answer',
                    icon: Icons.send,
                    color: AppColors.goldPrimary,
                    onPressed: () {
                      if (answerController.text.trim().isEmpty) return;
                      eco.respondToBlocker(
                        blockerId: blocker.id,
                        responseText: answerController.text.trim(),
                        respondedByName: activeEmp.straightCutRole.trim().isEmpty
                            ? activeEmp.name
                            : '${activeEmp.name} (${activeEmp.straightCutRole})',
                      );
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Response submitted to ${blocker.raisedByDept}!'),
                          backgroundColor: AppColors.ragGreen,
                        ),
                      );
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  State<CrossDeptBlockerSection> createState() => _CrossDeptBlockerSectionState();
}

class _CrossDeptBlockerSectionState extends State<CrossDeptBlockerSection> {
  String _activeFilter = 'all'; // 'all' (open), 'active', 'responded', 'late', 'resolved' (finished)

  /// Cards opened or closed by a tap (a card that needs you now starts open,
  /// every other one shows only its title).
  final Set<String> _toggled = {};

  @override
  Widget build(BuildContext context) {
    final eco = Provider.of<EcosystemProvider>(context);

    // Filter logic:
    // When isCeoView is true (CEO Suite and HR Portal): shows ALL enterprise tickets with all updates
    // When false (TL and Ground Staff): strictly shows tickets involving their department
    final List<Blocker> baseTickets = widget.isCeoView
        ? eco.blockers
        : eco.blockersForDepartment(widget.department);

    final allCount = baseTickets.where((b) => b.status != 'resolved').length;
    final activeCount = baseTickets.where((b) => b.status != 'resolved' && (b.responseText == null || b.responseText!.isEmpty)).length;
    final respondedCount = baseTickets.where((b) => b.responseText != null && b.responseText!.isNotEmpty && b.status != 'resolved').length;
    final lateCount = baseTickets.where((b) => b.isOverdue && b.status != 'resolved').length;
    final resolvedCount = baseTickets.where((b) => b.status == 'resolved').length;

    final List<Blocker> filteredTickets = baseTickets.where((b) {
      if (_activeFilter == 'active') {
        return b.status != 'resolved' && (b.responseText == null || b.responseText!.isEmpty);
      } else if (_activeFilter == 'responded') {
        return b.responseText != null && b.responseText!.isNotEmpty && b.status != 'resolved';
      } else if (_activeFilter == 'late') {
        return b.isOverdue && b.status != 'resolved';
      } else if (_activeFilter == 'resolved') {
        return b.status == 'resolved';
      }
      // Open: a resolved one goes to "Finished".
      return b.status != 'resolved';
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Section Header
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Blocker Tickets',
                    style: GoogleFonts.outfit(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: AppColors.sandGold,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Track and resolve issues between teams',
                    style: GoogleFonts.outfit(
                      fontSize: 12.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            LiquidGlassButton(
              label: 'Raise Blocker',
              color: AppColors.ragRed,
              height: 30,
              onPressed: () => CrossDeptBlockerSection.showRaiseBlockerDialog(context, defaultFromDept: widget.department),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Filter Chips Row
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _filterChip('all', 'Open ($allCount)'),
              _filterChip('active', 'Awaiting Reply ($activeCount)'),
              _filterChip('responded', 'Responded ($respondedCount)'),
              _filterChip('late', 'Late / Overdue ($lateCount)', isAlert: lateCount > 0),
              _filterChip('resolved', 'Finished ($resolvedCount)'),
            ],
          ),
        ),
        const SizedBox(height: 12),

        if (filteredTickets.isEmpty) ...[
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.burgundyCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.sandBorder),
            ),
            child: Center(
              child: Column(
                children: [
                  Icon(
                    _activeFilter == 'late' ? Icons.verified : Icons.handshake_outlined,
                    color: AppColors.ragGreen,
                    size: 28,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _activeFilter == 'late'
                        ? 'No Late Blockers'
                        : (_activeFilter == 'all' ? 'Zero Active Blockers' : 'No Tickets in Filter'),
                    style: GoogleFonts.outfit(
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textDark,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    widget.isCeoView
                        ? 'All cross-department tickets are progressing smoothly within SLA.'
                        : 'Your unit has no pending blockers in this view.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
          ),
        ] else ...[
          ...filteredTickets.map((blk) {
            final canAnswer = eco.canAnswerBlocker(blk);
            final canClose = eco.canResolveBlocker(blk);
            final isResolved = blk.status == 'resolved';
            final hasResponse = blk.hasResponse;
            final overdue = blk.isOverdue && !isResolved;
            // Needs you now: answer it, or close it once answered.
            final actNow = !isResolved && ((canAnswer && !hasResponse) || (canClose && hasResponse));
            final open = actNow != _toggled.contains(blk.id);

            return InkWell(
              key: Key('blocker_card_${blk.id}'),
              borderRadius: BorderRadius.circular(14),
              onTap: () => setState(() => _toggled.contains(blk.id) ? _toggled.remove(blk.id) : _toggled.add(blk.id)),
              child: Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.burgundyCard,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: overdue
                      ? const Color(0xFFEF4444)
                      : (isResolved ? AppColors.ragGreen.withOpacity(0.5) : AppColors.sandBorder),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Top Row: Route & Status Badge
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          '${blk.raisedByDept}  ➔  ${blk.againstLabel}',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textDark),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: overdue
                              ? const Color(0xFFEF4444).withOpacity(0.2)
                              : (isResolved
                                  ? AppColors.ragGreen.withOpacity(0.2)
                                  : (hasResponse ? Colors.cyan.withOpacity(0.2) : AppColors.goldPrimary.withOpacity(0.2))),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: overdue
                                ? const Color(0xFFEF4444)
                                : (isResolved
                                    ? AppColors.ragGreen
                                    : (hasResponse ? Colors.cyan : AppColors.goldPrimary)),
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          overdue
                              ? 'OVERDUE / LATE'
                              : (isResolved ? 'RESOLVED' : (hasResponse ? 'RESPONDED' : 'AWAITING REPLY')),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: overdue
                                ? AppColors.ragRed
                                : (isResolved
                                    ? AppColors.ragGreen
                                    : (hasResponse ? AppColors.statusBlue : AppColors.goldBright)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),

                  // The title; tap the card for everything else.
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          CrossDeptBlockerSection.titleOf(blk.issue),
                          key: Key('blocker_title_${blk.id}'),
                          maxLines: open ? null : 2,
                          overflow: open ? null : TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.textDark, height: 1.3),
                        ),
                      ),
                      Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18, color: AppColors.textMuted),
                    ],
                  ),
                  if (open) ...[
                  const SizedBox(height: 6),

                  // Deliverable Impact / Issue (in full, when there is more than the title)
                  if (blk.issue.trim() != CrossDeptBlockerSection.titleOf(blk.issue))
                    Text(
                      blk.issue,
                      key: Key('blocker_issue_${blk.id}'),
                      style: const TextStyle(fontSize: 12.5, color: AppColors.textDark, height: 1.3),
                    ),
                  const SizedBox(height: 6),

                  // Who raised it and when it must be solved by
                  Text('Raised at ${blk.time} by ${blk.raisedByName}', style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Icon(Icons.event_rounded, size: 12, color: overdue ? AppColors.ragRed : const Color(0xFFB45309)),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          isResolved ? 'Was due ${blk.dueLabel}' : 'Solve by ${blk.dueLabel}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: overdue ? AppColors.ragRed : const Color(0xFFB45309),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (overdue && !hasResponse) ...[
                    const SizedBox(height: 6),
                    Container(
                      key: Key('blocker_overdue_${blk.id}'),
                      width: double.infinity,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.ragRedBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.ragRed.withOpacity(0.5)),
                      ),
                      child: Text(
                        'Overdue. ${blk.againstLabel} must answer why it was not solved in time.',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.ragRed),
                      ),
                    ),
                  ],

                  // Earlier answers and "not solved yet" notes.
                  for (final h in blk.history.where((h) => h['kind'] != 'resolved'))
                    if (!(hasResponse && h == blk.history.lastWhere((x) => x['kind'] == 'reply', orElse: () => const {})))
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          h['kind'] == 'reopen' ? '🔁 Not solved yet · ${h['by']}: ${h['text']}' : '💬 ${h['by']}: ${h['text']}',
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.3,
                            color: h['kind'] == 'reopen' ? AppColors.ragRed : AppColors.textMuted,
                            fontWeight: h['kind'] == 'reopen' ? FontWeight.w600 : FontWeight.normal,
                          ),
                        ),
                      ),

                  // Response Card from blocking team
                  if (hasResponse) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.sandBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.reply, size: 12, color: AppColors.goldBright),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  'Response from ${blk.blockingDept} (${blk.respondedByName ?? "Team Lead"}):',
                                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: AppColors.goldBright),
                                ),
                              ),
                              if (blk.respondedAt != null)
                                Text(
                                  blk.respondedAt!,
                                  style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                                ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            blk.responseText!,
                            style: const TextStyle(fontSize: 12, color: AppColors.textPrimary, height: 1.3),
                          ),
                        ],
                      ),
                    ),
                  ],

                  // Action Buttons
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      // The people it is against (and their team lead) answer.
                      if (canAnswer)
                        ElevatedButton.icon(
                          key: Key('blocker_answer_${blk.id}'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.goldPrimary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          icon: const Icon(Icons.reply, size: 13),
                          label: Text(
                            hasResponse ? 'Update Answer' : 'Answer',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                          onPressed: () => CrossDeptBlockerSection.showAnswerWhyDialog(context, blk),
                        ),

                      // Only the side that raised it closes it, once satisfied.
                      if (canClose) ...[
                        OutlinedButton.icon(
                          key: Key('blocker_resolve_${blk.id}'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.ragGreen,
                            side: BorderSide(color: AppColors.ragGreen.withOpacity(0.6), width: 1.0),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          icon: const Icon(Icons.check, size: 13, color: AppColors.ragGreen),
                          label: const Text('Solved, close it', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          onPressed: () {
                            final err = eco.resolveBlocker(blk.id);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(err ?? 'Blocker closed as solved.'),
                                backgroundColor: err == null ? AppColors.ragGreen : null,
                              ),
                            );
                          },
                        ),
                        if (hasResponse)
                          OutlinedButton.icon(
                            key: Key('blocker_reopen_${blk.id}'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.ragRed,
                              side: BorderSide(color: AppColors.ragRed.withOpacity(0.6), width: 1.0),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                            icon: const Icon(Icons.replay, size: 13, color: AppColors.ragRed),
                            label: const Text('Not solved yet', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                            onPressed: () => _reopen(context, eco, blk),
                          ),
                      ],
                      if (!isResolved && !canClose && hasResponse)
                        Text(
                          'Waiting for ${blk.raisedByName.isEmpty ? 'the raiser' : blk.raisedByName.split(' (').first} to close it',
                          style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                        ),

                      // The person who raised it (or the CEO) can delete a wrong ticket.
                      if (eco.canDeleteBlocker(blk))
                        TextButton.icon(
                          key: Key('blocker_delete_${blk.id}'),
                          style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2)),
                          icon: const Icon(Icons.delete_outline, size: 14, color: AppColors.ragRed),
                          label: const Text('Delete', style: TextStyle(fontSize: 12, color: AppColors.ragRed, fontWeight: FontWeight.bold)),
                          onPressed: () => _confirmDelete(context, eco, blk),
                        ),
                    ],
                  ),
                  ],
                ],
              ),
            ),
            );
          }),
        ],
      ],
    );
  }

  /// The answer did not solve it: say what is still missing; it goes back to them.
  Future<void> _reopen(BuildContext context, EcosystemProvider eco, Blocker blk) async {
    final note = TextEditingController();
    String? error;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Not solved yet'),
          content: TextField(
            key: const Key('blocker_reopen_note'),
            controller: note,
            autofocus: true,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(labelText: 'What is still not solved?', errorText: error),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              key: const Key('blocker_reopen_send'),
              onPressed: () {
                final err = eco.reopenBlocker(blk.id, note.text);
                if (err != null) {
                  set(() => error = err);
                  return;
                }
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Sent back to ${blk.againstLabel}. The ticket stays open.')),
                );
              },
              child: const Text('Send back'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, EcosystemProvider eco, Blocker blk) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this blocker ticket?'),
        content: Text('Against ${blk.blockingDept}: ${blk.issue}\n\nUse this for a ticket raised by mistake. It cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            key: const Key('blocker_confirm_delete'),
            style: TextButton.styleFrom(foregroundColor: AppColors.ragRed),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final error = eco.deleteBlocker(blk.id);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error ?? 'Blocker ticket deleted.')));
  }

  Widget _filterChip(String filterKey, String label, {bool isAlert = false}) {
    final isSelected = _activeFilter == filterKey;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            color: isSelected
                ? Colors.white
                : (isAlert ? AppColors.ragRed : AppColors.textDark),
          ),
        ),
        selected: isSelected,
        selectedColor: isAlert ? const Color(0xFFEF4444) : AppColors.sandGold,
        backgroundColor: isAlert ? const Color(0xFFFFF1F4) : const Color(0xFFF8FAFC),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: isAlert ? const Color(0xFFEF4444).withOpacity(0.5) : AppColors.sandBorder,
            width: 0.8,
          ),
        ),
        onSelected: (_) => setState(() => _activeFilter = filterKey),
      ),
    );
  }
}
