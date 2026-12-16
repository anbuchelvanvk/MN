import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/liquid_glass.dart';
import '../../core/widgets/personal_todo_section.dart';
import '../../core/widgets/cross_dept_blocker_section.dart';
import '../../core/widgets/assign_tasks_to_others_modal.dart';
import '../../models/attendance_models.dart';
import '../../models/employee_model.dart';
import '../../providers/ecosystem_provider.dart';
import '../hr/hr_employee_inspection_screen.dart';
import '../../core/widgets/mn_app_bar.dart';

/// Reusable Scaffold for all Team Lead Subpages (Clean White/Magenta styling with top-left back button)
class TlSubpageScaffold extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget body;
  final List<Widget>? actions;
  final Widget? floatingActionButton;

  const TlSubpageScaffold({
    super.key,
    required this.title,
    this.subtitle,
    required this.body,
    this.actions,
    this.floatingActionButton,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: MnAppBar(
        title: title,
        subtitle: subtitle,
        actions: actions,
      ),
      floatingActionButton: floatingActionButton,
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: body,
      ),
    );
  }
}

/// 2. TL Absentees & Shift Hub Screen
class TlAbsenteesScreen extends StatefulWidget {
  const TlAbsenteesScreen({super.key});

  @override
  State<TlAbsenteesScreen> createState() => _TlAbsenteesScreenState();
}

class _TlAbsenteesScreenState extends State<TlAbsenteesScreen> {
  String? _selectedAttendanceMemberId;

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final isTuesday = DateTime.now().weekday == DateTime.tuesday;
    final teamMembers = eco.myTeamMembers.where((e) => e.hasAttendanceAndGrooming).toList();
    final today = eco.todayAttendanceFor(teamMembers.map((e) => e.id));
    final tally = eco.tallyTodayAttendance(teamMembers);
    final teamAbsentees = teamMembers.where((e) => today[e.id] == TodayAttendance.absent).toList();
    final String subtitleText;
    if (isTuesday) {
      subtitleText = 'Tuesday Week-off • ${teamMembers.length} Total Team';
    } else if (tally.notUpdatedYet) {
      subtitleText = 'Yet to update • ${teamMembers.length} Total Team';
    } else {
      subtitleText = '${teamAbsentees.length} Absent Today • ${teamMembers.length} Total Team'
          '${tally.yetToUpdate > 0 ? ' • ${tally.yetToUpdate} yet to update' : ''}';
    }
    final pillLabel = isTuesday ? '${teamMembers.length} Week-off' : tally.headline;
    final pillColor = isTuesday || tally.weekOff == tally.tracked
        ? TodayAttendance.weekOff.color
        : (tally.yetToUpdate > 0
            ? TodayAttendance.yetToUpdate.color
            : (teamAbsentees.isEmpty ? AppColors.ragGreen : AppColors.ragYellow));

    return TlSubpageScaffold(
      title: 'Absentees & Shift Hub',
      subtitle: subtitleText,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Live Attendance & Absence Hub Card
          LiquidGlassCard(
            borderRadius: 16,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: const [
                          Icon(Icons.how_to_reg, color: AppColors.magentaPrimary, size: 20),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              "Today's roster",
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textDark),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: LiquidGlassPill(
                        label: pillLabel,
                        color: pillColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  'Biometric Roster Status',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.3),
                ),
                const SizedBox(height: 12),

                ...teamMembers.map((emp) {
                  final state = today[emp.id] ?? TodayAttendance.yetToUpdate;
                  final isAbsent = state == TodayAttendance.absent;
                  final summary = eco.allEmployeesTodayAttendance.firstWhere(
                    (s) => s.employeeId == emp.id,
                    orElse: () => EmployeeDailyAttendanceSummary(
                      employeeId: emp.id,
                      employeeName: emp.name,
                      department: emp.dept,
                      role: emp.role,
                      avatar: emp.avatar,
                      initials: emp.initials,
                      isPresent: false,
                      isOnTime: false,
                      isCurrentlyOnLunch: false,
                      isCurrentlyOnDuty: false,
                      lunchDurationMinutes: 0,
                      netWorkHours: 0.0,
                      status: isAbsent ? DailyAttendanceStatus.absent : DailyAttendanceStatus.yetToUpdate,
                    ),
                  );

                  final isEmpWeekOff = isTuesday && !emp.isExternalSupport && !emp.isCeo;
                  final reallyAbsent = isAbsent || summary.status == DailyAttendanceStatus.absent;
                  final statusColor = reallyAbsent
                      ? AppColors.ragRed
                      : (isEmpWeekOff ? const Color(0xFF94A3B8) : summary.statusBadgeColor);
                  final statusText = reallyAbsent
                      ? 'Absent'
                      : (isEmpWeekOff ? 'Week-off' : summary.statusBadgeText);

                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: isAbsent ? const Color(0xFFFFF1F4) : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isAbsent ? const Color(0xFFFECDD3) : const Color(0xFFE2E8F0),
                        width: 0.8,
                      ),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 14,
                          backgroundColor: statusColor.withOpacity(0.15),
                          child: Text(
                            emp.initials,
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: statusColor),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                emp.name,
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textDark),
                              ),
                              Text(
                                emp.straightCutDesignation,
                                style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: LiquidGlassPill(
                            label: statusText,
                            color: statusColor,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Team Attendance (1-Week Performance & History)
          _buildTeamAttendanceWidget(context, eco, teamMembers),
          const SizedBox(height: 16),

          // Absent Staff Work Reallocation Hub
          const Text(
            'Absentee Work Reallocation',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.magentaPrimary),
          ),
          const SizedBox(height: 4),
          const Text(
            'Reassign and Reallocate Staff Tasks to Team Members',
            style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
          ),
          const SizedBox(height: 10),

          // Reallocate Member Tasks action card (Always available to Team Lead)
          Builder(
            builder: (ctx) {
              final effectiveEmpId = _selectedAttendanceMemberId ?? (teamMembers.isNotEmpty ? teamMembers.first.id : '');
              final selectedEmp = teamMembers.firstWhere(
                (e) => e.id == effectiveEmpId,
                orElse: () => teamMembers.isNotEmpty ? teamMembers.first : eco.currentEmployee,
              );
              return Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: AppColors.burgundyCard,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.sandGold.withOpacity(0.35)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.swap_horiz_rounded, color: AppColors.sandGold, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Reallocate Tasks (${selectedEmp.name})',
                            style: GoogleFonts.outfit(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: AppColors.sandLight,
                            ),
                          ),
                          Text(
                            'Shift pending tasks to any active team member',
                            style: GoogleFonts.outfit(
                              fontSize: 12.5,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    ElevatedButton.icon(
                      onPressed: () {
                        AssignTasksToOthersModal.show(
                          context,
                          defaultAbsentEmpId: selectedEmp.id,
                        );
                      },
                      icon: const Icon(Icons.assignment_ind_outlined, size: 14),
                      label: const Text('Reassign'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.magentaPrimary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),

          if (teamAbsentees.isEmpty) ...[
            LiquidGlassCard(
              borderRadius: 14,
              padding: const EdgeInsets.all(16),
              child: Center(
                child: Column(
                  children: [
                    Icon(
                      tally.yetToUpdate > 0 ? Icons.schedule_rounded : Icons.verified,
                      color: tally.yetToUpdate > 0 ? TodayAttendance.yetToUpdate.color : AppColors.ragGreen,
                      size: 30,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      tally.yetToUpdate > 0 ? "Today's attendance is yet to update" : 'All Team Present on Duty',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textDark),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      tally.yetToUpdate > 0
                          ? 'HR has not entered today for ${tally.yetToUpdate} of ${tally.tracked} people yet. No one is marked absent so far.'
                          : 'All online team members checked in. Use the button above to reallocate tasks for any staff member.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
          ] else ...[
            ...() {
              final sortedAbsentees = List<Employee>.from(teamAbsentees);
              if (sortedAbsentees.length > 1) {
                sortedAbsentees.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
              }

              final widgets = <Widget>[];
              String? currentLetter;

              for (final absentEmp in sortedAbsentees) {
                final letter = absentEmp.name.isNotEmpty ? absentEmp.name[0].toUpperCase() : '#';
                if (sortedAbsentees.length > 1 && letter != currentLetter) {
                  currentLetter = letter;
                  widgets.add(
                    Padding(
                      padding: const EdgeInsets.only(top: 8, bottom: 4),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEF4444).withOpacity(0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'Section $letter • Absent Staff (A to Z)',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFFB91C1C),
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                  );
                }

                final empTasks = eco.tasks.where((t) => t.empId == absentEmp.id).toList();

                widgets.add(
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: LiquidGlassCard(
                      borderRadius: 14,
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                radius: 14,
                                backgroundColor: const Color(0xFFEF4444).withOpacity(0.15),
                                child: Text(
                                  absentEmp.initials,
                                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: AppColors.ragRed),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      absentEmp.name,
                                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: AppColors.textDark),
                                    ),
                                    Text(
                                      '${absentEmp.straightCutDesignation} • ${empTasks.length} Pending Tasks',
                                      style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                                    ),
                                  ],
                                ),
                              ),
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.magentaPrimary,
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  minimumSize: Size.zero,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                                icon: const Icon(Icons.swap_horiz, size: 14, color: Colors.white),
                                label: const Text('Reassign', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white)),
                                onPressed: () {
                                  AssignTasksToOthersModal.show(context, defaultAbsentEmpId: absentEmp.id);
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }
              return widgets;
            }(),
          ],
        ],
      ),
    );
  }

  Widget _buildTeamAttendanceWidget(BuildContext context, EcosystemProvider eco, List<Employee> teamMembers) {
    final effectiveEmpId = _selectedAttendanceMemberId ?? (teamMembers.isNotEmpty ? teamMembers.first.id : '');
    final selectedEmp = teamMembers.firstWhere(
      (e) => e.id == effectiveEmpId,
      orElse: () => teamMembers.isNotEmpty ? teamMembers.first : eco.currentEmployee,
    );

    final weekRecords = eco.getPast7DaysAttendanceForEmployee(selectedEmp.id);
    int daysPresent = 0;
    int onTimeCount = 0;
    int tuesdayOvertimeCount = 0;

    for (final r in weekRecords) {
      if (r.isOvertime || (r.date.weekday == DateTime.tuesday && !r.status.contains('Absent') && !r.status.contains('Week-off'))) {
        tuesdayOvertimeCount++;
      }
      final isAttended = !r.isWeekoff &&
          !r.status.contains('Leave') &&
          !r.status.contains('Absent') &&
          !r.status.contains('Pending') &&
          !r.status.contains('Week-off') &&
          (r.status.contains('Present') || r.status.contains('Late') || r.status.contains('Permission') || r.status.contains('MNW'));
      if (isAttended) {
        daysPresent++;
        if (r.status.contains('Present') || r.status.contains('MNW') || r.status.contains('Nil')) {
          onTimeCount++;
        }
      }
    }

    final totalDaysCount = weekRecords.length;
    final onTimeRateStr = daysPresent > 0 ? '${((onTimeCount / daysPresent) * 100).round()}%' : '0%';

    return LiquidGlassCard(
      borderRadius: 16,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: const [
              Icon(Icons.schedule, color: AppColors.magentaPrimary, size: 20),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Team Attendance',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textDark),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          const Text(
            '1-Week Attendance Performance',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          Text(
            'Past 1-Week Attendance Performance (${selectedEmp.name})',
            style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
          ),
          const SizedBox(height: 12),

          const Text(
            'SELECT TEAM MEMBER',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: AppColors.textMuted, letterSpacing: 0.5),
          ),
          const SizedBox(height: 4),

          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isExpanded: true,
                value: effectiveEmpId,
                items: teamMembers.map((m) {
                  return DropdownMenuItem<String>(
                    value: m.id,
                    child: Text(
                      m.name,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textDark),
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                }).toList(),
                onChanged: (val) {
                  if (val != null) {
                    setState(() => _selectedAttendanceMemberId = val);
                  }
                },
              ),
            ),
          ),
          const SizedBox(height: 12),

          Row(
            children: [
              Expanded(
                child: _metricTile('Present', '$daysPresent/$totalDaysCount Days${tuesdayOvertimeCount > 0 ? " (+$tuesdayOvertimeCount OT)" : ""}', const Color(0xFF059669)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _metricTile('On-Time Ratio', onTimeRateStr, const Color(0xFF2563EB)),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // 1-Week Table: Date and Shift Status (Clean, no offline timings)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: const [
                Text('Date', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: AppColors.textSecondary)),
                Text('Shift Status', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: AppColors.textSecondary)),
              ],
            ),
          ),
          const SizedBox(height: 6),
          ...weekRecords.map((r) {
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    r.dateLabel,
                    style: const TextStyle(fontSize: 12, color: AppColors.textDark, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                      decoration: BoxDecoration(
                        color: r.statusColor.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: r.statusColor.withOpacity(0.4)),
                      ),
                      child: Text(
                        r.status,
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: r.statusColor),
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _metricTile(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
          const SizedBox(height: 2),
          Text(value, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: color), overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}

/// 3. TL My Tasks Screen
class TlMyTasksScreen extends StatelessWidget {
  const TlMyTasksScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const TlSubpageScaffold(
      title: 'My Tasks',
      subtitle: 'Daily SOPs, to-dos & follow-ups',
      body: PersonalTodoSectionWidget(
        title: 'My Tasks & SOPs',
        subtitle: 'Daily routines, to-dos & follow-ups',
      ),
    );
  }
}

/// 5. TL Team Directory Screen
class TlTeamDirectoryScreen extends StatelessWidget {
  const TlTeamDirectoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    // MN Jewel Park staff first, outside support after them.
    final teamMembers = [
      ...eco.myTeamMembers.where((e) => !e.isExternalSupport),
      ...eco.myTeamMembers.where((e) => e.isExternalSupport),
    ];
    final outsideCount = teamMembers.where((e) => e.isExternalSupport).length;
    final today = eco.todayAttendanceFor(teamMembers.map((e) => e.id));

    final deptName = eco.currentEmployee.dept.isNotEmpty ? eco.currentEmployee.dept : 'Department';
    return TlSubpageScaffold(
      title: 'Team Directory',
      subtitle: outsideCount > 0
          ? '${teamMembers.length - outsideCount} staff + $outsideCount outside support'
          : '${teamMembers.length} Members in $deptName',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ...teamMembers.map((emp) {
            final state = today[emp.id] ?? TodayAttendance.notTracked;
            final isAbsent = state == TodayAttendance.absent;
            final badgeText = emp.isExternalSupport
                ? 'OUTSIDE SUPPORT'
                : (state == TodayAttendance.notTracked ? 'NO ATTENDANCE' : state.label.toUpperCase());
            final badgeColor = emp.isExternalSupport ? const Color(0xFF6D28D9) : state.color;
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              child: LiquidGlassCard(
                borderRadius: 14,
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: isAbsent ? const Color(0xFFEF4444).withOpacity(0.15) : AppColors.magentaSubtle,
                      child: Text(
                        emp.initials,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: isAbsent ? AppColors.ragRed : AppColors.magentaPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  emp.name,
                                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: AppColors.textDark),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: badgeColor.withOpacity(0.08),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: badgeColor.withOpacity(0.35)),
                                ),
                                child: Text(
                                  badgeText,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: badgeColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            emp.straightCutDesignation,
                            style: const TextStyle(fontSize: 12, color: AppColors.magentaPrimary, fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '${emp.email} • ${emp.phone}',
                            style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next',
                      icon: const Icon(Icons.arrow_forward_ios, size: 14, color: AppColors.textMuted),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => HrEmployeeInspectionScreen(employee: emp),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

/// 6. TL Blocker Tickets Screen
class TlBlockerTicketsScreen extends StatelessWidget {
  const TlBlockerTicketsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();

    return TlSubpageScaffold(
      title: 'Blocker Tickets',
      subtitle: 'Cross-Department Operational Blockers',
      body: CrossDeptBlockerSection(department: eco.currentEmployee.dept),
    );
  }
}

/// 7. TL Team Attendance Screen
class TlTeamAttendanceScreen extends StatelessWidget {
  const TlTeamAttendanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const TlAbsenteesScreen();
  }
}
