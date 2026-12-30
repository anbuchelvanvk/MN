import 'package:firebase_auth/firebase_auth.dart';
import 'package:collection/collection.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'konar_store.dart';
import 'reminder_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import '../core/utils/attendance_date_label.dart';
import 'package:http/http.dart' as http;
import '../models/employee_model.dart';
import '../models/task_model.dart';
import '../models/ecosystem_models.dart';
import '../models/department_model.dart';
import '../models/health_models.dart';
import '../models/family_models.dart';
import '../models/profile_document_models.dart';
import '../models/attendance_models.dart';
import '../models/profile_pillar_models.dart';
import '../models/konar_tasks_catalog.dart';
import '../models/social_cause_models.dart';
import '../models/company_notification_models.dart';
import '../models/personal_note_model.dart';
import '../models/chat_group_model.dart';
import '../models/chat_message_model.dart';
import '../models/hr_attendance_sheet_models.dart';
import '../models/acceptance_notification_model.dart';
import '../services/google_sheets_attendance_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/online_order_model.dart';
import '../models/konar_book_model.dart';
import '../models/creative_media_asset_model.dart';
import '../services/firebase_employee_service.dart';
import '../models/workflow_model.dart';
import '../core/services/workflow_alarm_service.dart';
import '../core/services/session_store.dart';
import '../services/offline_sync_service.dart';
import '../core/services/push_notification_service.dart';
import '../core/services/notice_links.dart';
import '../core/services/auto_steps_service.dart';
import '../core/services/staff_access_service.dart';
import '../core/utils/password_generator.dart';
import 'purchase_store.dart';

class EcosystemProvider extends ChangeNotifier {
  bool _isLoggedIn = false;
  bool get isLoggedIn => _isLoggedIn;

  void setLoggedIn(bool value) {
    if (_isLoggedIn != value) {
      _isLoggedIn = value;
      notifyListeners();
    }
  }

  String _activeRole = 'guest'; // S-06: Default role is guest, never CEO
  String _activeEmpId = ''; // S-06: Default session ID is empty, never MN-CEO01
  String? _notificationMessage;

  String get activeRole => _activeRole;
  String get activeEmpId => _activeEmpId;
  String? get notificationMessage => _notificationMessage;
  bool get isCeo =>
      _isLoggedIn &&
      _activeEmpId.isNotEmpty &&
      (_activeRole.toLowerCase() == 'ceo' ||
          (_activeEmpId == 'MN-CEO01' &&
              _activeRole.toLowerCase() != 'hr' &&
              _activeRole.toLowerCase() != 'team_lead' &&
              _activeRole.toLowerCase() != 'dept_head' &&
              _activeRole.toLowerCase() != 'employee'));
  bool get isHr =>
      _isLoggedIn &&
      _activeEmpId.isNotEmpty &&
      (_activeRole.toLowerCase() == 'hr' ||
          _activeEmpId == 'MN-HR1001' ||
          (currentEmployee.isHr && !currentEmployee.isCeo));
  bool get isTeamLead =>
      _isLoggedIn &&
      _activeEmpId.isNotEmpty &&
      (_activeRole.toLowerCase() == 'team_lead' ||
          _activeRole.toLowerCase() == 'dept_head' ||
          _activeEmpId == 'MN-TL1002' ||
          currentEmployee.isDeptHead);
  bool get isDeptHead => isTeamLead;

  /// Sentinel for "no employee matched this id" lookups.
  static final Employee _noMatchEmployee = Employee.simple(id: '__no_match__', name: '', role: '');

  static final Employee _guestEmployee = Employee(
    id: '',
    name: 'Guest User',
    role: 'Guest',
    roleType: 'guest',
    dept: 'None',
    phone: '',
    email: '',
    avatar: '',
    initials: 'G',
    doj: '',
    experienceYears: '',
    experienceCategory: '',
    status: 'inactive',
    ragStatus: 'gray',
    lastActive: '',
    profileCompletion: ProfileCompletion(
      percentage: 0,
      isAuthorized: false,
      photoVerified: false,
      addressVerified: false,
      kycVerified: false,
      sopRolesAcknowledged: false,
    ),
  );

  /// S-14, B-13: Reset provider state on logout or account switch
  void resetSession() {
    WorkflowAlarmService.cancelAll();
    FirebaseEmployeeService.currentEmpId = '';
    _reportTimer?.cancel();
    _lastReportJson = null;
    _mutedChats = {};
    _isLoggedIn = false;
    _activeRole = 'guest';
    _activeEmpId = '';
    _clearPerUserState();
    _resubscribeChats();
    notifyListeners();
  }

  /// Clears every buffer that belongs to the signed-in user so nothing leaks
  /// into the next account (logout or Switch Role).
  void _clearPerUserState() {
    _lastLoadedEmpId = null;
    _userHeightCm = 0.0;
    _userWeightKg = 0.0;
    _healthOnboarded = false;
    _dailyCalorieTarget = null;
    _dailyStepGoal = 6000;
    _weightHistory = [];
    _salesRecords = [];
    _originalDocuments = [];
    _dailyStepsMap = {};
    _autoStepsEnabled = false;
    _autoStepsStatus = AutoStepsStatus.off;
    _autoStepsLastSync = null;
    _autoStepDays.clear();
    _stepSources = {};
    _waterGlasses = {};
    _sleepMinutes = {};
    _sleepTimes = {};
    _waterGoalGlasses = defaultWaterGoalGlasses;
    _sleepGoalMinutes = defaultSleepGoalMinutes;
    _socialAmountGoal = defaultSocialAmountGoal;
    _socialAmountPeriod = 'month';
    _socialCountGoal = defaultSocialCountGoal;
    _socialCountPeriod = 'month';
    _dailyFoodLogs = [];
    _dailyWorkoutLogs = [];
    _familyActivityLogs = [];
    _attendancePunches = [];
    _permissionRecords = [];
    _medicalLeaveRecords = [];
    _chatMessages = [];
    _groomingAudits = [];
    notifyListeners();
  }

  late List<Employee> _employees;
  late List<TaskItem> _tasks;
  late List<Handover> _handovers;
  late List<Blocker> _blockers;
  late ReadinessGate _readinessGate;
  late List<Incident> _incidents;
  late List<ShiftHandover> _shiftHandovers;
  late List<DelayCause> _delayCauses;
  late List<EmergencyDelegation> _delegations;

  List<Employee> get employees => _employees;
  List<Employee> get allEmployees => _employees;
  List<TaskItem> get tasks => _tasks;
  List<Handover> get handovers => _handovers;
  List<Blocker> get blockers => _blockers;
  ReadinessGate get readinessGate => _readinessGate;
  List<Incident> get incidents => _incidents;
  List<ShiftHandover> get shiftHandovers => _shiftHandovers;
  List<DelayCause> get delayCauses => _delayCauses;
  List<EmergencyDelegation> get delegations => _delegations;

  // Health Pillar 1 State
  bool _healthOnboarded = false;
  double _userHeightCm = 0.0;
  double _userWeightKg = 0.0;
  double? _dailyCalorieTarget;
  bool _stepPermissionGranted = false;
  Map<String, int> _dailyStepsMap = {};
  int _dailyStepGoal = 6000;
  List<FoodLogItem> _dailyFoodLogs = [];
  List<WorkoutLogItem> _dailyWorkoutLogs = [];
  List<WeightHeightRecord> _weightHistory = [];

  bool get healthOnboarded => _healthOnboarded;
  double get userHeightCm => _userHeightCm;
  double get userWeightKg => _userWeightKg;
  double get dailyCalorieTarget => _dailyCalorieTarget ?? 2000.0;
  bool get hasSetDailyCalorieTarget => _dailyCalorieTarget != null && _dailyCalorieTarget! > 0;
  int get dailyStepGoal => _dailyStepGoal;
  bool get stepPermissionGranted => _stepPermissionGranted;
  Map<String, int> get dailyStepsMap => _dailyStepsMap;
  List<FoodLogItem> get dailyFoodLogs => _dailyFoodLogs;
  List<WorkoutLogItem> get dailyWorkoutLogs => _dailyWorkoutLogs;
  List<WeightHeightRecord> get weightHistory => _weightHistory;

  void setDailyStepGoal(int goal) {
    _dailyStepGoal = goal.clamp(500, 50000);
    notifyListeners();
    try {
      SharedPreferences.getInstance()
          .then((prefs) {
            prefs.setInt('health_step_goal_$_activeEmpId', _dailyStepGoal);
          })
          .catchError((_) {});
    } catch (_) {}
    _firebaseEmployeeService.saveEmployeePillar(
      empId: _activeEmpId,
      pillarKey: 'health',
      data: {'dailyStepGoal': _dailyStepGoal},
    );
  }

  double get suggestedDailyCalories {
    if (_userWeightKg > 0 && _userHeightCm > 0) {
      final emp = currentEmployee;
      int age = 28;
      if (emp.dob.isNotEmpty) {
        try {
          final birthDate = DateTime.parse(emp.dob);
          final now = DateTime.now();
          age = now.year - birthDate.year;
          if (now.month < birthDate.month || (now.month == birthDate.month && now.day < birthDate.day)) {
            age--;
          }
          if (age < 18 || age > 80) age = 28;
        } catch (_) {}
      }
      final isFemale = emp.gender.toLowerCase() == 'female';
      final s = isFemale ? -161.0 : 5.0;
      final bmr = (10 * _userWeightKg) + (6.25 * _userHeightCm) - (5 * age) + s;
      final suggested = (bmr * 1.375).roundToDouble();
      return (suggested / 50).round() * 50.0;
    }
    return 2000.0;
  }

  int getStepsForDate(DateTime date) {
    final key = '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    if (_dailyStepsMap.containsKey(key)) {
      return _dailyStepsMap[key]!;
    }
    return getWorkoutStepsForDate(date);
  }

  List<FoodLogItem> getFoodLogsForDate(DateTime date) {
    return _dailyFoodLogs
        .where((f) => f.timestamp.year == date.year && f.timestamp.month == date.month && f.timestamp.day == date.day)
        .toList();
  }

  List<WorkoutLogItem> getWorkoutLogsForDate(DateTime date) {
    return _dailyWorkoutLogs
        .where((w) => w.timestamp.year == date.year && w.timestamp.month == date.month && w.timestamp.day == date.day)
        .toList();
  }

  double getCaloriesConsumedForDate(DateTime date) {
    return getFoodLogsForDate(date).fold(0.0, (sum, f) => sum + f.calories);
  }

  double getCaloriesBurnedForDate(DateTime date) {
    return getWorkoutLogsForDate(date).fold(0.0, (sum, w) => sum + w.caloriesBurned);
  }

  int getWorkoutMinutesForDate(DateTime date) {
    return getWorkoutLogsForDate(date).fold(0, (sum, w) => sum + w.durationMinutes);
  }

  int getWorkoutStepsForDate(DateTime date) {
    return getWorkoutLogsForDate(date).fold(0, (sum, w) => sum + w.steps);
  }

  // Family & Harmony Pillar 2 State (Unforced, natural quality time)
  List<FamilyActivityItem> _familyActivityLogs = [];

  List<FamilyActivityItem> get familyActivityLogs => _familyActivityLogs;

  bool _isToday(DateTime dt) {
    final now = DateTime.now();
    final localDt = dt.toLocal();
    return localDt.year == now.year && localDt.month == now.month && localDt.day == now.day;
  }

  bool _isCurrentMonth(DateTime dt) {
    final now = DateTime.now();
    final localDt = dt.toLocal();
    return localDt.year == now.year && localDt.month == now.month;
  }

  double get totalFamilyHoursToday => _familyActivityLogs
      .where((a) => a.category == 'Family' && _isToday(a.timestamp))
      .fold(0.0, (sum, a) => sum + a.hoursSpent);

  double get totalFriendsHoursToday => _familyActivityLogs
      .where((a) => a.category == 'Friends & Colleagues' && _isToday(a.timestamp))
      .fold(0.0, (sum, a) => sum + a.hoursSpent);

  double get totalOverallSocialHoursToday => totalFamilyHoursToday + totalFriendsHoursToday;

  bool _isSameDayDate(DateTime a, DateTime b) {
    final localA = a.toLocal();
    final localB = b.toLocal();
    return localA.year == localB.year && localA.month == localB.month && localA.day == localB.day;
  }

  double getFamilyHoursForDate(DateTime date) => _familyActivityLogs
      .where((a) => a.category == 'Family' && _isSameDayDate(a.timestamp, date))
      .fold(0.0, (sum, a) => sum + a.hoursSpent);

  double getFriendsHoursForDate(DateTime date) => _familyActivityLogs
      .where((a) => a.category == 'Friends & Colleagues' && _isSameDayDate(a.timestamp, date))
      .fold(0.0, (sum, a) => sum + a.hoursSpent);

  double getTotalSocialHoursForDate(DateTime date) => getFamilyHoursForDate(date) + getFriendsHoursForDate(date);

  List<FamilyActivityItem> getFamilyActivitiesForDate(DateTime date) =>
      _familyActivityLogs.where((a) => _isSameDayDate(a.timestamp, date)).toList();

  // Profile Pillar 3 & Document Custody State (Per-Employee Scoped)
  List<OriginalDocumentItem> _originalDocuments = [];
  List<OriginalDocumentItem> get originalDocuments => _originalDocuments;
  final Map<String, List<OriginalDocumentItem>> _employeeDocuments = {};

  List<OriginalDocumentItem> getEmployeeDocuments(String empId) {
    final emp = _employees.firstWhereOrNull((e) => e.id == empId || e.empNo == empId);
    if (emp == null) return const [];
    // CEO, the Online Team Manager and External Support Staff are exempt from document vault submissions
    if (emp.isCeo || emp.isOtm || emp.isExternalSupport) {
      return const [];
    }
    if (_employeeDocuments.containsKey(empId)) {
      return _employeeDocuments[empId]!;
    }
    if (empId == _activeEmpId && _originalDocuments.isNotEmpty) {
      return _originalDocuments;
    }
    return const [];
  }

  Future<void> loadAllStaffDocuments() async {
    for (final emp in _employees) {
      if (!emp.isCeo && !emp.isOtm && !emp.isExternalSupport) {
        await loadEmployeeDocuments(emp.id);
      }
    }
    notifyListeners();
  }

  Future<List<OriginalDocumentItem>> loadEmployeeDocuments(String empId) async {
    if (_employeeDocuments.containsKey(empId) && _employeeDocuments[empId]!.isNotEmpty) {
      return _employeeDocuments[empId]!;
    }
    try {
      final pillars = await _firebaseEmployeeService.loadEmployeePillars(empId);
      if (pillars != null && pillars['documents'] is List && (pillars['documents'] as List).isNotEmpty) {
        final list = (pillars['documents'] as List)
            .map((d) => OriginalDocumentItem.fromMap(Map<String, dynamic>.from(d as Map)))
            .toList();
        _employeeDocuments[empId] = list;
        if (empId == _activeEmpId) {
          _originalDocuments = list;
        }
        notifyListeners();
        return list;
      }
    } catch (_) {}
    _employeeDocuments[empId] = _employeeDocuments[empId] ?? [];
    return _employeeDocuments[empId]!;
  }

  int get allStaffDocsCount {
    int count = 0;
    for (final e in _employees) {
      if (e.hasAttendanceAndGrooming && e.roleType != 'ceo') {
        count += getEmployeeDocuments(e.id).length;
      }
    }
    return count;
  }

  int get allStaffSubmittedCount {
    int count = 0;
    for (final e in _employees) {
      if (e.hasAttendanceAndGrooming && e.roleType != 'ceo') {
        count += getEmployeeDocuments(e.id).where((d) => d.status == DocumentSubmissionStatus.submitted).length;
      }
    }
    return count;
  }

  int get allStaffPendingCount => allStaffDocsCount - allStaffSubmittedCount;

  int get totalOriginalsCount => _originalDocuments.length;
  int get submittedOriginalsCount =>
      _originalDocuments.where((d) => d.status == DocumentSubmissionStatus.submitted).length;
  int get pendingOriginalsCount => _originalDocuments.where((d) => d.status == DocumentSubmissionStatus.pending).length;
  int get verifyingOriginalsCount =>
      _originalDocuments.where((d) => d.status == DocumentSubmissionStatus.verifying).length;

  double get documentsSubmissionRatio {
    if (_originalDocuments.isEmpty) return 0.0;
    final mandatory = _originalDocuments.where((d) => d.isMandatory).toList();
    if (mandatory.isEmpty) return 0.0;
    final submittedMandatory = mandatory.where((d) => d.status == DocumentSubmissionStatus.submitted).length;
    return submittedMandatory / mandatory.length;
  }

  // Profile Pillar 3: Calendar Month System (Full Calendar Month: Jan-Dec, 28/29/30/31 days)
  // Tuesday is company weekoff; any Tuesday attendance is recorded as Overtime (OT).
  int get totalCalendarDaysInCurrentMonth {
    final now = DateTime.now();
    return DateTime(now.year, now.month + 1, 0).day;
  }

  int get totalWorkingDaysInMonth {
    final now = DateTime.now();
    int workingDays = 0;
    final totalDays = DateTime(now.year, now.month + 1, 0).day;
    for (int d = 1; d <= totalDays; d++) {
      final date = DateTime(now.year, now.month, d);
      if (date.weekday != DateTime.tuesday) {
        workingDays++;
      }
    }
    return workingDays;
  }

  int daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

  int get workingDaysAttended {
    if (currentEmployee.isOtm || currentEmployee.roleType == 'ceo') {
      return totalWorkingDaysInMonth;
    }
    final row = currentEmployeeHrAttendanceRow;
    if (row != null) {
      return row.presentDaysCount + (row.lateCount <= HrEmployeeAttendanceRow.maxAllowedLates ? row.lateCount : HrEmployeeAttendanceRow.maxAllowedLates) + row.mnwDaysCount;
    }
    final now = DateTime.now();
    final logins = _attendancePunches
        .where(
          (p) =>
              p.enrollNumber == _activeEmpId &&
              p.punchType == AttendancePunchType.login &&
              p.timestamp.year == now.year &&
              p.timestamp.month == now.month,
        )
        .map((p) => '${p.timestamp.year}-${p.timestamp.month}-${p.timestamp.day}')
        .toSet();
    return logins.length;
  }

  /// Number of Tuesday Overtime days worked in current month
  int get tuesdayOvertimeDaysAttended {
    final now = DateTime.now();
    final row = currentEmployeeHrAttendanceRow;
    if (row != null) {
      int otCount = 0;
      for (final entry in row.days.entries) {
        final d = entry.key;
        final rec = entry.value;
        try {
          final dt = DateTime(now.year, now.month, d);
          if (dt.weekday == DateTime.tuesday &&
              (rec.type == HrAttendanceDayType.present || rec.type == HrAttendanceDayType.mnw)) {
            otCount++;
          }
        } catch (_) {}
      }
      return otCount;
    }
    final otLogins = _attendancePunches
        .where(
          (p) =>
              p.enrollNumber == _activeEmpId &&
              p.punchType == AttendancePunchType.login &&
              p.timestamp.year == now.year &&
              p.timestamp.month == now.month &&
              p.timestamp.weekday == DateTime.tuesday,
        )
        .map((p) => '${p.timestamp.year}-${p.timestamp.month}-${p.timestamp.day}')
        .toSet();
    return otLogins.length;
  }

  double get monthlyAttendancePercentage {
    if (currentEmployee.isOtm || currentEmployee.roleType == 'ceo') {
      return 100.0;
    }
    final row = currentEmployeeHrAttendanceRow;
    if (row != null) {
      final total = row.recordedDaysCount > 0 ? row.recordedDaysCount : totalWorkingDaysInMonth;
      return ((workingDaysAttended / total) * 100.0).clamp(0.0, 100.0);
    }
    final totalDays = totalWorkingDaysInMonth;
    final attended = workingDaysAttended;
    if (totalDays <= 0 || attended == 0) return 0.0;
    return ((attended / totalDays) * 100.0).clamp(0.0, 100.0);
  }

  // Ring 3: Grooming Audits (Daily Attire & Uniform Compliance - 50 Pts Max converted to %)
  List<GroomingAuditItem> _groomingAudits = [];
  List<GroomingAuditItem> get groomingAudits => _groomingAudits;
  List<GroomingAuditItem> get currentEmployeeGroomingAudits =>
      _groomingAudits.where((g) => g.empId == _activeEmpId).toList();

  int getEmployeeGroomingDailyPoints(String empId) {
    if (empId == 'MN-CEO01' || empId == 'MN-TL1002') return 50;
    final audits = getEmployeeGroomingAudits(empId);
    if (audits.isEmpty) return 50; // Standard compliant baseline
    return audits.first.pointsEarned.clamp(0, 50);
  }

  double getEmployeeGroomingPercentage(String empId) {
    if (empId == 'MN-CEO01' || empId == 'MN-TL1002') return 100.0;
    final audits = getEmployeeGroomingAudits(empId);
    if (audits.isEmpty) return 100.0; // Standard compliant baseline
    final pts = getEmployeeGroomingDailyPoints(empId);
    return ((pts / 50.0) * 100.0).clamp(0.0, 100.0);
  }

  int get groomingDailyPoints => getEmployeeGroomingDailyPoints(_activeEmpId);
  double get groomingPercentage => getEmployeeGroomingPercentage(_activeEmpId);
  int get groomingScore => groomingPercentage.round();

  // Ring 4: Individual Sales Revenue Tracker
  List<SalesRecord> _salesRecords = [];
  final double _monthlySalesTarget = 2500000.0; // ₹25 Lakhs
  List<SalesRecord> get salesRecords => _salesRecords;
  List<SalesRecord> get currentEmployeeSalesRecords => _salesRecords.where((s) => s.empId == _activeEmpId).toList();

  double get totalSalesAchieved =>
      currentEmployeeSalesRecords.where((s) => _isCurrentMonth(s.date)).fold(0.0, (sum, s) => sum + s.amountInInr);
  double get monthlySalesTarget => _monthlySalesTarget;
  double get salesAchievementPercentage =>
      _monthlySalesTarget <= 0 ? 100.0 : ((totalSalesAchieved / _monthlySalesTarget) * 100.0).clamp(0.0, 150.0);

  // Ring 5: Permission & Late Arrivals Account (4.0 hrs monthly balance + 1 CL rule)
  List<PermissionRecord> _permissionRecords = [];
  final double _monthlyPermissionHoursLimit = 4.0;
  final int _monthlyCasualLeavesLimit = 1;

  // Emergency Medical Leaves (with Mandatory Prescription <= 150 KB)
  List<MedicalLeaveRecord> _medicalLeaveRecords = [];

  // Acceptance Pop-up Notifications (Dispatched to HR, CEO, and TL)
  final List<AcceptancePopupNotification> _acceptancePopups = [];
  List<AcceptancePopupNotification> get acceptancePopups => _acceptancePopups;

  /// Returns the latest active unacknowledged acceptance popup for the active session user
  /// (Permanently disabled as emergency leave & permission acceptance portals are eliminated)
  AcceptancePopupNotification? get currentAcceptancePopupForActiveUser {
    final unacked = _acceptancePopups
        .where((p) => p.isTargetedFor(empId: activeEmpId, roleType: activeRole) && !_isBeforeMyJoin(p.timestamp))
        .toList();
    return unacked.isNotEmpty ? unacked.first : null;
  }

  void acknowledgeAcceptancePopup(String popupId) {
    final idx = _acceptancePopups.indexWhere((p) => p.id == popupId);
    if (idx != -1) {
      _acceptancePopups[idx].acknowledgeBy(activeEmpId);
      notifyListeners();
    }
  }

  void dismissAllAcceptancePopupsForActiveUser() {
    for (final popup in _acceptancePopups) {
      popup.acknowledgeBy(activeEmpId);
    }
    notifyListeners();
  }

  /// Returns designated Team Lead for an employee (department-aware: accounts team, showroom, online, etc.)
  Employee? getTeamLeadForEmployee(String empId) {
    final emp = _employees.firstWhere((e) => e.id == empId, orElse: () => _employees.first);
    final empDept = emp.dept.toLowerCase().trim();

    // 1. Direct match: lead in the exact same department
    final deptLeads = _employees
        .where(
          (e) =>
              (e.roleType == 'team_lead' || e.roleType == 'dept_head' || e.isTeamLead) &&
              e.dept.toLowerCase().trim() == empDept &&
              e.id != emp.id,
        )
        .toList();
    if (deptLeads.isNotEmpty) return deptLeads.first;

    // 2. If employee belongs to Online Team, E-Commerce, or External Support Staff, Praveenkumar M is designated lead
    if (empDept.contains('online') || empDept.contains('e-commerce') || empDept.contains('external')) {
      final otm = _employees.where((e) => e.id == 'MN-TL1002').toList();
      if (otm.isNotEmpty) return otm.first;
    }

    // 3. Fallback: Any active department lead or team lead
    final anyLead = _employees
        .where((e) => (e.roleType == 'team_lead' || e.roleType == 'dept_head' || e.isTeamLead) && e.id != emp.id)
        .toList();
    return anyLead.isNotEmpty ? anyLead.first : null;
  }

  /// Dispatches an official acceptance pop-up and push notification to HR, CEO, and TL
  void dispatchAcceptanceNotification({
    required AcceptanceRequestType requestType,
    required String employeeId,
    required String employeeName,
    required String durationOrDays,
    required String reason,
    required String approvedBy,
    String? requesterRole,
    String? department,
  }) {
    final now = DateTime.now();
    final emp =
        _employees.firstWhereOrNull((e) => e.id == employeeId) ??
        Employee.simple(id: employeeId, name: employeeName, role: '');
    final empRole = requesterRole ?? emp.role;
    final empDept = department ?? emp.dept;

    // Resolve designated leadership recipients: HR, CEO, and TL
    final tl = getTeamLeadForEmployee(employeeId);
    final hr =
        _employees.firstWhereOrNull((e) => e.roleType == 'hr' || e.id == 'MN-HR1001') ??
        Employee.simple(id: 'MN-HR1001', name: 'HR', role: '');
    final ceo =
        _employees.firstWhereOrNull((e) => e.roleType == 'ceo' || e.id == 'MN-CEO01') ??
        Employee.simple(id: 'MN-CEO01', name: 'CEO', role: '');

    final isPerm = requestType == AcceptanceRequestType.permission;
    final typeLabel = isPerm ? 'Permission Request' : 'Leave Request';
    final title = '✅ $typeLabel Accepted: ${emp.name}';
    final message =
        '$typeLabel ($durationOrDays) for ${emp.name} ($empRole) has been accepted by $approvedBy. Reason: "$reason".';

    final targetEmpIds = <String>{
      employeeId,
      hr.id,
      ceo.id,
      if (tl != null) tl.id,
      'MN-CEO01',
      'MN-HR1001',
      'MN-TL1002',
    }.toList();

    // 1. In-App Pop-up notification record (shows floating card to HR, CEO, TL)
    final popup = AcceptancePopupNotification(
      id: 'ACCEPT-${now.millisecondsSinceEpoch}',
      title: title,
      message: message,
      requestType: requestType,
      employeeId: employeeId,
      employeeName: emp.name,
      employeeRole: empRole,
      employeeDept: empDept,
      durationOrDays: durationOrDays,
      reason: reason,
      approvedBy: approvedBy,
      timestamp: now,
      targetRoles: const ['hr', 'ceo', 'team_lead'],
      targetEmpIds: targetEmpIds,
    );

    _acceptancePopups.insert(0, popup);

    // 2. High-importance Native Push Notification (Lock screen & heads-up)
    PushNotificationService().showNotification(
      id: popup.id,
      title: title,
      body:
          '$message Notified to HR (${hr.name}), CEO (${ceo.name}), and TL${tl == null ? '' : ' (${tl.name})'}.',
      payload: isPerm ? 'permission_accepted' : 'leave_accepted',
    );

    // 3. Official Company Notification Center entry (Bell Icon on Top Bar)
    _companyNotifications.insert(
      0,
      CompanyNotification(
        id: 'NOTIF-${popup.id}',
        title: title,
        content:
            '$message\n\n📢 Official Distribution: HR (${hr.name}), CEO (${ceo.name}), and Team Lead (TL)${tl == null ? '' : ' ${tl.name}'}.',
        type: CompanyNotificationType.broadcastNotice,
        timestamp: now,
        senderName: approvedBy,
        senderRole: 'Executive Approval Authority',
        actionTag: isPerm ? 'PERM_ACCEPTED' : 'LEAVE_ACCEPTED',
        targetEmpIds: targetEmpIds,
      ),
    );
    _notifiedCompanyNotifIds.add('NOTIF-${popup.id}');
    _firebaseEmployeeService.saveCompanyNotification(_companyNotifications.first).catchError((err) {
      debugPrint('Firestore acceptance notice note: $err');
    });

    notifyListeners();
  }

  // HR Google Sheet Live Attendance State
  HrMonthlyAttendanceSheet? _hrAttendanceSheet;
  HrMonthlyAttendanceSheet? get hrAttendanceSheet =>
      _monthlyAttendanceSheets[_selectedAttendanceMonth] ?? _hrAttendanceSheet;

  @visibleForTesting
  void setAttendanceSheetForTesting(HrMonthlyAttendanceSheet sheet) {
    _hrAttendanceSheet = sheet;
    _monthlyAttendanceSheets[_selectedAttendanceMonth] = sheet;
    notifyListeners();
  }

  int _selectedAttendanceMonth = DateTime.now().month; // Defaults to the current month
  int get selectedAttendanceMonth => _selectedAttendanceMonth;

  final Map<int, HrMonthlyAttendanceSheet> _monthlyAttendanceSheets = {};
  Map<int, HrMonthlyAttendanceSheet> get monthlyAttendanceSheets => _monthlyAttendanceSheets;

  bool _isLoadingAttendanceSheet = false;
  bool get isLoadingAttendanceSheet => _isLoadingAttendanceSheet;

  String? _attendanceSheetError;
  String? get attendanceSheetError => _attendanceSheetError;

  DateTime? _attendanceSheetLastSynced;
  DateTime? get attendanceSheetLastSynced => _attendanceSheetLastSynced;

  /// Find attendance row for the current active employee
  HrEmployeeAttendanceRow? get currentEmployeeHrAttendanceRow {
    final sheet = hrAttendanceSheet;
    if (sheet == null) return null;
    return sheet.findForEmployee(name: currentEmployee.name, empNo: currentEmployee.empNo);
  }

  /// List of all staff present in Google Sheets
  List<GoogleSheetEmployeeEntry> get allGoogleSheetEmployees {
    final sheet = hrAttendanceSheet;
    if (sheet == null) return [];
    return sheet.allSheetStaff;
  }

  /// List of unassigned employee entries present in Google Sheets but not yet registered in the active workforce
  List<GoogleSheetEmployeeEntry> get unassignedGoogleSheetEmployees {
    final sheet = hrAttendanceSheet;
    if (sheet == null) return [];

    final activeEmpNos = _employees
        .map((e) => (e.empNo.trim().isNotEmpty ? e.empNo.trim() : e.id.trim()).toLowerCase())
        .toSet();
    final activeNames = _employees.map((e) => e.name.trim().toLowerCase()).toSet();

    return sheet.allSheetStaff.where((entry) {
      final empNoClean = entry.empNo.trim().toLowerCase();
      final nameClean = entry.name.trim().toLowerCase();
      if (empNoClean.isEmpty) return false;
      if (activeEmpNos.contains(empNoClean)) return false;

      // Digits match check
      final numClean = empNoClean.replaceAll(RegExp(r'[^0-9]'), '');
      if (numClean.isNotEmpty) {
        final matchesAnyActive = _employees.any((e) {
          final eNum = (e.empNo.trim().isNotEmpty ? e.empNo : e.id).replaceAll(RegExp(r'[^0-9]'), '');
          return eNum.isNotEmpty && eNum == numClean;
        });
        if (matchesAnyActive) return false;
      }

      if (activeNames.any((n) => n == nameClean || n.contains(nameClean) || nameClean.contains(n))) {
        return false;
      }
      return true;
    }).toList();
  }

  /// Active attendance rows matching registered employees in the workforce
  List<HrEmployeeAttendanceRow> get activeAttendanceSheetRows {
    final sheet = hrAttendanceSheet;
    if (sheet == null) return [];
    final activeStaff = _employees.where((e) => e.hasAttendanceAndGrooming && e.roleType != 'ceo').toList();
    final activeNos = activeStaff.map((e) => e.empNo.trim().isNotEmpty ? e.empNo.trim() : e.id.trim()).toSet();
    final activeNames = activeStaff.map((e) => e.name.trim().toLowerCase()).toSet();
    return sheet.getActiveRowsFor(activeNos, activeNames);
  }

  /// Registered attendance-tracked staff whose EMP number/name is not present
  /// in the selected month's Google Sheet. Informational only — HR decides
  /// whether to relieve anyone; nothing is deleted automatically.
  List<Employee> get staffMissingFromAttendanceSheet {
    final sheet = hrAttendanceSheet;
    if (sheet == null || sheet.allSheetStaff.isEmpty) return [];
    final sheetEmpNos = sheet.allSheetStaff.map((s) => s.empNo.trim().toLowerCase()).toSet();
    final sheetNames = sheet.allSheetStaff.map((s) => s.name.trim().toLowerCase()).where((n) => n.isNotEmpty).toSet();
    return _employees.where((e) {
      if (!e.hasAttendanceAndGrooming || e.isCeo || e.isHr) return false;
      if (e.empNo.trim().isEmpty) return false;
      final name = e.name.trim().toLowerCase();
      return !sheetEmpNos.contains(e.empNo.trim().toLowerCase()) && !sheetNames.contains(name);
    }).toList();
  }

  /// Switch the active attendance review month (1..12) and load its sheet from Google Sheets if needed
  Future<void> selectAttendanceMonth(int month) async {
    _selectedAttendanceMonth = month;
    if (!_monthlyAttendanceSheets.containsKey(month)) {
      _isLoadingAttendanceSheet = true;
      _attendanceSheetError = null;
      notifyListeners();

      try {
        final sheet = await GoogleSheetsAttendanceService.fetchAttendanceSheetForMonth(month);
        _monthlyAttendanceSheets[month] = sheet;
        if (month == DateTime.now().month) {
          _hrAttendanceSheet = sheet;
        }
      } catch (e) {
        _attendanceSheetError = e.toString();
        debugPrint('Error loading sheet for month $month: $e');
      } finally {
        _isLoadingAttendanceSheet = false;
        notifyListeners();
      }
    } else {
      notifyListeners();
    }
  }

  /// Sync live Google Sheets Attendance
  Future<void> syncGoogleSheetsAttendance({bool notifyIfUpdated = true, bool forceRefresh = false, int? month}) async {
    if (!kIsWeb && Platform.environment.containsKey('FLUTTER_TEST')) {
      _isLoadingAttendanceSheet = false;
      return;
    }
    _isLoadingAttendanceSheet = true;
    _attendanceSheetError = null;
    notifyListeners();

    int targetMonthForNotice = month ?? _selectedAttendanceMonth;
    try {
      final targetMonth = month ?? _selectedAttendanceMonth;
      targetMonthForNotice = targetMonth;
      final res = await GoogleSheetsAttendanceService.fetchAttendanceSheet(
        month: targetMonth,
        forceRefresh: forceRefresh,
      );
      _hrAttendanceSheet = res.sheet;
      _monthlyAttendanceSheets[targetMonth] = res.sheet;
      _attendanceSheetLastSynced = DateTime.now();

      // NOTE: Syncing is read-only. It previously auto-deleted (from Firestore)
      // any employee missing from the fetched sheet, which ran on every device
      // at startup and could wipe real staff when the wrong tab/month or a
      // partial sheet came back. Staff missing from the sheet are now only
      // surfaced via [staffMissingFromAttendanceSheet] for HR to review and
      // relieve manually.

      if (notifyIfUpdated && res.updatedDays.isNotEmpty) {
        final rawTitle = _hrAttendanceSheet?.monthTitle.trim() ?? '';
        final monthName = rawTitle.isNotEmpty
            ? (rawTitle.substring(0, 1).toUpperCase() + rawTitle.substring(1).toLowerCase())
            : (GoogleSheetsAttendanceService.monthNames[targetMonthForNotice] ?? '');
        final sortedDays = res.updatedDays.toSet().toList()..sort();
        final daysStr = sortedDays.length == 1
            ? '$monthName ${sortedDays.first}'
            : '$monthName ${sortedDays.first}–${sortedDays.last}';
        // Checkpoint: hold the notice back if the sheet has problems.
        if (checkAttendanceBeforePublish(daysStr).problemCount > 0) {
          _heldAttendanceBroadcast = daysStr;
        } else {
          broadcastAttendanceUpdateNotification(daysStr);
        }
      }
    } catch (e) {
      _attendanceSheetError = e.toString();
    } finally {
      _isLoadingAttendanceSheet = false;
      notifyListeners();
    }
  }

  /// On-demand force refresh from live Google Sheets (returns true on success)
  Future<bool> refreshGoogleSheetsAttendance({int? month}) async {
    try {
      await syncGoogleSheetsAttendance(notifyIfUpdated: false, forceRefresh: true, month: month);
      return _attendanceSheetError == null;
    } catch (e) {
      return false;
    }
  }

  static const newHireNotInSheetMessage =
      'No name or employee number found in the attendance. Make a new entry in Thumb impression '
      'and update in google sheets along with the employee number and name.';

  /// New Hire checkpoint. A new staff member can only be added when their
  /// employee number (with a name) is in the HR attendance Google Sheet and
  /// nobody with that number or name is in the database yet.
  /// Outside support staff have no thumb impression, so they skip the sheet.
  NewHireCheck checkNewHire({required String empNo, required String name, bool outsideSupport = false}) {
    final number = empNo.trim();
    final cleanName = _normName(name);
    if (number.isEmpty) {
      return const NewHireCheck(
        NewHireCheckResult.missingNumber,
        'Enter the employee number from the attendance sheet.',
      );
    }

    final existing =
        findHiredEmployeeByIdOrEmpNo(number) ??
        (cleanName.isEmpty ? null : _employees.firstWhereOrNull((e) => _normName(e.name) == cleanName));
    if (existing != null) {
      final existingNo = existing.empNo.trim().isNotEmpty ? existing.empNo.trim() : existing.id;
      return NewHireCheck(
        NewHireCheckResult.alreadyHired,
        'Already filled up in the name ${existing.name} under the employee number $existingNo.',
        existing: existing,
      );
    }
    if (outsideSupport) return const NewHireCheck(NewHireCheckResult.ok, '');

    final sheetStaff = allGoogleSheetEmployees;
    if (sheetStaff.isEmpty) {
      return const NewHireCheck(
        NewHireCheckResult.sheetUnavailable,
        'Could not read the attendance Google Sheet. Check the internet and tap "Sync Sheets", then try again.',
      );
    }
    final digits = number.replaceAll(RegExp(r'[^0-9]'), '');
    final entry = sheetStaff.firstWhereOrNull((e) {
      final no = e.empNo.trim();
      if (no.isEmpty || e.name.trim().isEmpty) return false;
      if (no.toLowerCase() == number.toLowerCase()) return true;
      final noDigits = no.replaceAll(RegExp(r'[^0-9]'), '');
      return digits.isNotEmpty && noDigits.isNotEmpty && int.tryParse(noDigits) == int.tryParse(digits);
    });
    if (entry == null) {
      return const NewHireCheck(NewHireCheckResult.notInSheet, newHireNotInSheetMessage);
    }
    if (cleanName.isNotEmpty && _normName(entry.name) != cleanName) {
      return NewHireCheck(
        NewHireCheckResult.nameMismatch,
        'Employee number ${entry.empNo.trim()} is in the attendance sheet as "${entry.name.trim()}". '
        'Use that name, or correct the Google Sheet first.',
        sheetEntry: entry,
      );
    }
    return NewHireCheck(NewHireCheckResult.ok, '', sheetEntry: entry);
  }

  static String _normName(String n) => n.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// Check whether an employee ID/Number is already registered in the active workforce
  Employee? findHiredEmployeeByIdOrEmpNo(String query) {
    final clean = query.trim().toLowerCase();
    if (clean.isEmpty) return null;

    final cleanDigits = clean.replaceAll(RegExp(r'[^0-9]'), '');

    for (final emp in _employees) {
      final idLower = emp.id.trim().toLowerCase();
      final empNoLower = emp.empNo.trim().toLowerCase();

      if (idLower == clean || empNoLower == clean) {
        return emp;
      }

      // If digits exist, match normalized numeric portion
      if (cleanDigits.isNotEmpty) {
        final idDigits = emp.id.replaceAll(RegExp(r'[^0-9]'), '');
        final empNoDigits = emp.empNo.replaceAll(RegExp(r'[^0-9]'), '');
        if (empNoDigits == cleanDigits || (idDigits.isNotEmpty && idDigits == cleanDigits)) {
          return emp;
        }
      }
    }
    return null;
  }

  /// Search Google Sheets roster for an employee ID or Name
  List<GoogleSheetEmployeeEntry> findGoogleSheetEmployees(String query, {bool unassignedOnly = false}) {
    final clean = query.trim().toLowerCase();
    if (clean.isEmpty) return [];

    final cleanDigits = clean.replaceAll(RegExp(r'[^0-9]'), '');
    final sourceList = unassignedOnly ? unassignedGoogleSheetEmployees : allGoogleSheetEmployees;

    return sourceList.where((entry) {
      final empNoLower = entry.empNo.trim().toLowerCase();
      final nameLower = entry.name.trim().toLowerCase();

      if (empNoLower == clean) return true;
      if (cleanDigits.isNotEmpty) {
        final entryDigits = entry.empNo.replaceAll(RegExp(r'[^0-9]'), '');
        if (entryDigits.isNotEmpty && entryDigits == cleanDigits) return true;
        if (entry.sNo.toString() == cleanDigits) return true;
      }
      if (nameLower.contains(clean)) return true;
      return false;
    }).toList();
  }

  /// Formats raw attendance date input into one clean date: the latest day
  /// the update covers, e.g. "1 NOVEMBER ... 15 NOVEMBER" -> "November 15th",
  /// "15 Nov" -> "November 15th", "1-22" -> "November 22nd".
  static String formatAttendanceDateLabel(String rawInput, {String? defaultMonth}) =>
      formatAttendanceDate(rawInput, defaultMonth: defaultMonth);

  // ---- Checkpoint 1: check the sheet before telling everyone ----
  String? _heldAttendanceBroadcast;

  /// Set when a sync found new days but the sheet has problems, so the
  /// "attendance updated" notice was held back for HR to review.
  String? get heldAttendanceBroadcast => _heldAttendanceBroadcast;

  AttendancePublishReport checkAttendanceBeforePublish(String dateText) {
    final sheet = hrAttendanceSheet;
    if (sheet == null) return const AttendancePublishReport(sheetMissing: true);
    final now = DateTime.now();
    final label = formatAttendanceDateLabel(
      dateText,
      defaultMonth: GoogleSheetsAttendanceService.monthNames[_selectedAttendanceMonth],
    );
    final dayMatch = RegExp(r'(\d{1,2})').firstMatch(label);
    final day = int.tryParse(dayMatch?.group(1) ?? '') ??
        (sheet.latestRecordedDay > 0 ? sheet.latestRecordedDay : now.day);
    var month = _selectedAttendanceMonth;
    GoogleSheetsAttendanceService.monthNames.forEach((k, v) {
      if (label.toLowerCase().contains(v.toLowerCase())) month = k;
    });
    final publishDate = DateTime(now.year, month, day.clamp(1, 31));
    final today = DateTime(now.year, now.month, now.day);
    final futureDate = publishDate.isAfter(today) ? label : null;

    final staff = _employees.where((e) => e.hasAttendanceAndGrooming && !e.isExternalSupport).toList();
    final missing = <String>[];
    final blanks = <String, List<int>>{};
    final lastDay = futureDate != null ? today.day : day;
    for (final e in staff) {
      final row = sheet.findForEmployee(name: e.name, empNo: e.empNo);
      if (row == null) {
        missing.add(e.name);
        continue;
      }
      final empty = <int>[];
      for (var d = 1; d <= lastDay; d++) {
        final date = DateTime(now.year, month, d);
        if (date.month != month || date.weekday == DateTime.tuesday) continue;
        final rec = row.days[d];
        if (rec == null || rec.type == HrAttendanceDayType.pendingUpdate) empty.add(d);
      }
      if (empty.isNotEmpty) blanks[e.name] = empty;
    }

    final known = <String>{
      for (final e in _employees) ...[
        e.empNo.trim().toLowerCase(),
        e.id.trim().toLowerCase(),
        e.name.trim().toLowerCase(),
      ],
    }..remove('');
    final unknown = sheet.allSheetStaff
        .where((r) => !known.contains(r.empNo.trim().toLowerCase()) && !known.contains(r.name.trim().toLowerCase()))
        .map((r) => '#${r.empNo} ${r.name}')
        .toList();

    return AttendancePublishReport(
      dateLabel: label,
      futureDate: futureDate,
      staffMissing: missing,
      blankDays: blanks,
      unknownNumbers: unknown,
    );
  }

  /// Broadcast notification to all staff that attendance has been updated
  void broadcastAttendanceUpdateNotification(String dateOrDays) {
    _heldAttendanceBroadcast = null;
    final cleanLabel = formatAttendanceDateLabel(
      dateOrDays,
      defaultMonth: _hrAttendanceSheet?.monthTitle != null
          ? (_hrAttendanceSheet!.monthTitle.substring(0, 1).toUpperCase() +
                _hrAttendanceSheet!.monthTitle.substring(1).toLowerCase())
          : 'November',
    );

    final title = '📋 $cleanLabel Attendance Update';
    final body =
        'Attendance up to $cleanLabel has been updated by HR. Please head to your attendance section and check yours.';

    // Push local notification
    PushNotificationService().showNotification(
      id: 'ATTENDANCE-UPDATE-${DateTime.now().millisecondsSinceEpoch}',
      title: title,
      body: body,
      payload: 'attendance_sheet_updated',
    );

    final notif = CompanyNotification(
      id: 'NOTIF-ATT-${DateTime.now().millisecondsSinceEpoch}',
      title: title,
      content: body,
      type: CompanyNotificationType.broadcastNotice,
      actionTag: 'ATTENDANCE',
      timestamp: DateTime.now(),
      senderName: 'HR Department',
      senderRole: 'HR Manager',
    );
    _companyNotifications.insert(0, notif);
    _notifiedCompanyNotifIds.add(notif.id);
    _firebaseEmployeeService.saveCompanyNotification(notif).catchError((err) {
      debugPrint('Firestore save attendance notification note: $err');
    });
    notifyListeners();
  }

  /// Broadcast high-priority workforce notice across app and local push notifications
  void broadcastUniversalAnnouncement({required String title, required String message, String category = 'hr'}) {
    final notif = CompanyNotification(
      id: 'NOTIF-NOTICE-${DateTime.now().millisecondsSinceEpoch}',
      title: title,
      content: message,
      type: CompanyNotificationType.broadcastNotice,
      timestamp: DateTime.now(),
      senderName: category == 'ceo' ? 'M N Naveenraaj' : 'HR Department',
      senderRole: category == 'ceo' ? 'Managing Director & CEO' : 'HR Manager',
    );
    PushNotificationService().showNotification(id: notif.id, title: title, body: message, payload: 'workforce_notice');
    _companyNotifications.insert(0, notif);
    _notifiedCompanyNotifIds.add(notif.id);
    _firebaseEmployeeService.saveCompanyNotification(notif).catchError((err) {
      debugPrint('Firestore save universal notice note: $err');
    });
    notifyListeners();
  }

  List<PermissionRecord> get permissionRecords => _permissionRecords;
  List<PermissionRecord> get allPendingPermissions => _permissionRecords
      .where(
        (p) =>
            p.status == 'Pending' ||
            p.status == 'Pending HR & CEO' ||
            p.status == 'Pending CEO' ||
            p.status == 'Granted by HR (Pending CEO Approval)',
      )
      .toList();
  List<PermissionRecord> get allApprovedPermissions => _permissionRecords.where((p) => p.status == 'Approved').toList();

  List<PermissionRecord> get pendingHrPermissions => _permissionRecords.where((p) => p.isPendingHr).toList();
  List<PermissionRecord> get pendingCeoPermissions => _permissionRecords.where((p) => p.isPendingCeo).toList();

  List<MedicalLeaveRecord> get medicalLeaveRecords => _medicalLeaveRecords;
  List<MedicalLeaveRecord> get allPendingMedicalLeaves =>
      _medicalLeaveRecords.where((m) => m.status != 'Approved' && m.status != 'Rejected').toList();
  List<MedicalLeaveRecord> get pendingHrMedicalLeaves => _medicalLeaveRecords.where((m) => m.isPendingHr).toList();
  List<MedicalLeaveRecord> get pendingCeoMedicalLeaves => _medicalLeaveRecords.where((m) => m.isPendingCeo).toList();

  List<PermissionRecord> get currentEmployeePermissionRecords =>
      _permissionRecords.where((p) => p.empId == _activeEmpId).toList();

  List<MedicalLeaveRecord> get currentEmployeeMedicalLeaves =>
      _medicalLeaveRecords.where((m) => m.empId == _activeEmpId).toList();

  List<PermissionRecord> get currentEmployeeCurrentMonthPermissionRecords =>
      currentEmployeePermissionRecords.where((p) => _isCurrentMonth(p.date)).toList();

  double get monthlyPermissionHoursLimit => _monthlyPermissionHoursLimit;
  int get monthlyCasualLeavesLimit => _monthlyCasualLeavesLimit;

  double get totalPermissionHoursUsed => currentEmployeeCurrentMonthPermissionRecords
      .where((p) => !p.isCasualLeave && p.status != 'Rejected')
      .fold(0.0, (sum, p) => sum + p.actualHoursUsed);

  double get permissionHoursRemaining =>
      (_monthlyPermissionHoursLimit - totalPermissionHoursUsed).clamp(0.0, _monthlyPermissionHoursLimit);

  bool get isPermissionExcessHalfDay => totalPermissionHoursUsed > _monthlyPermissionHoursLimit;

  int get casualLeavesUsed => currentEmployeeCurrentMonthPermissionRecords.where((p) => p.isCasualLeave).length;

  double get salaryDeductionDays {
    double count = 0.0;
    if (casualLeavesUsed > _monthlyCasualLeavesLimit) {
      count += (casualLeavesUsed - _monthlyCasualLeavesLimit).toDouble();
    }
    if (isPermissionExcessHalfDay) {
      count += 0.5; // Excess hours over 4.0 considered as half day leave
    }
    return count;
  }

  // Ring 6: Customer Conduct & Jewellery Ethics
  final double _conductScore = 0.0;
  double get conductScore => _conductScore;

  // Social Cause Pillar 5 State
  List<SocialCauseItem> _socialCauses = [];
  List<SocialCauseItem> get socialCauses => _socialCauses;
  List<SocialCauseItem> get pendingSocialCauses => _socialCauses.where((c) => c.isPending).toList();
  List<SocialCauseItem> get approvedSocialCauses => _socialCauses.where((c) => c.isApproved).toList();
  List<SocialCauseItem> get currentEmployeeSocialCauses => _socialCauses.where((c) => c.empId == _activeEmpId).toList();

  // ---- Social cause goals, set by each person and changeable any time ----
  // Two goals: an amount (e.g. ₹5,000 a month) and a number of good deeds
  // (e.g. 1 a day or 20 a month). Only approved deeds count toward them.
  static const double defaultSocialAmountGoal = 5000;
  static const int defaultSocialCountGoal = 20;
  double _socialAmountGoal = defaultSocialAmountGoal;
  String _socialAmountPeriod = 'month'; // 'day' | 'month'
  int _socialCountGoal = defaultSocialCountGoal;
  String _socialCountPeriod = 'month'; // 'day' | 'month'

  double get socialAmountGoal => _socialAmountGoal;
  String get socialAmountPeriod => _socialAmountPeriod;
  int get socialCountGoal => _socialCountGoal;
  String get socialCountPeriod => _socialCountPeriod;

  /// The amount goal for the whole month (a daily goal times the days in it).
  double socialAmountGoalForMonth(DateTime m) =>
      _socialAmountPeriod == 'day' ? _socialAmountGoal * DateTime(m.year, m.month + 1, 0).day : _socialAmountGoal;

  /// The deeds goal for the whole month (a daily goal times the days in it).
  int socialCountGoalForMonth(DateTime m) =>
      _socialCountPeriod == 'day' ? _socialCountGoal * DateTime(m.year, m.month + 1, 0).day : _socialCountGoal;

  /// My approved deeds in [d]'s month (or only on [d] when [dayOnly]).
  List<SocialCauseItem> myApprovedSocialCauses(DateTime d, {bool dayOnly = false}) => _socialCauses
      .where(
        (c) =>
            c.empId == _activeEmpId &&
            c.isApproved &&
            c.date.year == d.year &&
            c.date.month == d.month &&
            (!dayOnly || c.date.day == d.day),
      )
      .toList();

  void setSocialGoals({
    required double amount,
    required String amountPeriod,
    required int count,
    required String countPeriod,
  }) {
    _socialAmountGoal = amount.clamp(1, 10000000).toDouble();
    _socialAmountPeriod = amountPeriod == 'day' ? 'day' : 'month';
    _socialCountGoal = count.clamp(1, 1000);
    _socialCountPeriod = countPeriod == 'day' ? 'day' : 'month';
    notifyListeners();
    _firebaseEmployeeService
        .saveEmployeePillar(
          empId: _activeEmpId,
          pillarKey: 'socialGoals',
          data: {
            'amount': _socialAmountGoal,
            'amountPeriod': _socialAmountPeriod,
            'count': _socialCountGoal,
            'countPeriod': _socialCountPeriod,
          },
        )
        .catchError((Object e) => debugPrint('Saving social goals failed: $e'));
  }

  // Company Universal Notification Feed (Birthdays, Milestones, Social Deeds, Management Broadcasts, SOP To-Dos)
  List<CompanyNotification> _companyNotifications = [];
  List<CompanyNotification> get companyNotifications => _companyNotifications;

  /// Notices each person cleared one by one on this device (staff id ->
  /// notice ids). Today's celebrations are added to the list by the app
  /// itself, so they have no saved notice to mark as cleared.
  final Map<String, List<String>> _clearedNoticeIds = {};
  static const _maxClearedNotices = 500;

  List<CompanyNotification> get activeCompanyNotifications {
    final now = DateTime.now();
    final cleared = {...?_clearedNoticeIds[_activeEmpId]};
    final list = _companyNotifications.where((n) {
      if (!n.isValid ||
          _isStaleOverdueNotice(n) ||
          n.isDismissedBy(_activeEmpId) ||
          cleared.contains(n.id) ||
          !n.isTargetedFor(_activeEmpId) ||
          _isBeforeMyJoin(n.timestamp)) {
        return false;
      }
      final isCeleb = n.type == CompanyNotificationType.birthday || n.type == CompanyNotificationType.anniversary;
      if (isCeleb) return celebrationStillShown(celebrationDay(n.id, n.timestamp), now: now);
      return true;
    }).toList();

    // Ensure active celebration events for today are guaranteed in the notification feed
    for (final event in todayCelebrations) {
      final isSelf =
          _activeEmpId == event.employeeId ||
          currentEmployee.id == event.employeeId ||
          (isCeo && event.employeeId == 'MN-CEO01') ||
          (isHr && (event.employeeId == 'MN-HR001' || event.employeeId == 'MN-HR1001'));

      final notifId = isSelf
          ? 'NOTIF-MYCELEB-${event.type}-${event.employeeId}-${now.year}_${now.month}_${now.day}'
          : 'NOTIF-CELEB-${event.type}-${event.employeeId}-${now.year}_${now.month}_${now.day}';

      if (!cleared.contains(notifId) && !list.any((n) => n.id == notifId)) {
        list.insert(
          0,
          CompanyNotification(
            id: notifId,
            title: isSelf
                ? (event.type == 'birthday'
                      ? '🎉 Happy Birthday ${event.employeeName}! 🎂'
                      : '💍 Happy Wedding Anniversary ${event.employeeName}! 💐')
                : (event.type == 'birthday'
                      ? '🎂 Birthday Celebration Today!'
                      : '💐 Wedding Anniversary Celebration Today!'),
            content: isSelf ? event.message : event.othersMessage,
            type: event.type == 'birthday' ? CompanyNotificationType.birthday : CompanyNotificationType.anniversary,
            timestamp: now,
            senderName: 'M N Naveenraaj',
            senderRole: 'Managing Director & CEO',
            targetEmpIds: isSelf ? [event.employeeId] : const [],
          ),
        );
      }
    }

    list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return list;
  }

  /// Notices, alerts and popups from before the signed-in person joined
  /// are not theirs to see. Staff without a recorded join date see all.
  bool _isBeforeMyJoin(DateTime t) {
    final joined = currentEmployee.joinedAt;
    if (joined == null || _activeEmpId.isEmpty) return false;
    return t.isBefore(joined.subtract(const Duration(minutes: 1)));
  }

  int get unreadNotificationCount => activeCompanyNotifications.where((n) => !n.isReadBy(_activeEmpId)).length;
  final Set<String> _notifiedCompanyNotifIds = {};
  bool _initialCompanyNotifsLoaded = false;
  int _notifSequence = 0;

  // Personal Notes (Strictly private & confidential per active user)
  List<PersonalNote> _personalNotes = [];
  List<PersonalNote> get myPersonalNotes {
    final list = _personalNotes.where((n) => n.ownerEmpId == _activeEmpId).toList();
    list.sort((a, b) {
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return list;
  }

  void _syncAndPushIncomingNotifications(List<CompanyNotification> remoteNotifs) {
    if (!_initialCompanyNotifsLoaded) {
      _initialCompanyNotifsLoaded = true;
      final now = DateTime.now();
      for (final notif in remoteNotifs) {
        final isTodayCelebration =
            (notif.type == CompanyNotificationType.birthday || notif.type == CompanyNotificationType.anniversary) &&
            notif.timestamp.year == now.year &&
            notif.timestamp.month == now.month &&
            notif.timestamp.day == now.day;

        if (isTodayCelebration && !notif.isReadBy(_activeEmpId) && notif.isTargetedFor(_activeEmpId)) {
          PushNotificationService().showNotification(
            id: notif.id,
            title: notif.title,
            body: notif.content,
            payload: notif.id,
            actionLabel: NoticeLinks.of(notif, this)?.label,
          );
        }
        _notifiedCompanyNotifIds.add(notif.id);
      }
      return;
    }

    final now = DateTime.now();
    for (final notif in remoteNotifs) {
      final isCeleb =
          notif.type == CompanyNotificationType.birthday || notif.type == CompanyNotificationType.anniversary;
      if (isCeleb && !celebrationStillShown(celebrationDay(notif.id, notif.timestamp), now: now)) {
        _firebaseEmployeeService.deleteCompanyNotification(notif.id, quiet: true).catchError((_) {});
        continue;
      }

      if (!_notifiedCompanyNotifIds.contains(notif.id)) {
        _notifiedCompanyNotifIds.add(notif.id);
        // Only push if not already read by this employee and targeted for this employee
        if (!notif.isReadBy(_activeEmpId) &&
            notif.isTargetedFor(_activeEmpId) &&
            !_isBeforeMyJoin(notif.timestamp) &&
            !PushNotificationService.serverPushCovers) {
          PushNotificationService().showNotification(
            id: notif.id,
            title: notif.title,
            body: notif.content,
            payload: notif.id,
            actionLabel: NoticeLinks.of(notif, this)?.label,
          );
        }
      }
    }
  }

  bool _matchesMonthAndDay(String? dateStr, DateTime now) {
    if (dateStr == null || dateStr.trim().isEmpty) return false;
    final clean = dateStr.trim();
    final dt = DateTime.tryParse(clean);
    if (dt != null) {
      return dt.month == now.month && dt.day == now.day;
    }

    // Support month names: e.g. "19-Nov-1988", "19 November 1988", "Nov 19 1988"
    const monthNames = {
      'jan': 1,
      'feb': 2,
      'mar': 3,
      'apr': 4,
      'may': 5,
      'jun': 6,
      'jul': 7,
      'aug': 8,
      'sep': 9,
      'oct': 10,
      'nov': 11,
      'dec': 12,
      'january': 1,
      'february': 2,
      'march': 3,
      'april': 4,
      'june': 6,
      'july': 7,
      'august': 8,
      'september': 9,
      'october': 10,
      'november': 11,
      'december': 12,
    };
    final lower = clean.toLowerCase();
    for (final entry in monthNames.entries) {
      if (lower.contains(entry.key)) {
        if (entry.value != now.month) return false;
        // Check if current day appears as a number token in the date string
        final dayMatch = RegExp(r'\b0?([1-9]|[12][0-9]|3[01])\b').allMatches(lower);
        for (final m in dayMatch) {
          final val = int.tryParse(m.group(0)!);
          if (val == now.day) return true;
        }
      }
    }

    int? bMonth;
    int? bDay;

    final parts = clean.split(RegExp(r'[-/.]'));
    if (parts.length >= 3) {
      final p0 = int.tryParse(parts[0]);
      final p1 = int.tryParse(parts[1]);
      final p2 = int.tryParse(parts[2]);
      if (p0 != null && p1 != null && p2 != null) {
        if (p0 > 1000) {
          // ISO yyyy-MM-dd
          bMonth = p1;
          bDay = p2;
        } else if (p2 > 1000) {
          // dd/MM/yyyy (standard unambiguous Indian date format)
          bDay = p0;
          bMonth = p1;
        }
      }
    }

    if (bMonth != null && bDay != null) {
      if (bMonth == now.month && bDay == now.day) return true;
      // Feb 29 in non-leap years celebrated on Feb 28 (L-07)
      if (bMonth == 2 && bDay == 29) {
        final isLeapYear = (now.year % 4 == 0 && now.year % 100 != 0) || (now.year % 400 == 0);
        if (!isLeapYear && now.month == 2 && now.day == 28) return true;
      }
    }
    return false;
  }

  String _celebKey = '';
  Map<String, Set<String>> _celebrating = const {};

  /// True when [empId] has a birthday or wedding anniversary today (or, with
  /// [type], that one). Their photos wear a crown all day.
  bool isCelebratingToday(String empId, {String? type}) {
    final id = empId.trim();
    if (id.isEmpty) return false;
    final now = DateTime.now();
    final key = '${now.year}-${now.month}-${now.day}';
    if (key != _celebKey) {
      final map = <String, Set<String>>{};
      for (final e in todayCelebrations) {
        map.putIfAbsent(e.employeeId, () => <String>{}).add(e.type);
      }
      _celebrating = map;
      _celebKey = key;
    }
    final types = _celebrating[id];
    return types != null && (type == null || types.contains(type));
  }

  List<CelebrationEvent> get todayCelebrations {
    final now = DateTime.now();
    final List<CelebrationEvent> events = [];
    for (final emp in _employees) {
      if (_matchesMonthAndDay(emp.dob, now)) {
        events.add(
          CelebrationEvent(
            employeeId: emp.id,
            employeeName: emp.name,
            isFemale: emp.isFemale,
            type: 'birthday',
            message: '🎉 Happy Birthday ${emp.name}! May all your dreams come true! 🎂',
            othersMessage: '🎉 Today is ${emp.name}\'s Birthday, wish ${emp.isFemale ? "her" : "him"} the best! 🎂',
            date: '${now.day}/${now.month}',
          ),
        );
      }
      final isMarried = emp.relationshipStatus.trim().toLowerCase() == 'married';
      final hasAnniversary = emp.anniversaryDate.trim().isNotEmpty;
      if (isMarried && hasAnniversary && _matchesMonthAndDay(emp.anniversaryDate, now)) {
        events.add(
          CelebrationEvent(
            employeeId: emp.id,
            employeeName: emp.name,
            isFemale: emp.isFemale,
            type: 'anniversary',
            message: '💍 Happy Wedding Anniversary ${emp.name}! Wishing you a lifetime of joy and togetherness! 💐',
            othersMessage: '💍 Today is ${emp.name}\'s Wedding Anniversary, wish them the best! 💐',
            date: '${now.day}/${now.month}',
          ),
        );
      }
    }
    return events;
  }

  Future<void> _cleanupPastCelebrationsFromFirebase(DateTime now) async {
    final stale = _companyNotifications.where((n) {
      final isCeleb =
          n.type == CompanyNotificationType.birthday ||
          n.type == CompanyNotificationType.anniversary ||
          n.id.contains('NOTIF-CELEB') ||
          n.id.contains('NOTIF-MYCELEB');
      if (!isCeleb) return false;

      // 1. Older than yesterday (they stay a day for belated wishes)
      if (!celebrationStillShown(celebrationDay(n.id, n.timestamp), now: now)) return true;

      // 2. If it's an anniversary notification, strictly verify the employee is married and has an anniversary date
      //    (only once the live staff directory has loaded, so a real post is never deleted early)
      if (_remoteEmployeesLoaded &&
          (n.type == CompanyNotificationType.anniversary ||
              n.id.contains('anniversary') ||
              n.title.toLowerCase().contains('anniversary'))) {
        Employee? targetEmp;
        for (final e in _employees) {
          if (n.targetEmpIds.contains(e.id) ||
              n.id.contains('-${e.id}-') ||
              (e.name.isNotEmpty && n.title.contains(e.name))) {
            targetEmp = e;
            break;
          }
        }
        if (targetEmp == null ||
            targetEmp.relationshipStatus.trim().toLowerCase() != 'married' ||
            targetEmp.anniversaryDate.trim().isEmpty) {
          return true; // Spurious anniversary notification -> mark for immediate removal!
        }
      }
      return false;
    }).toList();

    for (final oldNotif in stale) {
      _companyNotifications.removeWhere((item) => item.id == oldNotif.id);
      _firebaseEmployeeService.deleteCompanyNotification(oldNotif.id, quiet: true).catchError((_) {});
    }
    await _firebaseEmployeeService.purgeExpiredCelebrations();
  }

  Future<void> checkAndDispatchCelebrations() async {
    final events = todayCelebrations;
    final now = DateTime.now();

    // Clean up outdated celebration notifications from prior days in background
    await _cleanupPastCelebrationsFromFirebase(now);

    if (events.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    final todayStr = '${now.year}_${now.month}_${now.day}';

    for (final event in events) {
      final broadcastId = 'NOTIF-CELEB-${event.type}-${event.employeeId}-$todayStr';
      final personalId = 'NOTIF-MYCELEB-${event.type}-${event.employeeId}-$todayStr';

      final notifTitle = event.type == 'birthday'
          ? '🎂 Birthday Celebration Today!'
          : '💐 Wedding Anniversary Celebration Today!';

      // 1. Broadcast notification for all workforce members
      final broadcastNotif = CompanyNotification(
        id: broadcastId,
        title: notifTitle,
        content: event.othersMessage,
        type: event.type == 'birthday' ? CompanyNotificationType.birthday : CompanyNotificationType.anniversary,
        timestamp: now,
        senderName: 'M N Naveenraaj',
        senderRole: 'Managing Director & CEO',
      );

      // 2. Personal celebration notification for the celebrating employee
      final personalNotifTitle = event.type == 'birthday'
          ? '🎉 Happy Birthday ${event.employeeName}! 🎂'
          : '💍 Happy Wedding Anniversary ${event.employeeName}! 💐';
      final personalNotif = CompanyNotification(
        id: personalId,
        title: personalNotifTitle,
        content: event.message,
        type: event.type == 'birthday' ? CompanyNotificationType.birthday : CompanyNotificationType.anniversary,
        timestamp: now,
        senderName: 'M N Naveenraaj',
        senderRole: 'Managing Director & CEO',
        targetEmpIds: [event.employeeId],
      );

      if (!_companyNotifications.any((n) => n.id == broadcastNotif.id)) {
        _companyNotifications.insert(0, broadcastNotif);
      }
      if (!_companyNotifications.any((n) => n.id == personalNotif.id)) {
        _companyNotifications.insert(0, personalNotif);
      }

      // Sync to Firebase Cloud Firestore (guarded per day)
      final firestoreSavedKey = 'celebration_firestore_saved_${event.type}_${event.employeeId}_$todayStr';
      if (!(prefs.getBool(firestoreSavedKey) ?? false)) {
        _firebaseEmployeeService.saveCompanyNotification(broadcastNotif, onlyIfNew: true).catchError((err) {
          debugPrint('Firestore broadcast celebration notification error: $err');
        });
        _firebaseEmployeeService.saveCompanyNotification(personalNotif, onlyIfNew: true).catchError((err) {
          debugPrint('Firestore personal celebration notification error: $err');
        });
        await prefs.setBool(firestoreSavedKey, true);
      }

      // 3. Deliver native push notifications to this device for active user (once per employee per day)
      final localPushKey = 'celeb_push_shown_${_activeEmpId}_${event.type}_${event.employeeId}_$todayStr';
      final bool alreadyPushedToDevice = prefs.getBool(localPushKey) ?? false;

      if (!alreadyPushedToDevice) {
        final isSelf =
            _activeEmpId == event.employeeId ||
            currentEmployee.name.toLowerCase().contains(event.employeeName.toLowerCase()) ||
            (isCeo && (event.employeeId == 'MN-CEO01' || event.employeeName.toLowerCase().contains('naveenraaj'))) ||
            (isHr && (event.employeeId == 'MN-HR001' || event.employeeName.toLowerCase().contains('bharathi')));

        if (isSelf) {
          await PushNotificationService().showNotification(
            id: 'CELEB-ME-${event.type}-${event.employeeId}-$todayStr',
            title: personalNotifTitle,
            body: event.message,
            payload: 'birthday:${event.type}:${event.employeeId}',
            actionLabel: 'See wishes in group',
          );
        } else {
          await PushNotificationService().showNotification(
            id: 'CELEB-${event.type}-${event.employeeId}-$todayStr',
            title: notifTitle,
            body: event.othersMessage,
            payload: 'birthday:${event.type}:${event.employeeId}',
            actionLabel: 'Wish in group',
          );
        }
        await prefs.setBool(localPushKey, true);
      }
    }

    notifyListeners();
  }

  Timer? _midnightCelebrationTimer;

  /// Automatically schedules celebration checking and push notifications exactly at 12:00 AM midnight daily
  void _startMidnightCelebrationTimer() {
    _midnightCelebrationTimer?.cancel();
    if ((!kIsWeb && Platform.environment.containsKey('FLUTTER_TEST')) ||
        WidgetsBinding.instance.runtimeType.toString().contains('Test')) {
      return;
    }
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1, 0, 0, 5);
    final duration = tomorrow.difference(now);
    _midnightCelebrationTimer = Timer(duration, () {
      checkAndDispatchCelebrations();
      _startMidnightCelebrationTimer();
    });
  }

  // Attendance Pillar 4 & eSSL Security Biometric Device State
  List<AttendancePunchRecord> _attendancePunches = [];
  EsslDeviceConfig _esslConfig = EsslDeviceConfig(lastSyncTime: DateTime.now().subtract(const Duration(minutes: 5)));

  List<AttendancePunchRecord> get attendancePunches => _attendancePunches;
  EsslDeviceConfig get esslConfig => _esslConfig;

  // Active employee shift punches (Shift-aware: accounts for overnight shifts crossing midnight)
  List<AttendancePunchRecord> get currentEmployeeTodayPunches {
    final now = DateTime.now();
    final todayList = _attendancePunches
        .where(
          (p) =>
              p.enrollNumber == _activeEmpId &&
              p.timestamp.year == now.year &&
              p.timestamp.month == now.month &&
              p.timestamp.day == now.day,
        )
        .toList();

    // Overnight shift link: if early morning before 12 PM with no login today,
    // link yesterday evening's open shift login
    if (now.hour < 12 && !todayList.any((p) => p.punchType == AttendancePunchType.login)) {
      final yesterday = now.subtract(const Duration(days: 1));
      final yesterdayLogins =
          _attendancePunches
              .where(
                (p) =>
                    p.enrollNumber == _activeEmpId &&
                    p.timestamp.year == yesterday.year &&
                    p.timestamp.month == yesterday.month &&
                    p.timestamp.day == yesterday.day &&
                    p.timestamp.hour >= 18 &&
                    p.punchType == AttendancePunchType.login,
              )
              .toList()
            ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

      if (yesterdayLogins.isNotEmpty) {
        final openLogin = yesterdayLogins.first;
        final hasLogout = _attendancePunches.any(
          (p) =>
              p.enrollNumber == _activeEmpId &&
              p.punchType == AttendancePunchType.logout &&
              p.timestamp.isAfter(openLogin.timestamp),
        );
        if (!hasLogout) {
          todayList.add(openLogin);
        }
      }
    }

    return todayList;
  }

  AttendancePunchRecord? get todayLoginPunch {
    final logins = currentEmployeeTodayPunches.where((p) => p.punchType == AttendancePunchType.login).toList();
    if (logins.isEmpty) return null;
    logins.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return logins.first;
  }

  AttendancePunchRecord? get todayLogoutPunch {
    final logouts = currentEmployeeTodayPunches.where((p) => p.punchType == AttendancePunchType.logout).toList();
    if (logouts.isEmpty) return null;
    logouts.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return logouts.first;
  }

  AttendancePunchRecord? get todayLunchOutPunch {
    final list = currentEmployeeTodayPunches.where((p) => p.punchType == AttendancePunchType.breakOut).toList();
    if (list.isEmpty) return null;
    list.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return list.first;
  }

  AttendancePunchRecord? get todayLunchInPunch {
    final list = currentEmployeeTodayPunches.where((p) => p.punchType == AttendancePunchType.breakIn).toList();
    if (list.isEmpty) return null;
    list.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return list.first;
  }

  bool get isCurrentlyOnLunch {
    if (todayLunchOutPunch == null) return false;
    if (todayLunchInPunch == null) return true;
    return todayLunchOutPunch!.timestamp.isAfter(todayLunchInPunch!.timestamp);
  }

  int get todayLunchDurationMinutes {
    if (todayLunchOutPunch == null) return 0;
    if (todayLunchInPunch == null) {
      if (todayLogoutPunch != null) {
        return 45; // Capped at standard 45 mins if shift already ended
      }
      final elapsed = DateTime.now().difference(todayLunchOutPunch!.timestamp).inMinutes;
      return elapsed.clamp(0, 60); // Cap unclosed active lunch break at 60 mins max
    }
    final end = todayLunchInPunch!.timestamp;
    return end.difference(todayLunchOutPunch!.timestamp).inMinutes.clamp(0, 180);
  }

  bool get hasLoggedAttendanceToday => todayLoginPunch != null;

  bool get isCurrentlyOnDuty =>
      hasLoggedAttendanceToday &&
      (todayLogoutPunch == null || todayLoginPunch!.timestamp.isAfter(todayLogoutPunch!.timestamp));

  // Shift starts at 09:30 AM
  bool get isAttendanceOnTime {
    if (todayLoginPunch == null) return false;
    final t = todayLoginPunch!.timestamp;
    // L-01: Shift starts at 09:30 AM with 15-minute grace period (up to 09:45 AM)
    return (t.hour < 9) || (t.hour == 9 && t.minute <= 45);
  }

  double get todayWorkDurationHours {
    if (todayLoginPunch == null) return 0.0;
    final endTime = todayLogoutPunch?.timestamp ?? DateTime.now();
    final diff = endTime.difference(todayLoginPunch!.timestamp);
    return (diff.inMinutes / 60.0).clamp(0.0, 16.0);
  }

  double get todayNetWorkDurationHours {
    if (todayLoginPunch == null) return 0.0;
    final grossHours = todayWorkDurationHours;
    final lunchHours = todayLunchDurationMinutes / 60.0;
    return (grossHours - lunchHours).clamp(0.0, 16.0);
  }

  String get attendanceStatusLabel {
    if (!hasLoggedAttendanceToday) return 'Absent (No Login Recorded)';
    if (isCurrentlyOnLunch) return 'On Lunch Break';
    if (todayLogoutPunch != null) {
      return todayNetWorkDurationHours < 8.0 ? 'Left Early' : 'Shift Over';
    }
    if (isAttendanceOnTime) return 'Present (On-Time)';
    return 'Present (Late Login)';
  }

  Color get attendanceStatusColor {
    if (!hasLoggedAttendanceToday) return const Color(0xFFEF4444);
    if (isCurrentlyOnLunch) return const Color(0xFF3B82F6);
    if (todayLogoutPunch != null) {
      return todayNetWorkDurationHours < 8.0 ? const Color(0xFFF59E0B) : const Color(0xFFF65C8F);
    }
    if (isAttendanceOnTime) return const Color(0xFF10B981);
    return const Color(0xFFEAB308);
  }

  /// Consolidated Daily Attendance Summary for ALL employees (used by CEO & HR suites)
  HrEmployeeAttendanceRow? getEmployeeSheetRow(String empId) {
    final emp = _employees.firstWhere((e) => e.id == empId || e.empNo == empId, orElse: () => currentEmployee);
    return hrAttendanceSheet?.findForEmployee(name: emp.name, empNo: emp.empNo);
  }

  List<EmployeeDailyAttendanceSummary> get allEmployeesTodayAttendance {
    final now = DateTime.now();
    final summaries = <EmployeeDailyAttendanceSummary>[];
    final isShopClosed = now.hour >= 21 || now.hour < 9;

    for (final emp in _employees) {
      // CEO and the Online Team Manager are available all the time 24/7
      if (emp.isCeo || emp.isOtm) {
        summaries.add(
          EmployeeDailyAttendanceSummary(
            employeeId: emp.id,
            employeeName: emp.name,
            department: emp.dept,
            role: emp.role,
            avatar: emp.avatar,
            initials: emp.initials,
            loginPunch: null,
            logoutPunch: null,
            lunchOutPunch: null,
            lunchInPunch: null,
            isPresent: true,
            isOnTime: true,
            isCurrentlyOnLunch: false,
            isCurrentlyOnDuty: true,
            lunchDurationMinutes: 0,
            netWorkHours: 8.0,
            status: DailyAttendanceStatus.presentOnTime,
          ),
        );
        continue;
      }

      // Outside support is not MN Jewel Park staff: no attendance at all.
      if (emp.isExternalSupport) continue;

      // Showroom Staff: If Tuesday (store weekly off), marked as week-off unless absent
      final isTuesday = now.weekday == DateTime.tuesday;
      if (isTuesday) {
        final isAbsent = isEmployeeAbsent(emp.id);
        summaries.add(
          EmployeeDailyAttendanceSummary(
            employeeId: emp.id,
            employeeName: emp.name,
            department: emp.dept,
            role: emp.role,
            avatar: emp.avatar,
            initials: emp.initials,
            loginPunch: null,
            logoutPunch: null,
            lunchOutPunch: null,
            lunchInPunch: null,
            isPresent: false,
            isOnTime: false,
            isCurrentlyOnLunch: false,
            isCurrentlyOnDuty: false,
            lunchDurationMinutes: 0,
            netWorkHours: 0,
            status: isAbsent ? DailyAttendanceStatus.absent : DailyAttendanceStatus.weekOff,
          ),
        );
        continue;
      }

      // After hours the day is judged the same way (punches, then the HR
      // sheet); a day HR has not filled in stays "Yet to update".

      final empPunches = _attendancePunches
          .where(
            (p) =>
                p.enrollNumber == emp.id &&
                p.timestamp.year == now.year &&
                p.timestamp.month == now.month &&
                p.timestamp.day == now.day,
          )
          .toList();

      final logins = empPunches.where((p) => p.punchType == AttendancePunchType.login).toList();
      logins.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      final login = logins.isNotEmpty ? logins.first : null;

      final logouts = empPunches.where((p) => p.punchType == AttendancePunchType.logout).toList();
      logouts.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      final logout = logouts.isNotEmpty ? logouts.first : null;

      final lunchOuts = empPunches.where((p) => p.punchType == AttendancePunchType.breakOut).toList();
      lunchOuts.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      final lunchOut = lunchOuts.isNotEmpty ? lunchOuts.first : null;

      final lunchIns = empPunches.where((p) => p.punchType == AttendancePunchType.breakIn).toList();
      lunchIns.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      final lunchIn = lunchIns.isNotEmpty ? lunchIns.first : null;

      bool isPresent = login != null;
      bool isOnTime =
          login != null && ((login.timestamp.hour < 9) || (login.timestamp.hour == 9 && login.timestamp.minute <= 45));
      bool isOnLunch = lunchOut != null && (lunchIn == null || lunchOut.timestamp.isAfter(lunchIn.timestamp));
      bool isOnDuty = isPresent && logout == null;

      int lunchMins = 0;
      if (lunchOut != null) {
        if (lunchIn != null) {
          lunchMins = lunchIn.timestamp.difference(lunchOut.timestamp).inMinutes.clamp(0, 180);
        } else if (logout != null) {
          lunchMins = 45; // Capped if shift completed
        } else {
          final elapsed = DateTime.now().difference(lunchOut.timestamp).inMinutes;
          lunchMins = elapsed.clamp(0, 60); // Capped at 60 mins max
        }
      }

      double netHours = 0.0;
      if (login != null) {
        final endWork = logout?.timestamp ?? DateTime.now();
        final gross = endWork.difference(login.timestamp).inMinutes / 60.0;
        netHours = (gross - (lunchMins / 60.0)).clamp(0.0, 16.0);
      }

      DailyAttendanceStatus status;
      if (login != null) {
        if (logout != null) {
          status = DailyAttendanceStatus.completed;
        } else if (isOnTime) {
          status = DailyAttendanceStatus.presentOnTime;
        } else {
          status = DailyAttendanceStatus.lateLogin;
        }
      } else {
        // Evaluate from Google Sheet / Official HR Master Ledger
        final isManuallyAbsent = _absentEmployeeIds.contains(emp.id) || _absentEmployeeIds.contains(emp.empNo);
        final isManuallyPresent =
            _manuallyPresentEmployeeIds.contains(emp.id) || _manuallyPresentEmployeeIds.contains(emp.empNo);

        if (isManuallyAbsent) {
          isPresent = false;
          isOnTime = false;
          isOnDuty = false;
          status = DailyAttendanceStatus.absent;
        } else if (isManuallyPresent) {
          isPresent = true;
          isOnTime = true;
          isOnDuty = true;
          status = DailyAttendanceStatus.presentOnTime;
        } else {
          final sheet = hrAttendanceSheet;
          final hrRow = sheet?.findForEmployee(name: emp.name, empNo: emp.empNo);
          final todayRec = sheet?.recordOn(hrRow, now);
          final isTuesday = now.weekday == DateTime.tuesday;

          if (isTuesday || todayRec?.type == HrAttendanceDayType.holiday) {
            // Tuesday showroom week-off or company holiday
            isPresent = false;
            isOnTime = false;
            isOnDuty = false;
            status = DailyAttendanceStatus.weekOff;
          } else if (todayRec != null && todayRec.type != HrAttendanceDayType.pendingUpdate) {
            // Authoritative entry exists for today in HR Sheet
            if (todayRec.type == HrAttendanceDayType.leaveCl ||
                todayRec.type == HrAttendanceDayType.leaveLop ||
                todayRec.type == HrAttendanceDayType.leaveHalfDay) {
              isPresent = false;
              isOnTime = false;
              isOnDuty = false;
              status = DailyAttendanceStatus.absent;
            } else if (todayRec.type == HrAttendanceDayType.late ||
                todayRec.type == HrAttendanceDayType.lateAndHalfDay) {
              isPresent = true;
              isOnTime = false;
              isOnDuty = !isShopClosed;
              status = DailyAttendanceStatus.lateLogin;
            } else {
              // Present on duty
              isPresent = true;
              isOnTime = true;
              isOnDuty = !isShopClosed;
              status = isShopClosed ? DailyAttendanceStatus.completed : DailyAttendanceStatus.presentOnTime;
            }
          } else {
            // Attendance for the day is not yet updated in the sheet!
            isPresent = false;
            isOnTime = false;
            isOnDuty = false;
            status = DailyAttendanceStatus.yetToUpdate;
          }
        }
      }

      summaries.add(
        EmployeeDailyAttendanceSummary(
          employeeId: emp.id,
          employeeName: emp.name,
          department: emp.dept,
          role: emp.role,
          avatar: emp.avatar,
          initials: emp.initials,
          loginPunch: login,
          logoutPunch: logout,
          lunchOutPunch: lunchOut,
          lunchInPunch: lunchIn,
          isPresent: isPresent,
          isOnTime: isOnTime,
          isCurrentlyOnLunch: isOnLunch,
          isCurrentlyOnDuty: isOnDuty,
          lunchDurationMinutes: lunchMins,
          netWorkHours: netHours,
          status: status,
        ),
      );
    }

    return summaries;
  }

  /// 7-day attendance & activity performance records for employee self-review derived from official Google Sheets ledger
  List<EmployeeActivityDayRecord> getPast7DaysAttendanceForEmployee(String empId) {
    final now = DateTime.now();
    final List<EmployeeActivityDayRecord> records = [];

    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

    final emp = _employees.firstWhere((e) => e.id == empId || e.empNo == empId, orElse: () => currentEmployee);

    // CEO and OTM Praveenkumar are completely exempt from attendance
    if (!emp.hasAttendanceAndGrooming) {
      return records;
    }

    final hrRow = hrAttendanceSheet?.findForEmployee(name: emp.name, empNo: emp.empNo);

    for (int i = 0; i <= 6; i++) {
      final targetDate = now.subtract(Duration(days: i));
      final isToday = i == 0;
      final dayName = days[targetDate.weekday - 1];
      final monthName = months[targetDate.month - 1];
      final dateLabel = isToday ? 'Today ($monthName ${targetDate.day})' : '$dayName, $monthName ${targetDate.day}';

      if (hrRow != null) {
        // Only the sheet's own month counts; a newer month's days that HR has
        // not filled in yet show as "Yet to update".
        final dayRecord = hrAttendanceSheet?.recordOn(hrRow, targetDate);
        if (dayRecord != null) {
          String statusStr = 'Present';
          Color statusColor = const Color(0xFF10B981);
          String netHoursStr = '10h 30m';
          String inStr = '09:30 AM';
          String outStr = '08:30 PM';
          String lunchOutStr = '01:30 PM';
          String lunchInStr = '02:00 PM';
          bool isWeekoff = false;

          switch (dayRecord.type) {
            case HrAttendanceDayType.present:
              statusStr = 'Present (Nil)';
              statusColor = const Color(0xFF10B981);
              netHoursStr = '10h 30m';
              inStr = '09:30 AM';
              outStr = '08:30 PM';
              lunchOutStr = '01:30 PM';
              lunchInStr = '02:00 PM';
              break;
            case HrAttendanceDayType.late:
              statusStr = 'Late (${dayRecord.displayLabel})';
              statusColor = const Color(0xFFF59E0B);
              netHoursStr = '10h 15m';
              inStr = '09:45 AM';
              outStr = '08:30 PM';
              lunchOutStr = '01:30 PM';
              lunchInStr = '02:00 PM';
              break;
            case HrAttendanceDayType.leaveCl:
              statusStr = 'Casual Leave (CL)';
              statusColor = const Color(0xFFEF4444);
              netHoursStr = '0h 00m';
              inStr = '--:-- --';
              outStr = '--:-- --';
              lunchOutStr = '--';
              lunchInStr = '--';
              break;
            case HrAttendanceDayType.leaveLop:
              statusStr = 'Loss of Pay (LOP)';
              statusColor = const Color(0xFFDC2626);
              netHoursStr = '0h 00m';
              inStr = '--:-- --';
              outStr = '--:-- --';
              lunchOutStr = '--';
              lunchInStr = '--';
              break;
            case HrAttendanceDayType.leaveHalfDay:
              statusStr = 'Half Day Leave (1/2 D)';
              statusColor = const Color(0xFFF97316);
              netHoursStr = '5h 00m';
              inStr = '09:30 AM';
              outStr = '02:30 PM';
              lunchOutStr = '01:30 PM';
              lunchInStr = '02:00 PM';
              break;
            case HrAttendanceDayType.lateAndHalfDay:
              statusStr = 'Late + Half Day';
              statusColor = const Color(0xFFEA580C);
              netHoursStr = '4h 45m';
              inStr = '09:45 AM';
              outStr = '02:30 PM';
              lunchOutStr = '01:30 PM';
              lunchInStr = '02:00 PM';
              break;
            case HrAttendanceDayType.permission:
              statusStr = 'Permission (${dayRecord.displayLabel})';
              statusColor = const Color(0xFF10B981);
              netHoursStr = 'Perm: ${dayRecord.displayLabel}';
              inStr = '09:30 AM';
              outStr = '08:30 PM';
              lunchOutStr = '01:30 PM';
              lunchInStr = '02:00 PM';
              break;
            case HrAttendanceDayType.mnw:
              statusStr = 'MN Work Visit (MNW)';
              statusColor = const Color(0xFF2563EB);
              netHoursStr = 'Store Visit';
              inStr = '09:30 AM';
              outStr = '08:30 PM';
              lunchOutStr = '01:30 PM';
              lunchInStr = '02:00 PM';
              break;
            case HrAttendanceDayType.holiday:
              statusStr = 'Tuesday Week-off';
              statusColor = const Color(0xFF64748B);
              netHoursStr = 'Week-off';
              inStr = '--:-- --';
              outStr = '--:-- --';
              lunchOutStr = '--';
              lunchInStr = '--';
              isWeekoff = true;
              break;
            case HrAttendanceDayType.pendingUpdate:
              statusStr = 'Yet to update';
              statusColor = const Color(0xFFF59E0B); // Yellow
              netHoursStr = '--';
              inStr = '--:-- --';
              outStr = '--:-- --';
              lunchOutStr = '--';
              lunchInStr = '--';
              break;
            case HrAttendanceDayType.notApplicable:
              statusStr = 'N/A';
              statusColor = const Color(0xFF94A3B8);
              netHoursStr = '--';
              inStr = '--:-- --';
              outStr = '--:-- --';
              lunchOutStr = '--';
              lunchInStr = '--';
              break;
          }

          records.add(
            EmployeeActivityDayRecord(
              date: targetDate,
              dateLabel: dateLabel,
              loginTime: inStr,
              logoutTime: outStr,
              lunchOutTime: lunchOutStr,
              lunchInTime: lunchInStr,
              netHours: netHoursStr,
              status: statusStr,
              statusColor: statusColor,
              isOvertime: false,
              isWeekoff: isWeekoff,
            ),
          );
          continue;
        }
      }

      // Unrecorded / pending days from Google Sheets
      records.add(
        EmployeeActivityDayRecord(
          date: targetDate,
          dateLabel: dateLabel,
          loginTime: '--',
          logoutTime: '--',
          lunchOutTime: '--',
          lunchInTime: '--',
          netHours: '--',
          status: targetDate.weekday == DateTime.tuesday ? 'Tuesday Week-off' : 'Yet to update',
          statusColor: targetDate.weekday == DateTime.tuesday ? const Color(0xFF94A3B8) : const Color(0xFFF59E0B),
          isOvertime: false,
          isWeekoff: targetDate.weekday == DateTime.tuesday,
        ),
      );
    }

    return records;
  }

  /// Full monthly calendar attendance records (Jan to Dec, 28/29/30/31 full calendar days)
  /// Tuesday is weekoff, but if attendance is marked it is recorded as Tuesday Overtime (OT).
  List<EmployeeActivityDayRecord> getMonthlyAttendanceForEmployee(String empId, {int? year, int? month}) {
    final now = DateTime.now();
    final y = year ?? now.year;
    final m = month ?? now.month;
    final totalDays = DateTime(y, m + 1, 0).day;
    final List<EmployeeActivityDayRecord> records = [];

    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

    final emp = _employees.firstWhere((e) => e.id == empId || e.empNo == empId, orElse: () => currentEmployee);
    final sheet = _monthlyAttendanceSheets[m] ?? _hrAttendanceSheet;
    final hrRow = sheet?.findForEmployee(name: emp.name, empNo: emp.empNo);

    for (int day = 1; day <= totalDays; day++) {
      final targetDate = DateTime(y, m, day);
      final isToday = (y == now.year && m == now.month && day == now.day);
      final dayName = days[targetDate.weekday - 1];
      final monthName = months[targetDate.month - 1];
      final dateLabel = isToday ? 'Today ($monthName $day)' : '$dayName, $monthName $day';
      final isTuesday = targetDate.weekday == DateTime.tuesday;

      final dayPunches = _attendancePunches
          .where(
            (p) =>
                p.enrollNumber == empId &&
                p.timestamp.year == targetDate.year &&
                p.timestamp.month == targetDate.month &&
                p.timestamp.day == targetDate.day,
          )
          .toList();

      final logins = dayPunches.where((p) => p.punchType == AttendancePunchType.login).toList()
        ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
      final logouts = dayPunches.where((p) => p.punchType == AttendancePunchType.logout).toList()
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
      final lunchOuts = dayPunches.where((p) => p.punchType == AttendancePunchType.breakOut).toList()
        ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
      final lunchIns = dayPunches.where((p) => p.punchType == AttendancePunchType.breakIn).toList()
        ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

      final login = logins.isNotEmpty ? logins.first : null;
      final lunchOut = lunchOuts.isNotEmpty ? lunchOuts.first : null;
      final lunchIn = lunchIns.isNotEmpty ? lunchIns.first : null;
      AttendancePunchRecord? resolvedLogout = logouts.isNotEmpty ? logouts.first : null;

      String inStr = login?.timeString ?? '--:-- --';
      final lunchOutStr = lunchOut?.timeString ?? '--:-- --';
      final lunchInStr = lunchIn?.timeString ?? '--:-- --';
      String outStr = resolvedLogout?.timeString ?? (isToday && login != null ? 'Active / On Duty' : '--:-- --');

      String netHoursStr = '--';
      String statusStr = 'No Punch';
      Color statusColor = const Color(0xFF64748B);
      bool isOvertime = false;
      bool isWeekoff = false;

      final hrDay = sheet?.recordOn(hrRow, targetDate);

      if (login != null) {
        final endTime = resolvedLogout?.timestamp ?? (isToday ? DateTime.now() : login.timestamp);
        int lunchMins = 0;
        if (lunchOut != null) {
          final endL = lunchIn?.timestamp ?? (isToday ? DateTime.now() : lunchOut.timestamp);
          lunchMins = endL.difference(lunchOut.timestamp).inMinutes.clamp(0, 300);
        }
        final grossMins = endTime.difference(login.timestamp).inMinutes;
        final netMins = (grossMins - lunchMins).clamp(0, 24 * 60);
        final hrs = netMins ~/ 60;
        final mins = netMins % 60;
        netHoursStr = '${hrs}h ${mins}m';

        if (isTuesday) {
          isOvertime = true;
          statusStr = 'Tuesday Overtime (${hrs}h ${mins}m)';
          statusColor = const Color(0xFFF65C8F);
        } else if (isToday) {
          final isOnLunch = lunchOut != null && (lunchIn == null || lunchOut.timestamp.isAfter(lunchIn.timestamp));
          if (isOnLunch) {
            statusStr = 'On Lunch Break';
            statusColor = const Color(0xFFF59E0B);
          } else if (resolvedLogout != null) {
            statusStr = 'Shift Over (${hrs}h ${mins}m)';
            statusColor = const Color(0xFF10B981);
          } else {
            statusStr = 'Active • On Duty';
            statusColor = const Color(0xFF10B981);
          }
        } else {
          statusStr = resolvedLogout != null ? 'Shift Over (${hrs}h ${mins}m)' : 'Present (${hrs}h ${mins}m)';
          statusColor = const Color(0xFF10B981);
        }
      } else if (hrDay != null) {
        // Authoritative record from HR Master Google Sheet
        if (isTuesday) {
          if (hrDay.type == HrAttendanceDayType.holiday) {
            isWeekoff = true;
            statusStr = 'Tuesday (Week-off)';
            statusColor = const Color(0xFF94A3B8);
          } else if (hrDay.type == HrAttendanceDayType.present ||
              hrDay.type == HrAttendanceDayType.late ||
              hrDay.type == HrAttendanceDayType.permission ||
              hrDay.type == HrAttendanceDayType.mnw ||
              hrDay.type == HrAttendanceDayType.leaveHalfDay) {
            isOvertime = true;
            statusStr = 'Tuesday Overtime (OT)';
            statusColor = const Color(0xFFF65C8F);
            inStr = '09:30 AM';
            outStr = '08:30 PM';
            netHoursStr = 'Full Day OT';
          } else if (hrDay.type == HrAttendanceDayType.leaveCl || hrDay.type == HrAttendanceDayType.leaveLop) {
            statusStr = hrDay.displayLabel;
            statusColor = const Color(0xFFEF4444);
          } else {
            isWeekoff = true;
            statusStr = 'Tuesday (Week-off)';
            statusColor = const Color(0xFF94A3B8);
          }
        } else {
          switch (hrDay.type) {
            case HrAttendanceDayType.present:
              statusStr = 'Present';
              statusColor = const Color(0xFF10B981);
              inStr = '09:30 AM';
              outStr = isToday ? 'Active / On Duty' : '08:30 PM';
              netHoursStr = 'Full Day';
              break;
            case HrAttendanceDayType.late:
              statusStr = 'Late (${hrDay.displayLabel})';
              statusColor = const Color(0xFFF59E0B);
              inStr = 'Late In';
              outStr = isToday ? 'Active / On Duty' : '08:30 PM';
              netHoursStr = 'Full Day';
              break;
            case HrAttendanceDayType.permission:
              statusStr = 'Permission (${hrDay.displayLabel})';
              statusColor = const Color(0xFF10B981);
              inStr = 'Permission';
              outStr = isToday ? 'Active / On Duty' : '08:30 PM';
              netHoursStr = hrDay.displayLabel;
              break;
            case HrAttendanceDayType.mnw:
              statusStr = 'MN Work Visit (MNW)';
              statusColor = const Color(0xFF2563EB);
              inStr = 'On Duty';
              outStr = 'Store Visit';
              netHoursStr = 'Full Day';
              break;
            case HrAttendanceDayType.leaveHalfDay:
            case HrAttendanceDayType.lateAndHalfDay:
              statusStr = 'Half Day (1/2 D)';
              statusColor = const Color(0xFFF97316);
              inStr = 'Half Day';
              outStr = '--';
              netHoursStr = '0.5 Day';
              break;
            case HrAttendanceDayType.leaveCl:
              statusStr = 'Casual Leave (CL)';
              statusColor = const Color(0xFFEF4444);
              inStr = '--:-- --';
              outStr = '--:-- --';
              netHoursStr = '0h 00m';
              break;
            case HrAttendanceDayType.leaveLop:
              statusStr = 'Loss of Pay (LOP)';
              statusColor = const Color(0xFFDC2626);
              inStr = '--:-- --';
              outStr = '--:-- --';
              netHoursStr = '0h 00m';
              break;
            case HrAttendanceDayType.holiday:
              statusStr = 'Holiday (Tuesday)';
              isWeekoff = true;
              statusColor = const Color(0xFF94A3B8);
              break;
            case HrAttendanceDayType.pendingUpdate:
              statusStr = 'Yet to update';
              statusColor = const Color(0xFFF59E0B);
              break;
            case HrAttendanceDayType.notApplicable:
              statusStr = 'N/A';
              statusColor = const Color(0xFF94A3B8);
              break;
          }
        }
      } else {
        if (isTuesday) {
          isWeekoff = true;
          statusStr = 'Tuesday (Week-off)';
          statusColor = const Color(0xFF94A3B8);
        } else {
          statusStr = 'Yet to update';
          statusColor = const Color(0xFFF59E0B);
        }
      }

      records.add(
        EmployeeActivityDayRecord(
          date: targetDate,
          dateLabel: dateLabel,
          loginTime: inStr,
          logoutTime: outStr,
          lunchOutTime: lunchOutStr,
          lunchInTime: lunchInStr,
          netHours: netHoursStr,
          status: statusStr,
          statusColor: statusColor,
          isOvertime: isOvertime,
          isWeekoff: isWeekoff,
        ),
      );
    }

    return records;
  }

  // Individual Pillar Scores (0 to 100) based strictly on live user data
  int get pillar1HealthScore {
    final hasMetrics = _userHeightCm > 0 && _userWeightKg > 0;
    if (!hasMetrics) return 0; // Uncalibrated profile -> 0%
    final bmi = currentBmi;
    int base = 50;
    if (bmi >= 18.5 && bmi <= 25.0) {
      base = 70;
    } else if (bmi >= 17.5 && bmi <= 29.9) {
      base = 55;
    } else {
      base = 40;
    }
    if (dailyWorkoutLogs.isNotEmpty) {
      base += 30;
    } else if (totalWorkoutMinutes > 0) {
      base += 15;
    }
    return base.clamp(0, 100);
  }

  int get pillar2FamilyScore {
    if (totalFamilyHoursToday > 0) {
      return (totalFamilyHoursToday >= 1.0 ? 100 : (totalFamilyHoursToday * 100).round()).clamp(0, 100);
    }
    if (_familyActivityLogs.isNotEmpty) return 60;
    return 0; // No time logged today -> 0%
  }

  int get pillar3ProfileScore {
    if (!currentEmployee.hasAttendanceAndGrooming) {
      return 100; // CEO and OTM leadership governance standing
    }

    double total = 0.0;
    // 1. Document Vault Custody (50% of Pillar 3)
    final docRatio = _originalDocuments.isEmpty ? 1.0 : documentsSubmissionRatio;
    total += docRatio * 50.0;

    // 2. Daily Retail Showroom Grooming & Attire (50% of Pillar 3)
    final gScore = (groomingPercentage / 100.0).clamp(0.0, 1.0);
    total += gScore * 50.0;

    return total.round().clamp(0, 100);
  }

  int get pillar4AttendanceScore {
    if (!currentEmployee.hasAttendanceAndGrooming) {
      return 100; // Not applicable
    }
    final row = currentEmployeeHrAttendanceRow;
    if (row != null) {
      final recorded = row.recordedDaysCount > 0 ? row.recordedDaysCount : 14;
      final attended = row.presentDaysCount + (row.lateCount <= HrEmployeeAttendanceRow.maxAllowedLates ? row.lateCount : HrEmployeeAttendanceRow.maxAllowedLates) + row.mnwDaysCount;
      double ratio = (attended / recorded) * 100.0;
      if (row.latePenaltyDays > 0) {
        ratio -= (row.latePenaltyDays * 5.0);
      }
      if (row.lopDaysUsed > 0) {
        ratio -= (row.lopDaysUsed * 10.0);
      }
      return ratio.round().clamp(0, 100);
    }
    return 0; // No HR attendance uploaded yet
  }

  /// Overall Sovereign Equilibrium Holistic Score (0 - 100)
  int get holisticEquilibriumScore {
    final s1 = pillar1HealthScore;
    final s2 = pillar2FamilyScore;
    final s3 = pillar3ProfileScore;

    if (!currentEmployee.hasAttendanceAndGrooming) {
      // For CEO and OTM who do not come under attendance, calculate from the 3 applicable pillars
      return ((s1 / 3.0) + (s2 / 3.0) + (s3 / 3.0)).round().clamp(0, 100);
    }

    final s4 = pillar4AttendanceScore;
    return ((s1 * 0.25) + (s2 * 0.25) + (s3 * 0.25) + (s4 * 0.25)).round().clamp(0, 100);
  }

  // Holistic Status Rating (4 Pillars: Health, Family, Profile, Attendance)
  PillarTierLevel get holisticTierLevel {
    final score = holisticEquilibriumScore;
    if (score >= 80) return PillarTierLevel.green;
    if (score >= 60) return PillarTierLevel.yellow;
    return PillarTierLevel.red;
  }

  String get holisticTierName {
    switch (holisticTierLevel) {
      case PillarTierLevel.green:
        return 'Green Status: All Good';
      case PillarTierLevel.yellow:
        return 'Yellow Status: Needs Attention';
      case PillarTierLevel.red:
        return 'Red Status: Action Needed';
    }
  }

  Color get holisticTierColor {
    switch (holisticTierLevel) {
      case PillarTierLevel.green:
        return const Color(0xFF10B981); // Emerald Green
      case PillarTierLevel.yellow:
        return const Color(0xFFF59E0B); // Amber / Yellow
      case PillarTierLevel.red:
        return const Color(0xFFFF5252); // Ultra-Vibrant High-Contrast Coral Red
    }
  }

  List<PillarLagItem> get holisticLagAudit {
    final lags = <PillarLagItem>[];

    // Pillar 1: Health & Wellness
    final hasMetrics = _userHeightCm > 0 && _userWeightKg > 0;
    final bmiOk = hasMetrics && currentBmi >= 18.5 && currentBmi <= 25.0;
    final hasWorkout = dailyWorkoutLogs.isNotEmpty;
    if (bmiOk && hasWorkout) {
      lags.add(
        PillarLagItem(
          pillarTitle: 'Pillar Commitment 1: Health & Wellness',
          status: 'Good (Green)',
          description:
              'BMI is ${currentBmi.toStringAsFixed(1)} (Healthy) and workout logged ($totalWorkoutMinutes mins).',
          improvementAction: 'Keep eating healthy meals and drinking plenty of water.',
          isCompromised: false,
          indicatorColor: const Color(0xFF10B981),
          icon: Icons.health_and_safety,
        ),
      );
    } else if (hasMetrics) {
      lags.add(
        PillarLagItem(
          pillarTitle: 'Pillar Commitment 1: Health & Wellness',
          status: 'Needs Attention (Yellow)',
          description:
              'BMI is ${currentBmi.toStringAsFixed(1)} ($bmiCategory). ${hasWorkout ? "$totalWorkoutMinutes mins workout logged." : "No workout logged today."}',
          improvementAction: 'Log daily workout activities and meals in Pillar Commitment 1.',
          isCompromised: true,
          indicatorColor: const Color(0xFFF59E0B),
          icon: Icons.health_and_safety,
        ),
      );
    } else {
      lags.add(
        PillarLagItem(
          pillarTitle: 'Pillar Commitment 1: Health & Wellness',
          status: 'Action Needed (Red)',
          description: 'Height and Weight need to be added. No workout logged today.',
          improvementAction: 'Calibrate height/weight and log activities in Pillar Commitment 1.',
          isCompromised: true,
          indicatorColor: const Color(0xFFEF4444),
          icon: Icons.health_and_safety,
        ),
      );
    }

    // Pillar 2: Family & Friends
    final famHours = totalFamilyHoursToday;
    if (famHours > 0) {
      lags.add(
        PillarLagItem(
          pillarTitle: 'Pillar Commitment 2: Family & Friends',
          status: 'Good (Green)',
          description: 'Spent ${famHours.toStringAsFixed(1)} hours of quality time with family or friends today.',
          improvementAction: 'Keep spending relaxed time with loved ones.',
          isCompromised: false,
          indicatorColor: const Color(0xFF10B981),
          icon: Icons.family_restroom,
        ),
      );
    } else if (_familyActivityLogs.isNotEmpty) {
      lags.add(
        PillarLagItem(
          pillarTitle: 'Pillar Commitment 2: Family & Friends',
          status: 'On Track (Yellow)',
          description: 'Family activities recorded this week. No time logged today yet.',
          improvementAction: 'Spend 30 minutes having dinner or talking with family in Pillar Commitment 2.',
          isCompromised: true,
          indicatorColor: const Color(0xFFF59E0B),
          icon: Icons.family_restroom,
        ),
      );
    } else {
      lags.add(
        PillarLagItem(
          pillarTitle: 'Pillar Commitment 2: Family & Friends',
          status: 'Not Logged Yet (Yellow)',
          description: 'No time logged with family or friends today.',
          improvementAction: 'Spend 30 minutes having dinner or talking with family in Pillar Commitment 2.',
          isCompromised: true,
          indicatorColor: const Color(0xFFF59E0B),
          icon: Icons.family_restroom,
        ),
      );
    }

    // Pillar 3: Document Submission Vault Custody (Exempt for CEO)
    final isCeo = currentEmployee.roleType.toLowerCase() == 'ceo' || currentEmployee.id.toUpperCase() == 'MN-CEO01';
    if (!isCeo) {
      if (_originalDocuments.isEmpty) {
        lags.add(
          PillarLagItem(
            pillarTitle: 'Pillar Commitment 3: Document Submission',
            status: 'Need to be added (Yellow)',
            description: 'No certificates submitted yet to digital vault custody.',
            improvementAction: 'Submit original certificates to HR in Pillar Commitment 3.',
            isCompromised: true,
            indicatorColor: const Color(0xFFF59E0B),
            icon: Icons.lock_outline,
          ),
        );
      } else {
        final pendingMandatory = _originalDocuments
            .where((d) => d.isMandatory && d.status != DocumentSubmissionStatus.submitted)
            .toList();
        if (pendingMandatory.isEmpty) {
          lags.add(
            PillarLagItem(
              pillarTitle: 'Pillar Commitment 3: Document Submission',
              status: 'All Submitted (Green)',
              description: 'All required original certificates are safely submitted to company vault.',
              improvementAction: 'All certificates are verified by HR.',
              isCompromised: false,
              indicatorColor: const Color(0xFF10B981),
              icon: Icons.lock_outline,
            ),
          );
        } else {
          final names = pendingMandatory.map((d) => d.title.split('(').first.trim()).join(', ');
          lags.add(
            PillarLagItem(
              pillarTitle: 'Pillar Commitment 3: Document Submission',
              status: pendingMandatory.length == 1 ? '1 Document Pending (Yellow)' : 'Documents Missing (Red)',
              description: '${pendingMandatory.length} required original document(s) not yet submitted: $names.',
              improvementAction: 'Submit your pending documents to HR in Pillar Commitment 3.',
              isCompromised: true,
              indicatorColor: pendingMandatory.length == 1 ? const Color(0xFFF59E0B) : const Color(0xFFEF4444),
              icon: Icons.warning_amber_rounded,
            ),
          );
        }
      }
    }

    // Pillar 3: Grooming & Uniform (Omitted for OTM Praveenkumar & CEO)
    if (currentEmployee.hasAttendanceAndGrooming) {
      if (groomingAudits.any((g) => g.empId == _activeEmpId && _isToday(g.date))) {
        if (groomingPercentage >= 80) {
          lags.add(
            PillarLagItem(
              pillarTitle: 'Pillar Commitment 3: Grooming & Uniform',
              status: 'Great (${groomingPercentage.toStringAsFixed(0)}% • $groomingDailyPoints/50 pts)',
              description: 'Clean uniform, proper haircut, and ID card all verified.',
              improvementAction: 'Keep up the neat and clean presentation.',
              isCompromised: false,
              indicatorColor: const Color(0xFF10B981),
              icon: Icons.content_cut,
            ),
          );
        } else {
          lags.add(
            PillarLagItem(
              pillarTitle: 'Pillar Commitment 3: Grooming & Uniform',
              status: 'Needs Improvement (${groomingPercentage.toStringAsFixed(0)}% • $groomingDailyPoints/50 pts)',
              description: 'Grooming compliance is below 80%. Please follow dress code guidelines.',
              improvementAction: 'Speak with HR to review uniform and haircut requirements.',
              isCompromised: true,
              indicatorColor: groomingPercentage >= 60 ? const Color(0xFFF59E0B) : const Color(0xFFEF4444),
              icon: Icons.style,
            ),
          );
        }
      } else {
        lags.add(
          PillarLagItem(
            pillarTitle: 'Pillar Commitment 3: Grooming & Uniform',
            status: 'Compliant (100% • Standard)',
            description: 'In clean corporate uniform and standard presentation. Daily HR check pending.',
            improvementAction: 'Maintain clean uniform, polished shoes, and company ID card.',
            isCompromised: false,
            indicatorColor: const Color(0xFF10B981),
            icon: Icons.content_cut,
          ),
        );
      }
    }

    // Pillar 3: Permissions & Leaves (4.0 Hours max limit + 1 CL)
    final hrRow = currentEmployeeHrAttendanceRow;
    if (hrRow != null) {
      final remHours = hrRow.remainingPermissionHours;
      final clUsed = hrRow.clDaysUsed;
      final isExceeded = hrRow.isPermissionExceeded || hrRow.lopDaysUsed > 0;
      if (!isExceeded) {
        lags.add(
          PillarLagItem(
            pillarTitle: 'Pillar Commitment 3: Permissions & Leaves',
            status: 'On Track (Green)',
            description:
                '${remHours.toStringAsFixed(1)}h permission left out of 4.0h. Leaves used: ${clUsed.toStringAsFixed(clUsed % 1 == 0 ? 0 : 1)}/1 CL.',
            improvementAction: 'Zero salary deduction this month.',
            isCompromised: false,
            indicatorColor: const Color(0xFF10B981),
            icon: Icons.timer,
          ),
        );
      } else {
        lags.add(
          PillarLagItem(
            pillarTitle: 'Pillar Commitment 3: Permissions & Leaves',
            status: 'Leaves Exceeded (Red)',
            description: hrRow.isPermissionExceeded
                ? 'Monthly permission time exceeded 4.0 hours (${hrRow.totalPermissionHours.toStringAsFixed(1)}h used).'
                : 'Loss of Pay leaves incurred (${hrRow.lopDaysUsed.toStringAsFixed(1)} LOP days).',
            improvementAction: 'Keep permission time within 4.0 hours per month.',
            isCompromised: true,
            indicatorColor: const Color(0xFFEF4444),
            icon: Icons.warning_amber_rounded,
          ),
        );
      }
    } else {
      if (!isPermissionExcessHalfDay && casualLeavesUsed <= _monthlyCasualLeavesLimit) {
        lags.add(
          PillarLagItem(
            pillarTitle: 'Pillar Commitment 3: Permissions & Leaves',
            status: 'On Track (Green)',
            description:
                '${permissionHoursRemaining.toStringAsFixed(1)}h permission left out of 4.0h. Leaves used: $casualLeavesUsed/1.',
            improvementAction: 'Zero salary deduction this month.',
            isCompromised: false,
            indicatorColor: const Color(0xFF10B981),
            icon: Icons.timer,
          ),
        );
      } else {
        final reason = isPermissionExcessHalfDay
            ? 'Monthly permission time exceeded 4.0 hours (half-day penalty).'
            : 'Used more than 1 Casual Leave ($casualLeavesUsed used, $salaryDeductionDays day salary deduction).';
        lags.add(
          PillarLagItem(
            pillarTitle: 'Pillar Commitment 3: Permissions & Leaves',
            status: 'Leaves Exceeded (Red)',
            description: reason,
            improvementAction: 'Keep permission time within 4.0 hours per month.',
            isCompromised: true,
            indicatorColor: const Color(0xFFEF4444),
            icon: Icons.warning_amber_rounded,
          ),
        );
      }
    }

    // Pillar 4: Attendance & Punctuality (Official HR Master Ledger - Omitted for OTM & CEO)
    if (currentEmployee.hasAttendanceAndGrooming) {
      if (hrRow != null) {
        final recorded = hrRow.recordedDaysCount > 0 ? hrRow.recordedDaysCount : 14;
        final attended = hrRow.presentDaysCount + (hrRow.lateCount <= HrEmployeeAttendanceRow.maxAllowedLates ? hrRow.lateCount : HrEmployeeAttendanceRow.maxAllowedLates) + hrRow.mnwDaysCount;
        final attPct = ((attended / recorded) * 100.0).clamp(0.0, 100.0);
        if (hrRow.lateCount <= HrEmployeeAttendanceRow.maxAllowedLates && hrRow.lopDaysUsed == 0) {
          lags.add(
            PillarLagItem(
              pillarTitle: 'Pillar Commitment 4: Attendance (HR Master Ledger)',
              status: 'Good (${attPct.toStringAsFixed(0)}% • Green)',
              description:
                  'HR Ledger (Nov 1–$recorded): ${hrRow.presentDaysCount} days present, ${hrRow.lateCount} lates (within ${HrEmployeeAttendanceRow.maxAllowedLates} allowed), ${hrRow.clDaysUsed} CL used.',
              improvementAction: 'Attendance verified and approved by HR department in Master Ledger.',
              isCompromised: false,
              indicatorColor: const Color(0xFF10B981),
              icon: Icons.assignment_turned_in_rounded,
            ),
          );
        } else {
          lags.add(
            PillarLagItem(
              pillarTitle: 'Pillar Commitment 4: Attendance (HR Master Ledger)',
              status: 'Needs Attention (${attPct.toStringAsFixed(0)}% • Yellow)',
              description:
                  'HR Ledger (Nov 1–$recorded): ${hrRow.lateCount} lates (${hrRow.latePenaltyDays} penalty), ${hrRow.lopDaysUsed} LOP days.',
              improvementAction: 'Maintain regular punctuality (maximum ${HrEmployeeAttendanceRow.maxAllowedLates} lates per month).',
              isCompromised: true,
              indicatorColor: const Color(0xFFF59E0B),
              icon: Icons.warning_amber_rounded,
            ),
          );
        }
      } else {
        lags.add(
          PillarLagItem(
            pillarTitle: 'Pillar Commitment 4: Attendance (HR Master Ledger)',
            status: 'Audited by HR (Green)',
            description: 'Attendance recorded and uploaded by HR. Contact HR for any spreadsheet adjustments.',
            improvementAction: 'Daily attendance ledger maintained via Google Sheets.',
            isCompromised: false,
            indicatorColor: const Color(0xFF10B981),
            icon: Icons.assignment_turned_in_rounded,
          ),
        );
      }
    }

    return lags;
  }

  double get currentBmi {
    if (_userHeightCm <= 0 || _userWeightKg <= 0) return 0.0;
    final hM = _userHeightCm / 100.0;
    return _userWeightKg / (hM * hM);
  }

  String get bmiCategory {
    final b = currentBmi;
    if (b <= 0) return 'Need to be added';
    if (b < 18.5) return 'Underweight';
    if (b < 25.0) return 'Healthy (Ideal)';
    if (b < 30.0) return 'Overweight';
    return 'Obese';
  }

  Color get bmiColor {
    final b = currentBmi;
    if (b <= 0) return const Color(0xFF94A3B8); // Slate / Muted
    if (b < 18.5) return const Color(0xFFFBBF24); // amber
    if (b < 25.0) return const Color(0xFF10B981); // emerald green
    if (b < 30.0) return const Color(0xFFF97316); // orange
    return const Color(0xFFEF4444); // red
  }

  double get minIdealWeight => 18.5 * (_userHeightCm / 100.0) * (_userHeightCm / 100.0);
  double get maxIdealWeight => 24.9 * (_userHeightCm / 100.0) * (_userHeightCm / 100.0);

  double get totalCaloriesConsumed =>
      _dailyFoodLogs.where((f) => _isToday(f.timestamp)).fold(0.0, (sum, f) => sum + f.calories);
  double get totalCaloriesBurned =>
      _dailyWorkoutLogs.where((w) => _isToday(w.timestamp)).fold(0.0, (sum, w) => sum + w.caloriesBurned);
  int get totalWorkoutMinutes =>
      _dailyWorkoutLogs.where((w) => _isToday(w.timestamp)).fold(0, (sum, w) => sum + w.durationMinutes);
  int get totalWorkoutSteps => _dailyWorkoutLogs.where((w) => _isToday(w.timestamp)).fold(0, (sum, w) => sum + w.steps);
  double get netCalories => totalCaloriesConsumed - totalCaloriesBurned;

  Employee get currentEmployee {
    if (_activeEmpId.isEmpty) {
      if (_activeRole == 'hr') {
        final hr = _employees.firstWhereOrNull((e) => e.isHr);
        if (hr != null) return hr;
      } else if (_activeRole == 'ceo') {
        final ceo = _employees.firstWhereOrNull((e) => e.isCeo || e.id == 'MN-CEO01');
        if (ceo != null) return ceo;
      }
      return _guestEmployee;
    }
    final emp = _employees.firstWhereOrNull(
      (e) => e.id == _activeEmpId || e.empNo == _activeEmpId || e.email.toLowerCase() == _activeEmpId.toLowerCase(),
    );
    if (emp != null) return emp;
    if (_activeRole == 'hr') {
      final hr = _employees.firstWhereOrNull((e) => e.isHr);
      if (hr != null) return hr;
    } else if (_activeRole == 'ceo') {
      final ceo = _employees.firstWhereOrNull((e) => e.isCeo || e.id == 'MN-CEO01');
      if (ceo != null) return ceo;
    }
    return _guestEmployee;
  }

  /// Ensures standard KONAR SOP tasks exist for the specified employee
  /// The built-in Konar routine lists ("default to-dos") are switched off:
  /// everyone's list holds only what they add themselves or are assigned.
  /// (Tests switch it on to keep exercising the old sample data.)
  static bool seedStandardTasks = false;

  /// Tests only: always start with the built-in sample attendance sheet,
  /// whatever today's month is. The app leaves it off.
  static bool seedSampleAttendanceSheet = false;

  /// The "today" a leave or permission request is made on. Tests can pin it
  /// (e.g. away from the Tuesday week off); the app uses the real clock.
  @visibleForTesting
  static DateTime Function() requestClock = DateTime.now;

  void ensureEmployeeStandardTasks(String empId) {
    if (!seedStandardTasks) return;
    Employee emp;
    try {
      emp = _employees.firstWhere(
        (e) =>
            e.id == empId ||
            (e.empNo.isNotEmpty && e.empNo == empId) ||
            e.email.toLowerCase() == empId.toLowerCase() ||
            (e.isHr && (empId == 'MN-HR1001' || empId == 'MN-HR001' || empId.toLowerCase() == 'hr')) ||
            (e.isCeo && (empId == 'MN-CEO01' || empId.toLowerCase() == 'ceo')) ||
            ((e.isTeamLead || e.isOtm) && (empId == 'MN-TL1002' || empId.toLowerCase() == 'otm')),
        orElse: () => _noMatchEmployee,
      );
    } catch (_) {
      emp = _noMatchEmployee;
    }
    // Unknown id: never fall back to the signed-in user's own profile.
    if (identical(emp, _noMatchEmployee)) {
      if (empId != _activeEmpId) return;
      emp = currentEmployee;
    }

    final isNaveen = emp.id == 'MN-CEO01' || emp.email.toLowerCase().contains('ceo');
    final isMohan =
        emp.isHr || emp.id == 'MN-HR001' || emp.id == 'MN-HR1001' || emp.email.toLowerCase().contains('hr@');
    final isPraveen =
        emp.id == 'MN-TL1002' ||
        emp.email.toLowerCase().contains('praveen') ||
        (emp.isOtm && emp.dept.toLowerCase().contains('online'));

    final possibleIds = <String>{
      empId,
      emp.id,
      if (emp.empNo.isNotEmpty) emp.empNo,
      emp.email.toLowerCase(),
      if (isNaveen) ...{'MN-CEO01', 'ceo'},
      if (isMohan) ...{'MN-HR001', 'MN-HR1001', 'hr'},
      if (isPraveen) ...{'MN-TL1002', '2', 'otm'},
    };

    final hasStandardSops = _tasks.any((t) => t.isCatalogSop && (possibleIds.contains(t.empId) || t.empId == emp.id));

    if (!hasStandardSops) {
      final code = KonarTaskCatalog.resolveRoleCode(emp.role, emp.email, emp.id, emp.dept);
      final standardTasks = KonarTaskCatalog.getStandardTasksForEmployee(emp.id, code, emp.name, emp.role, emp.dept);
      _tasks.addAll(standardTasks);
    }
  }

  /// Ensures that all employees across the workforce have their primary KONAR SOP tasks
  void ensureAllWorkforceStandardTasks() {
    for (final emp in _employees) {
      ensureEmployeeStandardTasks(emp.id);
    }
    _applyTicks();
  }

  // ---- Tick ledger: daily routine ticks survive restarts and reach the TL/CEO ----
  /// date -> empId -> taskId -> {s: 'done'|'later', at, reason, to}
  final Map<String, Map<String, Map<String, Map<String, dynamic>>>> _ticks = {};
  final Set<String> _ticksFromServer = {};
  StreamSubscription<Map<String, Map<String, Map<String, dynamic>>>>? _ticksSubscription;
  String? _ticksDay;

  static String _today() => TaskItem.dayKey(DateTime.now());

  /// Shown for a to-do marked done without a note.
  static const noNoteText = 'Marked done (no note written)';

  /// The person a task belongs to, as the tick ledger names them.
  String _tickOwner(TaskItem t) {
    final e = _employees.firstWhereOrNull((x) => x.id == t.empId || (x.empNo.isNotEmpty && x.empNo == t.empId));
    return e?.id ?? t.empId;
  }

  /// Applies today's ticks to the daily routine tasks. The signed-in
  /// person's own ticks only ever add (their phone is the source); for
  /// everyone else the server copy is followed exactly.
  void _applyTicks() {
    final day = _today();
    final byEmp = _ticks[day];
    if (byEmp == null) return;
    for (final t in _tasks) {
      if (!t.isDefaultSop) continue;
      final owner = _tickOwner(t);
      final rec = byEmp[owner]?[t.id];
      if (rec != null) {
        final st = rec['s']?.toString();
        final note = rec['note']?.toString() ?? '';
        if (st == 'done' && !t.isCompleted) {
          t.status = 'completed';
          t.lastCompletedDate = day;
          t.proof ??= TaskProof(
            type: 'text',
            content: note.isEmpty ? noNoteText : note,
            photoUrl: '',
            timestamp: rec['at']?.toString() ?? '',
          );
        } else if (st == 'done' && note.isNotEmpty && t.proof?.content != note && owner != currentEmployee.id) {
          // Their note arrived after the tick: show what they wrote.
          t.proof = TaskProof(type: 'text', content: note, photoUrl: t.proof?.photoUrl ?? '', timestamp: rec['at']?.toString() ?? '');
        } else if (st == 'later' && t.isPending) {
          t.status = 'postponed';
          t.postponeInfo ??= PostponeInfo(
            reason: rec['reason']?.toString() ?? '',
            postponedTo: rec['to']?.toString() ?? '',
            postponedAt: rec['at']?.toString() ?? '',
          );
        }
      } else if (_ticksFromServer.contains(owner) && t.lastCompletedDate == day && !t.isPending) {
        // Un-ticked on another phone (theirs, or another phone of mine).
        t.status = 'pending';
        t.proof = null;
        t.postponeInfo = null;
        t.lastCompletedDate = null;
      }
    }
  }

  /// Records (or clears, with [state] null) today's tick on a daily routine task.
  void _recordTick(TaskItem t, String? state) {
    if (!t.isDefaultSop) return;
    final day = _today();
    final owner = _tickOwner(t);
    final now = DateTime.now();
    final at =
        '${now.hour % 12 == 0 ? 12 : now.hour % 12}:${now.minute.toString().padLeft(2, '0')} ${now.hour >= 12 ? 'PM' : 'AM'}';
    final forEmp = _ticks.putIfAbsent(day, () => {}).putIfAbsent(owner, () => {});
    Map<String, dynamic>? rec;
    if (state == null) {
      forEmp.remove(t.id);
    } else {
      final note = t.proof?.content.trim() ?? '';
      rec = {
        's': state,
        'at': at,
        'title': t.title,
        // What they wrote when finishing it (their team lead and the CEO see it).
        if (state == 'done' && note.isNotEmpty && note != noNoteText) 'note': note,
        if (state == 'done' && (t.proof?.photoUrl ?? '').isNotEmpty) 'photo': true,
        if (state == 'later' && t.postponeInfo != null) 'reason': t.postponeInfo!.reason,
        if (state == 'later' && t.postponeInfo != null) 'to': t.postponeInfo!.postponedTo,
      };
      forEmp[t.id] = rec;
    }
    _saveLocalTicks(owner, day);
    _firebaseEmployeeService.saveTaskTick(owner, day, t.id, rec).catchError((e) {
      debugPrint('Tick sync note: $e');
    });
  }

  String _ticksPrefKey(String empId, String day) => 'mn_ticks_${empId.toLowerCase()}_$day';

  Future<void> _saveLocalTicks(String empId, String day) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_ticksPrefKey(empId, day), jsonEncode(_ticks[day]?[empId] ?? {}));
    } catch (_) {}
  }

  /// This phone's saved ticks for today, then the server copy.
  Future<void> _loadMyTicks() async {
    final day = _today();
    final me = currentEmployee.id.isNotEmpty ? currentEmployee.id : _activeEmpId;
    if (me.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_ticksPrefKey(me, day));
      if (raw != null && raw.isNotEmpty) {
        final m = (jsonDecode(raw) as Map).map((k, v) => MapEntry(k.toString(), Map<String, dynamic>.from(v as Map)));
        _ticks.putIfAbsent(day, () => {}).putIfAbsent(me, () => {}).addAll(m);
      }
    } catch (_) {}
    try {
      final remote = await _firebaseEmployeeService.loadTaskTicks(me, day);
      if (remote.isNotEmpty) {
        _ticks.putIfAbsent(day, () => {}).putIfAbsent(me, () => {}).addAll(remote);
      }
    } catch (_) {}
    _applyTicks();
    notifyListeners();
  }

  /// Live ticks of everyone for today (team leads and the CEO see them).
  void _subscribeTicks() {
    final day = _today();
    if (_ticksDay == day && _ticksSubscription != null) return;
    _ticksSubscription?.cancel();
    _ticksDay = day;
    try {
      _ticksSubscription = _firebaseEmployeeService
          .streamTaskTicks(day)
          .listen((byEmp) => _onTicks(day, byEmp), onError: (e) => debugPrint('Ticks stream note: $e'));
    } catch (e) {
      debugPrint('Ticks stream error: $e');
    }
  }

  void _onTicks(String day, Map<String, Map<String, Map<String, dynamic>>> byEmp) {
    final mine = currentEmployee.id;
    final dayMap = _ticks.putIfAbsent(day, () => {});
    for (final e in byEmp.entries) {
      // The server copy (which already includes this phone's own pending
      // writes) is the truth for everyone, me included, so an un-tick on my
      // other phone shows here too.
      dayMap[e.key] = Map.of(e.value);
      _ticksFromServer.add(e.key);
      if (e.key == mine || e.key == _activeEmpId) _saveLocalTicks(e.key, day);
    }
    _applyTicks();
    notifyListeners();
  }

  /// The saved to-dos arrived from the server (on start and on every change).
  void _onRemoteTodos(List<TaskItem> remoteTodos) {
    // Keep only default SOP tasks and merge cloud personal todos
    final remoteIds = remoteTodos.map((t) => t.id).toSet();
    final defaultSops = _tasks.where((t) => t.isDefaultSop && !remoteIds.contains(t.id)).toList();
    _tasks = [...remoteTodos, ...defaultSops];
    _todosLoadedFromServer = true;
    _wakePostponed();
    konar.syncMyDutyTodos();
    _ensureMyOrderTodos();
    // Re-applies today's ticks to every-day to-dos (their saved copy says
    // "pending"; the tick record says whether today's is done).
    ensureAllWorkforceStandardTasks();
    notifyListeners();
  }

  /// Test hook: what the to-do stream would deliver (e.g. on reopening).
  @visibleForTesting
  void debugAddEmployee(Employee e) {
    _employees = [..._employees.where((x) => x.id != e.id), e];
    notifyListeners();
  }

  @visibleForTesting
  void debugReceivePersonalTodos(List<TaskItem> todos) => _onRemoteTodos(todos);

  /// Test hook: today's saved tick of [taskId] for [empId].
  @visibleForTesting
  Map<String, dynamic>? debugTick(String empId, String taskId) => _ticks[_today()]?[empId]?[taskId];

  /// Test hook: what the live tick stream would deliver for today.
  @visibleForTesting
  void debugReceiveTicks(Map<String, Map<String, Map<String, dynamic>>> byEmp) => _onTicks(_today(), byEmp);

  /// Test hook: what the live chat stream would deliver.
  @visibleForTesting
  void debugReceiveChats(List<ChatMessage> msgs) => _onRemoteChats(msgs);

  // ---- Saving to the server: visible when it fails ----
  /// The last save that the server refused or that failed, shown to the user.
  String? _saveProblem;
  DateTime? _saveProblemAt;

  /// The latest save problem, if it happened in the last 2 minutes.
  String? get saveProblem {
    final at = _saveProblemAt;
    if (_saveProblem == null || at == null) return null;
    return DateTime.now().difference(at) > const Duration(minutes: 2) ? null : _saveProblem;
  }

  void _onWriteError(String what, Object error) {
    final text = '$error';
    final denied = text.contains('permission-denied') || text.contains('PERMISSION_DENIED');
    final unauth = text.contains('unauthenticated') || text.contains('UNAUTHENTICATED');
    final thing = saveWhatLabel(what);
    _saveProblem = unauth || (denied && !serverLinked)
        ? 'Not saved: this device is not signed in to the server. Sign in again.'
        : denied
        ? 'Not saved ($thing): you are not allowed to change this.'
        : 'Not saved ($thing): check your internet and try again.';
    _saveProblemAt = DateTime.now();
    super.notifyListeners();
  }

  /// A plain name for what failed to save, e.g. "saveOnlineOrder" -> "online order".
  static String saveWhatLabel(String what) {
    var w = what.trim();
    for (final p in const ['save', 'update', 'delete', 'mark', 'set', 'toggle', 'add', 'remove', 'create', 'purge']) {
      if (w.startsWith(p) && w.length > p.length && w[p.length].toUpperCase() == w[p.length]) {
        w = w.substring(p.length);
        break;
      }
    }
    w = w.replaceAllMapped(RegExp(r'(?<=[a-z])([A-Z])'), (m) => ' ${m[1]}').toLowerCase();
    w = w.replaceAll('company notification', 'notice').replaceAll('_', ' ').trim();
    return w.isEmpty ? 'change' : w;
  }

  void clearSaveProblem() {
    _saveProblem = null;
    _saveProblemAt = null;
    super.notifyListeners();
  }

  /// True when changes on this device reach the server: Firebase is set up
  /// and someone is signed in to it. (Always true where Firebase is absent,
  /// e.g. tests.)
  bool get serverLinked {
    if (!FirebaseEmployeeService.isFirebaseAvailable) return true;
    try {
      return FirebaseAuth.instance.currentUser != null;
    } catch (_) {
      return true;
    }
  }

  // ---- Shared records that used to live on one phone only ----
  final List<StreamSubscription<dynamic>> _sharedSubs = [];
  String? _sharedDay;

  void _subscribeSharedRecords() {
    for (final sub in _sharedSubs) {
      sub.cancel();
    }
    _sharedSubs.clear();
    final day = TaskItem.dayKey(DateTime.now());
    _sharedDay = day;
    void listen<T>(Stream<T> stream, void Function(T) onData, String what) {
      try {
        _sharedSubs.add(stream.listen(onData, onError: (e) => debugPrint('$what stream note: $e')));
      } catch (e) {
        debugPrint('$what stream error: $e');
      }
    }

    konar.subscribe();
    purchase.subscribe();
    reminders.subscribe();
    listen(_firebaseEmployeeService.streamCollection('media_assets'), (rows) {
      final list = <CreativeMediaAsset>[];
      for (final r in rows) {
        try {
          list.add(CreativeMediaAsset.fromJson(r));
        } catch (_) {}
      }
      list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      _mediaAssets
        ..clear()
        ..addAll(list);
      notifyListeners();
    }, 'Media');
    listen(_firebaseEmployeeService.streamCollection('blockers'), (rows) {
      _blockers = [
        for (final r in rows)
          if ('${r['id'] ?? ''}'.isNotEmpty) Blocker.fromMap(r),
      ]..sort((a, b) => b.id.compareTo(a.id));
      checkOverdueBlockers();
      syncWorkflowAlarms();
      notifyListeners();
    }, 'Blockers');
    listen(_firebaseEmployeeService.streamCollection('handovers'), (rows) {
      _handovers = [for (final r in rows) Handover.fromMap(r)];
      notifyListeners();
    }, 'Handovers');
    listen(_firebaseEmployeeService.streamDoc('readiness_gate', day), (data) {
      if (data != null && data['depts'] is List) {
        _readinessGate = ReadinessGate.fromMap(data);
        notifyListeners();
      }
    }, 'Readiness');
    listen(_firebaseEmployeeService.streamDoc('attendance_overrides', day), (data) {
      _absentEmployeeIds.clear();
      _manuallyPresentEmployeeIds.clear();
      final marks = data?['marks'];
      if (marks is Map) {
        for (final e in marks.entries) {
          final v = e.value is Map ? '${(e.value as Map)['state']}' : '${e.value}';
          if (v == 'absent') _absentEmployeeIds.add('${e.key}');
          if (v == 'present') _manuallyPresentEmployeeIds.add('${e.key}');
        }
      }
      notifyListeners();
    }, 'Attendance overrides');
  }

  void _saveMedia(CreativeMediaAsset a) =>
      _firebaseEmployeeService.saveDoc('media_assets', a.id, a.toJson(), what: 'media review');
  void _saveBlocker(Blocker b) => _firebaseEmployeeService.saveDoc('blockers', b.id, b.toMap(), what: 'blocker ticket');
  void _saveHandover(Handover h) => _firebaseEmployeeService.saveDoc('handovers', h.id, h.toMap(), what: 'handover');
  void _saveReadiness() => _firebaseEmployeeService.saveDoc(
    'readiness_gate',
    TaskItem.dayKey(DateTime.now()),
    _readinessGate.toMap(),
    what: 'readiness sign-off',
  );

  // ---- Konar online-team records (leads, duties, assets, designs, AC) ----
  late final KonarStore konar = KonarStore(this)..addListener(notifyListeners);

  // ---- Purchase Department (parcels, bills, stock orders, follow-ups) ----
  late final PurchaseStore purchase = PurchaseStore(this)..addListener(notifyListeners);

  /// The signed-in person's reminders (alarm at a date and time).
  late final ReminderStore reminders = ReminderStore(this)..addListener(notifyListeners);

  /// Puts a Konar duty on the signed-in person's to-do list for today (once).
  void ensureDutyTodo({
    required String id,
    required String title,
    required String due,
    String? description,
    bool needsProof = true,
    bool locked = false,
  }) {
    if (_tasks.any((t) => t.id == id)) return;
    // The saved to-dos are not in yet (the duties list can arrive first when
    // the app opens): today's duty may already be marked done on the server.
    // Wait; the to-dos arriving run this again.
    if (FirebaseEmployeeService.isFirebaseAvailable && !_todosLoadedFromServer) return;
    final t = TaskItem(
      id: id,
      empId: currentEmployee.id,
      title: title,
      category: needsProof ? 'Konar duty' : 'Konar duty (no photo)',
      isDefaultSop: false,
      assignedByRole: 'system',
      assignedByName: 'Konar duty',
      due: due,
      priority: 'High Priority',
      status: 'pending',
      // A scorecard duty's to-do cannot be deleted.
      isImmutable: locked,
      forDate: TaskItem.dayKey(DateTime.now()),
      description: (description ?? '').trim().isEmpty ? null : description!.trim(),
    );
    _tasks.insert(0, t);
    notifyListeners();
    // Only if the server has none yet: never "pending" over a done one (the
    // list here may be a cached copy, or another phone made it first).
    _firebaseEmployeeService.createPersonalTodoIfAbsent(t);
  }

  // ---- Connected to-dos (workflows) ----
  List<Workflow> _workflows = [];
  StreamSubscription<(List<Workflow>, bool)>? _workflowsSubscription;
  List<Workflow> get workflows => List.unmodifiable(_workflows);

  /// Tests: put a workflow in the list as if it came from the server.
  @visibleForTesting
  void debugAddWorkflow(Workflow w) {
    _workflows.removeWhere((x) => x.id == w.id);
    _workflows.insert(0, w);
    notifyListeners();
  }

  /// The Konar role code a person is picked by in workflow steps.
  static String workflowRoleOf(Employee e) {
    if (e.isCeo) return 'CEO';
    if (e.isOtm || e.roleCode.toUpperCase() == 'OTM') return 'OTM';
    return e.roleCode.toUpperCase();
  }

  String get myKonarRole => workflowRoleOf(currentEmployee);

  /// The OTM (and the CEO) start workflows and choose who does each step.
  bool get canStartWorkflows {
    final me = currentEmployee;
    return me.isCeo || me.isOtm || me.roleCode.toUpperCase() == 'OTM';
  }

  /// People who can be picked for a step (by their Konar role). An empty
  /// role list (custom steps) means anyone.
  List<Employee> eligibleForWorkflowStep(WorkflowStepTemplate step) {
    final roles = step.roles.map((r) => r.toUpperCase()).toSet();
    return _employees
        .where((e) => roles.isEmpty ? true : roles.contains(workflowRoleOf(e)))
        .where((e) => !e.isCeo || roles.contains('CEO') || roles.isEmpty)
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
  }

  /// Everyone holding one of [roles] (for checkers and default picks).
  List<String> peopleWithRoles(Iterable<String> roles) {
    final r = roles.map((x) => x.toUpperCase()).toSet();
    return [
      for (final e in _employees)
        if (r.contains(workflowRoleOf(e))) e.id,
    ];
  }

  /// Workflows the signed-in person is part of (or started).
  List<Workflow> get myWorkflows {
    final me = currentEmployee.id;
    if (canStartWorkflows) return workflows;
    return workflows.where((w) => w.createdBy == me || w.memberIds.contains(me)).toList();
  }

  /// Steps waiting for the signed-in person right now: (workflow, step index).
  List<(Workflow, int)> get myWorkflowActions {
    final me = currentEmployee.id;
    return [
      for (final w in _workflows)
        if (w.myActionStep(me) != null) (w, w.myActionStep(me)!),
    ];
  }

  String _wfName(String empId) => _employees.firstWhereOrNull((e) => e.id == empId)?.name ?? empId;

  /// Builds the steps of [t] with default people: [assignees] (one list per
  /// step) when given, and checkers from the template's check roles.
  List<WorkflowStep> stepsFromTemplate(WorkflowTemplate t, {List<List<String>> assignees = const []}) {
    final out = <WorkflowStep>[];
    var i = 0;
    for (final s in t.steps) {
      out.add(
        WorkflowStep(
          title: s.title,
          items: s.items,
          assignees: i < assignees.length ? assignees[i].toSet().toList() : const [],
          type: s.type,
          needsPhoto: s.needsPhoto,
          checkers: peopleWithRoles(s.checkRoles),
        ),
      );
      i++;
    }
    return out;
  }

  /// Starts a workflow from [templateKey]. [assignees] has one list of empIds
  /// per step. Returns an error message, or null when started.
  String? createWorkflow({
    required String templateKey,
    required String title,
    String note = '',
    DateTime? dueDate,
    List<List<String>> assignees = const [],
    List<WorkflowStep>? steps,
    String? brand,
    List<String> platforms = const [],
    Map<String, int> listingTargets = const {},
  }) {
    final t = WorkflowTemplate.byKey(templateKey);
    if (t == null) return 'Unknown workflow type.';
    if (!canStartWorkflows) return 'Only the OTM or the CEO can start a workflow.';
    if (title.trim().isEmpty) return 'Give it a name, e.g. "Diwali necklace reel".';
    if (t.key == 'website_listing' && platforms.isEmpty) return 'Pick where it will be listed (Website, App, Meta ...).';
    if (t.key == 'website_listing') {
      for (final p in Workflow.listingPlatforms) {
        if (platforms.contains(p) && (listingTargets[p] ?? 0) <= 0) return 'Write the listing target for $p.';
      }
    }
    // Steps as edited by the OTM (renamed, added, removed), or the template's.
    final planned = steps ?? stepsFromTemplate(t, assignees: assignees);
    final problem = _workflowStepsProblem(planned);
    if (problem != null) return problem;
    final me = currentEmployee;
    final w = Workflow(
      id: 'WF-${_uniqueSuffix()}',
      templateKey: t.key,
      title: title.trim(),
      note: note.trim(),
      createdBy: me.id,
      createdByName: me.name,
      createdAt: DateTime.now(),
      dueDate: dueDate,
      kind: t.kind,
      brand: brand ?? t.brand,
      platforms: [for (final p in Workflow.listingPlatforms) if (platforms.contains(p)) p],
      listingTargets: t.key == 'website_listing'
          ? {
              for (final p in Workflow.listingPlatforms)
                if (platforms.contains(p) && (listingTargets[p] ?? 0) > 0) p: listingTargets[p]!,
            }
          : const {},
      // Everyone on a connected to-do sets their own target date.
      askTargets: t.kind != 'order',
      steps: [
        for (final s in planned)
          s.copyWith(
            title: s.title.trim(),
            items: s.items.where((x) => x.trim().isNotEmpty).toList(),
            assignees: s.assignees.toSet().toList(),
          ),
      ],
    );
    _workflows.insert(0, w);
    notifyListeners();
    _firebaseEmployeeService.saveWorkflow(w).catchError((e) => debugPrint('Save workflow note: $e'));
    _notifyStep(w, 0, started: true);
    if (w.askTargets) _askForTargets(w);
    syncWorkflowAlarms();
    return null;
  }

  /// Everyone on [w] is asked to set the target date for their part.
  void _askForTargets(Workflow w, {Iterable<String>? only}) {
    final people = (only ?? {for (final s in w.steps) ...s.assignees}).toSet()
      ..remove(currentEmployee.id)
      ..remove(_activeEmpId);
    if (people.isEmpty) return;
    final due = w.dueAt;
    postBroadcastNotification(
      title: '🎯 Set your target date: ${w.title}',
      content: 'You are on "${w.title}". Open it and set the date and time you will finish your part'
          '${due == null ? '.' : ', on or before the overall due: ${workflowWhen(due, withTime: w.hasDueTime)}.'}',
      senderName: currentEmployee.name,
      senderRole: currentEmployee.role,
      targetEmpIds: people.toList()..sort(),
      id: 'NOTIF-WFTARGET-${w.id}${only == null ? '' : '-${_uniqueSuffix()}'}',
    );
  }

  /// The signed-in person sets the target date and time for their part of
  /// step [stepIndex]. It must be still to come and, when the connected to-do
  /// has an overall due date, on or before it. Returns null, or why not.
  String? setWorkflowTarget(String workflowId, int stepIndex, DateTime date, {DateTime? now}) {
    final idx = _workflows.indexWhere((w) => w.id == workflowId);
    if (idx == -1) return 'Workflow not found.';
    final w = _workflows[idx];
    if (stepIndex < 0 || stepIndex >= w.steps.length) return 'Step not found.';
    final me = currentEmployee.id;
    final step = w.steps[stepIndex];
    if (!step.assignees.contains(me)) return 'You are not part of this step.';
    if (step.isComplete || step.isDoneBy(me)) return 'Your part of this step is already done.';
    final n = now ?? DateTime.now();
    final day = DateTime(date.year, date.month, date.day);
    if (day.isBefore(DateTime(n.year, n.month, n.day))) return 'Pick today or a later date.';
    final hasTime = date.hour != 0 || date.minute != 0;
    if (hasTime && !date.isAfter(n)) return 'Pick a time that is still to come.';
    final dueAt = w.dueAt;
    // (Once the overall due time has passed, any time still to come is allowed.)
    if (dueAt != null && dueAt.isAfter(n) && date.isAfter(dueAt)) {
      return 'Pick a date and time on or before the overall due (${workflowWhen(dueAt, withTime: w.hasDueTime)}).';
    }
    String two(int v) => v.toString().padLeft(2, '0');
    final iso = '${day.year}-${two(day.month)}-${two(day.day)}T${two(date.hour)}:${two(date.minute)}:00';
    _workflows[idx] = w.copyWithStep(stepIndex, step.copyWith(targets: {...step.targets, me: iso}));
    notifyListeners();
    syncWorkflowAlarms();
    _firebaseEmployeeService
        .updateWorkflowFields(workflowId, {'steps.$stepIndex.targets.$me': iso})
        .catchError((e) => debugPrint('Workflow target note: $e'));
    return null;
  }

  /// "6 Dec 2026, 4:30 PM" (or just the date).
  static String workflowWhen(DateTime d, {bool withTime = true}) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final date = '${d.day} ${months[d.month - 1]} ${d.year}';
    if (!withTime) return date;
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '$date, $h:${d.minute.toString().padLeft(2, '0')} ${d.hour >= 12 ? 'PM' : 'AM'}';
  }

  /// The alarms this phone should ring for the signed-in person: 5 minutes
  /// before each of their target times on a connected to-do that they have
  /// not finished, and 5 minutes before the overall due time when the step it
  /// is at is waiting on them (their part, or their check). Only the people
  /// who still have to act are woken, not whoever started it.
  List<WorkflowAlarm> workflowAlarmsFor({DateTime? now}) {
    final me = currentEmployee.id;
    if (!_isLoggedIn || me.isEmpty) return const [];
    final first = currentEmployee.name.trim().split(RegExp(r'\s+')).first;
    final dear = first.isEmpty ? 'Dear colleague' : 'Dear $first';
    String time(DateTime d) => workflowWhen(d).split(', ').last;
    String day(DateTime d) {
      final n = now ?? DateTime.now();
      final same = d.year == n.year && d.month == n.month && d.day == n.day;
      return same ? 'today' : 'on ${workflowWhen(d, withTime: false)}';
    }

    final out = <WorkflowAlarm>[];
    for (final w in _workflows) {
      if (w.isOrder || w.isComplete) continue;
      for (var i = 0; i < w.steps.length; i++) {
        final s = w.steps[i];
        final at = s.targetAt(me);
        if (at == null || !s.assignees.contains(me) || s.isDoneBy(me) || s.isComplete) continue;
        out.add(WorkflowAlarm(
          key: 'wf:${w.id}:$i:$me',
          workflowId: w.id,
          dueAt: at,
          title: '⏰ Target time in 5 minutes: ${w.title}',
          body: '$dear, this is a reminder that your part of step ${i + 1}, "${s.title}", in the connected '
              'to-do "${w.title}" is due at ${time(at)} ${day(at)}. It is not marked as done yet. '
              'Please complete it and mark your part done in MN Family.',
        ));
      }
      final due = w.dueAt;
      final a = w.activeIndex;
      if (due != null && w.hasDueTime && a >= 0 && a < w.steps.length) {
        final s = w.steps[a];
        final myPart = s.assignees.contains(me) && !s.isDoneBy(me);
        final myCheck = s.checkers.contains(me) && !s.checkedBy.containsKey(me) && s.everyoneDone && s.photoOk;
        // Their own target alarm already rings at the same time.
        final sameAsTarget = myPart && s.targetAt(me) == due;
        if ((myPart || myCheck) && !sameAsTarget) {
          out.add(WorkflowAlarm(
            key: 'wfdue:${w.id}:$me',
            workflowId: w.id,
            dueAt: due,
            title: '⏰ Due in 5 minutes: ${w.title}',
            body: '$dear, the connected to-do "${w.title}" is due at ${time(due)} ${day(due)} and is waiting on you: '
                'step ${a + 1} of ${w.steps.length}, "${s.title}", ${myCheck ? 'needs your check' : 'is not marked done by you yet'}. '
                'Please ${myCheck ? 'check it' : 'complete your part'} in MN Family.',
          ));
        }
      }
    }
    // Blocker tickets you must answer that have no answer yet.
    final ids = {_activeEmpId, me};
    for (final b in _blockers) {
      final due = b.dueAt;
      if (due == null || b.isResolved || b.hasResponse) continue;
      if (!blockerAnswerers(b).any(ids.contains)) continue;
      out.add(WorkflowAlarm(
        key: 'blk:${b.id}:$me',
        workflowId: b.id,
        link: 'blockers',
        dueAt: due,
        title: '⏰ Blocker due in 5 minutes: ${b.againstLabel}',
        body: '$dear, the blocker ticket raised by ${b.raisedByName} (${b.raisedByDept}) against ${b.againstLabel} '
            'must be solved by ${time(due)} ${day(due)} and has no reply yet. Issue: ${b.issue} '
            'Please reply or solve it in MN Family before the due time.',
      ));
    }
    return out;
  }

  /// Brings this phone's connected to-do alarms up to date (new targets set,
  /// finished parts cancelled).
  void syncWorkflowAlarms() {
    WorkflowAlarmService.sync(workflowAlarmsFor()).catchError((e) => debugPrint('To-do alarms note: $e'));
  }

  final Set<String> _overdueWorkflowsTold = {};

  /// The connected to-dos on this phone came from the server (not only the
  /// offline copy from the last time the phone was online).
  bool _workflowsLive = false;

  static String overdueNoticeId(String workflowId) => 'NOTIF-WFOVERDUE-$workflowId';

  /// An overdue notice whose connected to-do is finished (it is no longer
  /// shown, and is removed).
  bool _isStaleOverdueNotice(CompanyNotification n) {
    if (!n.id.startsWith('NOTIF-WFOVERDUE-')) return false;
    final w = _workflows.firstWhereOrNull((x) => overdueNoticeId(x.id) == n.id);
    return w != null && w.isComplete;
  }

  /// Connected to-dos still open more than [Workflow.overdueGraceDays] days
  /// after their overall due date are overdue (the alert zone). Whoever
  /// started it, the people on the step it is held up at and the CEO are
  /// told once (not those whose part is done or still to come).
  ///
  /// Only on live data: the phone's offline copy can be days old and show a
  /// finished one as still open. A finished one's overdue notice is removed.
  void checkOverdueWorkflows({DateTime? now}) {
    if (FirebaseEmployeeService.isFirebaseAvailable && !_workflowsLive) return;
    for (final w in _workflows) {
      if (w.isComplete) {
        final id = overdueNoticeId(w.id);
        if (_companyNotifications.any((n) => n.id == id)) {
          _companyNotifications.removeWhere((n) => n.id == id);
          _firebaseEmployeeService.deleteCompanyNotification(id, quiet: true);
        }
        continue;
      }
      // A person past their own target is asked for the reason (once).
      final me = currentEmployee.id;
      final a = w.activeIndex;
      if (!w.isOrder && a != -1 && w.steps[a].needsDelayReason(me, now)) {
        final lateId = lateNoticeId(w.id, a, me);
        if (!_overdueWorkflowsTold.contains(lateId) && !_companyNotifications.any((n) => n.id == lateId)) {
          _overdueWorkflowsTold.add(lateId);
          postBroadcastNotification(
            title: '⏰ Late: ${w.title}',
            content: 'Your part of "${w.steps[a].title}" is past your target. Open it and write the reason for the delay.',
            senderName: 'MN Family',
            senderRole: 'Connected to-dos',
            targetEmpIds: [me],
            id: lateId,
            onlyIfNew: true,
          );
        }
      }
      if (w.isOrder || !w.isOverdue(now)) continue;
      final id = overdueNoticeId(w.id);
      if (_overdueWorkflowsTold.contains(id) || _companyNotifications.any((n) => n.id == id)) continue;
      _overdueWorkflowsTold.add(id);
      final due = w.dueDate!;
      postBroadcastNotification(
        title: '🚨 Overdue: ${w.title}',
        content: 'Due ${due.day}/${due.month}/${due.year}, now ${w.daysPastDue(now)} days late and still at '
            '"${w.activeIndex == -1 ? '' : w.steps[w.activeIndex].title}". It is in the alert zone until it is finished.',
        senderName: 'MN Family',
        senderRole: 'Connected to-dos',
        targetEmpIds: {w.createdBy, ..._workflowNowIds(w), ..._ceoIds()}.toList()..sort(),
        id: id,
        onlyIfNew: true,
      );
    }
  }

  /// The OTM (and whoever started the to-do): told about change requests
  /// and late parts.
  List<String> _workflowLeadIds(Workflow w) =>
      ({...peopleWithRoles(const ['OTM']), if (w.createdBy.isNotEmpty) w.createdBy}.toList()..sort());

  String _nameOf(String empId) => _employees.where((e) => e.id == empId).firstOrNull?.name ?? empId;

  /// Someone on a step asks the OTM to give their part to another person,
  /// with the reason. The OTM (or the CEO) answers with
  /// [answerWorkflowChange].
  String? requestWorkflowChange(String workflowId, int stepIndex, String reason) {
    final idx = _workflows.indexWhere((w) => w.id == workflowId);
    if (idx == -1) return 'Workflow not found.';
    final w = _workflows[idx];
    if (stepIndex < 0 || stepIndex >= w.steps.length) return 'Step not found.';
    final me = currentEmployee.id;
    final step = w.steps[stepIndex];
    if (!step.assignees.contains(me)) return 'You are not part of this step.';
    if (step.isComplete || step.isDoneBy(me)) return 'Your part of this step is already done.';
    final why = reason.trim();
    if (why.length < 10) return 'Write the reason (at least a few words).';
    _workflows[idx] = w.copyWithStep(stepIndex, step.copyWith(changeRequests: {...step.changeRequests, me: why}));
    notifyListeners();
    _firebaseEmployeeService
        .updateWorkflowFields(workflowId, {'steps.$stepIndex.changeRequests.$me': why})
        .catchError((e) => debugPrint('Workflow change request note: $e'));
    postBroadcastNotification(
      title: '🔁 Change request: ${w.title}',
      content: '${currentEmployee.name} asks to give "${step.title}" to someone else. Reason: $why',
      senderName: currentEmployee.name,
      senderRole: currentEmployee.role,
      targetEmpIds: _workflowLeadIds(w),
    );
    return null;
  }

  /// OTM / CEO: answer a change request. With [replacementId] the part goes
  /// to that person (both are told, each in their own notice); without it
  /// the request is turned down and the person stays on the step.
  String? answerWorkflowChange(String workflowId, int stepIndex, String empId, {String? replacementId}) {
    if (!canStartWorkflows) return 'Only the OTM or the CEO can answer change requests.';
    final idx = _workflows.indexWhere((w) => w.id == workflowId);
    if (idx == -1) return 'Workflow not found.';
    final w = _workflows[idx];
    if (stepIndex < 0 || stepIndex >= w.steps.length) return 'Step not found.';
    final step = w.steps[stepIndex];
    final reason = step.changeRequests[empId];
    if (reason == null) return 'There is no request from this person.';
    final requests = {...step.changeRequests}..remove(empId);
    if (replacementId == null) {
      final kept = w.copyWithStep(stepIndex, step.copyWith(changeRequests: requests));
      _workflows[idx] = kept;
      notifyListeners();
      _firebaseEmployeeService.saveWorkflow(kept).catchError((e) => debugPrint('Workflow change answer note: $e'));
      postBroadcastNotification(
        title: '↩️ Stay on: ${w.title}',
        content: '${currentEmployee.name} kept you on "${step.title}".',
        senderName: currentEmployee.name,
        senderRole: currentEmployee.role,
        targetEmpIds: [empId],
      );
      return null;
    }
    if (replacementId == empId || step.assignees.contains(replacementId)) {
      return 'Pick someone who is not on this step yet.';
    }
    if (!_employees.any((e) => e.id == replacementId)) return 'Person not found.';
    Map<String, String> without(Map<String, String> m) => {...m}..remove(empId);
    final updated = w.copyWithStep(
      stepIndex,
      step.copyWith(
        assignees: [for (final a in step.assignees) a == empId ? replacementId : a],
        doneBy: without(step.doneBy),
        notes: without(step.notes),
        photoBy: step.photoBy.where((x) => x != empId).toList(),
        targets: without(step.targets),
        delayReasons: without(step.delayReasons),
        changeRequests: requests,
      ),
    );
    _workflows[idx] = updated;
    notifyListeners();
    syncWorkflowAlarms();
    _firebaseEmployeeService.saveWorkflow(updated).catchError((e) => debugPrint('Workflow change note: $e'));
    final who = _nameOf(replacementId);
    postBroadcastNotification(
      title: '✅ Change accepted: ${w.title}',
      content: '${currentEmployee.name} gave your part of "${step.title}" to $who. You are off this step.',
      senderName: currentEmployee.name,
      senderRole: currentEmployee.role,
      targetEmpIds: [empId],
    );
    postBroadcastNotification(
      title: '🆕 Added to: ${w.title}',
      content: '${currentEmployee.name} gave you "${step.title}" (in place of ${_nameOf(empId)}).'
          '${updated.askTargets ? ' Set your target date.' : ''}',
      senderName: currentEmployee.name,
      senderRole: currentEmployee.role,
      targetEmpIds: [replacementId],
    );
    return null;
  }

  /// Someone whose part went past their target says why. The OTM is told;
  /// the OTM and the CEO see it under the step.
  String? setWorkflowDelayReason(String workflowId, int stepIndex, String reason, {DateTime? now}) {
    final idx = _workflows.indexWhere((w) => w.id == workflowId);
    if (idx == -1) return 'Workflow not found.';
    final w = _workflows[idx];
    if (stepIndex < 0 || stepIndex >= w.steps.length) return 'Step not found.';
    final me = currentEmployee.id;
    final step = w.steps[stepIndex];
    if (!step.assignees.contains(me)) return 'You are not part of this step.';
    if (!step.isPersonLate(me, now)) return 'Your part is not late.';
    final why = reason.trim();
    if (why.length < 10) return 'Write the actual reason for the delay (at least a few words).';
    _workflows[idx] = w.copyWithStep(stepIndex, step.copyWith(delayReasons: {...step.delayReasons, me: why}));
    notifyListeners();
    _firebaseEmployeeService
        .updateWorkflowFields(workflowId, {'steps.$stepIndex.delayReasons.$me': why})
        .catchError((e) => debugPrint('Workflow delay reason note: $e'));
    postBroadcastNotification(
      title: '⏰ Delay reason: ${w.title}',
      content: '${currentEmployee.name} is late on "${step.title}". Reason: $why',
      senderName: currentEmployee.name,
      senderRole: currentEmployee.role,
      targetEmpIds: _workflowLeadIds(w),
    );
    return null;
  }

  /// The notice that asks a late person for their reason (one per part).
  static String lateNoticeId(String workflowId, int step, String empId) => 'NOTIF-WFLATE-$workflowId-$step-$empId';

  String? _workflowStepsProblem(List<WorkflowStep> steps) {
    if (steps.isEmpty) return 'Add at least one step.';
    for (var i = 0; i < steps.length; i++) {
      final s = steps[i];
      if (s.title.trim().isEmpty) return 'Step ${i + 1} needs a name.';
      if (s.assignees.isEmpty) return 'Pick at least one person for "${s.title.trim()}".';
    }
    return null;
  }

  /// OTM / CEO: change the steps of a running workflow. Finished steps stay
  /// as they were; the current and later steps can be renamed, re-staffed,
  /// removed, or new steps added in between. Ticks already given are kept for
  /// people still on a step. Returns an error message, or null when saved.
  String? updateWorkflowSteps(String workflowId, List<WorkflowStep> steps) {
    final idx = _workflows.indexWhere((w) => w.id == workflowId);
    if (idx == -1) return 'Workflow not found.';
    final old = _workflows[idx];
    if (!canStartWorkflows) return 'Only the OTM or the CEO can change the steps.';
    final done = old.stepsDone;
    if (steps.length < done) return 'Finished steps cannot be removed.';
    for (var i = 0; i < done; i++) {
      if (steps[i].title != old.steps[i].title || steps[i].assignees.join(',') != old.steps[i].assignees.join(',')) {
        return 'Finished steps cannot be changed.';
      }
    }
    final problem = _workflowStepsProblem(steps);
    if (problem != null) return problem;
    final cleaned = [
      for (var i = 0; i < steps.length; i++)
        i < done
            ? old.steps[i]
            : steps[i].copyWith(
                title: steps[i].title.trim(),
                items: steps[i].items.where((x) => x.trim().isNotEmpty).toList(),
                assignees: steps[i].assignees.toSet().toList(),
                // Keep ticks, comments and photos only for people still on the step.
                doneBy: {
                  for (final e in steps[i].doneBy.entries)
                    if (steps[i].assignees.contains(e.key)) e.key: e.value,
                },
                notes: {
                  for (final e in steps[i].notes.entries)
                    if (steps[i].assignees.contains(e.key)) e.key: e.value,
                },
                photoBy: steps[i].photoBy.where(steps[i].assignees.contains).toList(),
                checkedBy: {
                  for (final e in steps[i].checkedBy.entries)
                    if (steps[i].checkers.contains(e.key)) e.key: e.value,
                },
              ),
    ];
    final updated = old.copyWith(steps: cleaned);
    _workflows[idx] = updated;
    notifyListeners();
    _firebaseEmployeeService.saveWorkflow(updated).catchError((e) => debugPrint('Save workflow edit note: $e'));
    // People newly added to a step set their own target date too.
    if (updated.askTargets) {
      final before = {for (final s in old.steps) ...s.assignees};
      final added = {for (final s in updated.steps) ...s.assignees}.difference(before);
      if (added.isNotEmpty) _askForTargets(updated, only: added);
    }
    // Whoever is newly on the step being worked on now is told.
    final a = updated.activeIndex;
    if (a != -1) {
      final before = a < old.steps.length && old.activeIndex == a && old.steps[a].title == updated.steps[a].title
          ? old.steps[a].assignees.toSet()
          : <String>{};
      final added = updated.steps[a].assignees.where((x) => !before.contains(x)).toList();
      if (added.isNotEmpty) {
        postBroadcastNotification(
          title: '🔓 Your turn: ${updated.title}',
          content: 'Step ${a + 1} of ${updated.steps.length}: ${updated.steps[a].title}.',
          senderName: currentEmployee.name,
          senderRole: currentEmployee.role,
          targetEmpIds: added,
        );
      }
    } else if (old.activeIndex != -1) {
      _notifyFinished(updated);
    }
    return null;
  }

  /// Photos added on workflow steps, by "workflowId/step/empId" (this phone's
  /// copy; others load from the server when opened).
  final Map<String, String> _workflowPhotos = {};

  Future<String?> workflowPhoto(String workflowId, int step, String empId) async {
    final key = '$workflowId/$step/$empId';
    final local = _workflowPhotos[key];
    if (local != null) return local;
    final remote = await _firebaseEmployeeService.loadWorkflowPhoto(workflowId, step, empId);
    if (remote != null) _workflowPhotos[key] = remote;
    return remote;
  }

  /// The signed-in person marks (or un-marks) their part of the current step.
  /// When the last person finishes, the next step unlocks for its people.
  /// On an approval step, marking done = approving.
  String? markWorkflowStep(
    String workflowId,
    int stepIndex, {
    bool done = true,
    String comment = '',
    String? photoDataUrl,
    Map<String, int>? listingCounts,
    String listingReason = '',
  }) {
    final idx = _workflows.indexWhere((w) => w.id == workflowId);
    if (idx == -1) return 'Workflow not found.';
    final w = _workflows[idx];
    final me = currentEmployee.id;
    if (stepIndex != w.activeIndex) {
      return stepIndex > w.activeIndex && w.activeIndex != -1
          ? 'This step is locked until the step before it is done.'
          : 'This step is already complete.';
    }
    final step = w.steps[stepIndex];
    if (!step.assignees.contains(me)) return 'You are not part of this step.';
    final note = comment.trim();
    final hasNewPhoto = photoDataUrl != null && photoDataUrl.isNotEmpty;
    // Listing: the numbers listed on each platform today (once per to-do;
    // whoever lists them enters them, the others may correct them).
    final isListingStep = stepIndex == w.listingStepIndex;
    final why = listingReason.trim();
    if (done && isListingStep) {
      final problem = listingProblem(w, listingCounts, why);
      if (problem != null) return problem;
    }
    if (done) {
      // Everyone writes what they did.
      if (note.length < 2) return 'Write a short comment about your part.';
      // A step that needs a photo: the last person must add one if nobody has.
      final othersDone = step.assignees.where((x) => x != me).every(step.doneBy.containsKey);
      if (step.needsPhoto && othersDone && !step.hasPhoto && !hasNewPhoto) {
        return 'This step needs at least one photo. Please add a photo.';
      }
    }
    final map = Map<String, String>.from(step.doneBy);
    final notes = Map<String, String>.from(step.notes);
    final photos = List<String>.from(step.photoBy);
    if (done) {
      HapticFeedback.lightImpact(); // my part of the step is done
      map[me] = DateTime.now().toIso8601String();
      notes[me] = note;
      if (hasNewPhoto && !photos.contains(me)) photos.add(me);
    } else {
      map.remove(me);
      notes.remove(me);
      photos.remove(me);
    }
    var updated = w.copyWithStep(
      stepIndex,
      step.copyWith(doneBy: map, notes: notes, photoBy: photos, returnNote: done ? '' : null),
    );
    final listed = done && isListingStep && listingCounts != null;
    final unlisted = !done && isListingStep && map.isEmpty && w.hasListingCounts;
    if (listed) {
      updated = updated.copyWith(
        listingDone: {for (final p in w.listingPlatformsUsed) p: listingCounts[p] ?? 0},
        listingReason: why,
        listingBy: me,
        listingByName: currentEmployee.name,
        listingAt: DateTime.now(),
      );
    } else if (unlisted) {
      updated = updated.copyWith(clearListing: true);
    }
    _workflows[idx] = updated;
    if (done && hasNewPhoto) {
      _workflowPhotos['$workflowId/$stepIndex/$me'] = photoDataUrl;
      _firebaseEmployeeService.saveWorkflowPhoto(workflowId, stepIndex, me, photoDataUrl);
    }
    notifyListeners();
    _firebaseEmployeeService
        .setWorkflowStepDone(workflowId, stepIndex, me, done ? map[me] : null, note: note, photo: photos.contains(me))
        .catchError((e) => debugPrint('Workflow tick note: $e'));
    if (done && step.returnNote.isNotEmpty) {
      _firebaseEmployeeService.updateWorkflowFields(workflowId, {'steps.$stepIndex.returnNote': ''});
    }
    if (listed || unlisted) {
      _firebaseEmployeeService.updateWorkflowFields(workflowId, {
        'listingDone': updated.listingDone,
        'listingReason': updated.listingReason,
        'listingBy': updated.listingBy,
        'listingByName': updated.listingByName,
        'listingAt': updated.listingAt?.toIso8601String() ?? '',
      });
    }
    if (listed) _tellListing(updated);
    if (done) _afterStepTick(w, updated, stepIndex);
    // Done: its alarm is cancelled (and set again if it was undone).
    syncWorkflowAlarms();
    return null;
  }

  /// Why the day's listing numbers can't be saved, or null. Each platform
  /// needs a number (0 or more); a platform short of its target needs the
  /// reason. Someone marking the step after the numbers were entered may
  /// leave them out.
  String? listingProblem(Workflow w, Map<String, int>? counts, String reason) {
    if (counts == null) {
      return w.hasListingCounts ? null : 'Enter how many products were listed on each platform today.';
    }
    for (final p in w.listingPlatformsUsed) {
      final n = counts[p];
      if (n == null) return 'Enter how many were listed on $p today.';
      if (n < 0 || n > 9999) return 'Check the number for $p.';
    }
    final short = [
      for (final p in w.listingPlatformsUsed)
        if ((w.listingTargets[p] ?? 0) > (counts[p] ?? 0)) p,
    ];
    if (short.isNotEmpty && reason.trim().length < 3) {
      return 'Short of the target on ${short.join(', ')}: write the reason.';
    }
    return null;
  }

  /// The OTM and the CEO see each day's listing numbers (and the reason
  /// when a target was missed).
  void _tellListing(Workflow w) {
    final to = {...peopleWithRoles(const ['OTM']), ..._ceoIds()}
      ..remove(currentEmployee.id)
      ..remove(_activeEmpId);
    if (to.isEmpty) return;
    final short = w.listingShort;
    postBroadcastNotification(
      title: '${short.isEmpty ? '🛍️' : '⚠️'} Listing ${short.isEmpty ? 'done' : 'short of target'}: ${w.title}',
      content: '${currentEmployee.name}: ${w.listingSummary}.'
          '${short.isEmpty ? '' : ' Reason: ${w.listingReason}'}',
      senderName: currentEmployee.name,
      senderRole: currentEmployee.role,
      targetEmpIds: to.toList()..sort(),
      id: 'NOTIF-WFLIST-${w.id}-${_uniqueSuffix()}',
    );
  }

  /// The checker's second tick ("(Check)" stages): only once the people on
  /// the step are done (and the photo is there).
  String? checkWorkflowStep(String workflowId, int stepIndex, {String comment = ''}) {
    final idx = _workflows.indexWhere((w) => w.id == workflowId);
    if (idx == -1) return 'Workflow not found.';
    final w = _workflows[idx];
    final me = currentEmployee.id;
    if (stepIndex != w.activeIndex) return 'This step is not the current one.';
    final step = w.steps[stepIndex];
    if (!step.checkers.contains(me)) return 'You are not the checker for this step.';
    if (!step.everyoneDone || !step.photoOk) return 'Wait until the people on this step are done.';
    final at = DateTime.now().toIso8601String();
    final checked = {...step.checkedBy, me: at};
    final notes = {...step.notes, if (comment.trim().isNotEmpty) 'check_$me': comment.trim()};
    final updated = w.copyWithStep(stepIndex, step.copyWith(checkedBy: checked, notes: notes));
    _workflows[idx] = updated;
    notifyListeners();
    _firebaseEmployeeService.updateWorkflowFields(workflowId, {
      'steps.$stepIndex.checkedBy.$me': at,
      if (comment.trim().isNotEmpty) 'steps.$stepIndex.notes.check_$me': comment.trim(),
    });
    _afterStepTick(w, updated, stepIndex);
    return null;
  }

  /// An approver sends the work back to the step before, with a note: that
  /// step's ticks are cleared and its people are told why.
  String? sendBackWorkflowStep(String workflowId, int stepIndex, String note) {
    final idx = _workflows.indexWhere((w) => w.id == workflowId);
    if (idx == -1) return 'Workflow not found.';
    final w = _workflows[idx];
    final me = currentEmployee.id;
    if (stepIndex != w.activeIndex) return 'This step is not the current one.';
    final step = w.steps[stepIndex];
    if (!step.isApproval) return 'Only an approval step can send work back.';
    if (!step.assignees.contains(me)) return 'You are not the approver of this step.';
    if (stepIndex == 0) return 'There is no step before this one.';
    final why = note.trim();
    if (why.length < 3) return 'Write what needs to change.';
    final prev = stepIndex - 1;
    final list = List.of(w.steps);
    list[prev] = list[prev].reset(note: '${currentEmployee.name}: $why');
    list[stepIndex] = step.reset();
    final updated = w.copyWith(steps: list);
    _workflows[idx] = updated;
    notifyListeners();
    _firebaseEmployeeService.saveWorkflow(updated).catchError((e) => debugPrint('Send back note: $e'));
    postBroadcastNotification(
      title: '↩️ Sent back: ${w.title}',
      content: '${currentEmployee.name} sent "${list[prev].title}" back: $why',
      senderName: currentEmployee.name,
      senderRole: currentEmployee.role,
      targetEmpIds: {...list[prev].assignees, w.createdBy}.toList(),
    );
    return null;
  }

  /// After a tick: tell the checkers when only their tick is missing, the
  /// next step's people when the step is complete, and everyone when the
  /// whole workflow is done. Orders: after delivery, the review to-do.
  void _afterStepTick(Workflow before, Workflow updated, int stepIndex) {
    final s = updated.steps[stepIndex];
    if (s.waitingForCheck && !before.steps[stepIndex].waitingForCheck) {
      postBroadcastNotification(
        title: '☑️ Check needed: ${updated.title}',
        content: 'Step ${stepIndex + 1}: ${s.title} is done by everyone. Please check it.',
        senderName: currentEmployee.name,
        senderRole: currentEmployee.role,
        targetEmpIds: s.checkers.where((c) => !s.checkedBy.containsKey(c)).toList(),
      );
    }
    if (!s.isComplete || before.steps[stepIndex].isComplete) return;
    konar.onStepComplete(updated, stepIndex);
    if (updated.isComplete) {
      _notifyFinished(updated);
    } else {
      _notifyStep(updated, stepIndex + 1);
    }
  }

  /// Finished: whoever started it is told (the people on it each finished
  /// their own part and need no notice).
  void _notifyFinished(Workflow w) {
    postBroadcastNotification(
      title: '✅ Completed: ${w.title}',
      content: 'All ${w.steps.length} steps of "${w.title}" are done.',
      senderName: currentEmployee.name,
      senderRole: currentEmployee.role,
      targetEmpIds: [w.createdBy],
    );
  }

  /// The people on the step being worked on now (doers and checkers).
  Set<String> _workflowNowIds(Workflow w) {
    final a = w.activeIndex;
    if (a < 0 || a >= w.steps.length) return {};
    return {...w.steps[a].assignees, ...w.steps[a].checkers};
  }

  /// OTM / CEO: delete a connected to-do (and its step photos) for everyone.
  String? deleteWorkflow(String workflowId) {
    if (!canStartWorkflows) return 'Only the OTM or the CEO can delete a connected to-do.';
    final idx = _workflows.indexWhere((w) => w.id == workflowId);
    if (idx == -1) return 'Workflow not found.';
    final w = _workflows.removeAt(idx);
    notifyListeners();
    syncWorkflowAlarms();
    _firebaseEmployeeService.deleteDoc('workflows', w.id, what: 'workflow');
    for (var i = 0; i < w.steps.length; i++) {
      for (final emp in w.steps[i].photoBy) {
        _workflowPhotos.remove('${w.id}/$i/$emp');
        _firebaseEmployeeService.deleteDoc('workflow_photos', '${w.id}_${i}_$emp', what: 'workflow photo');
      }
    }
    // Whoever started it and the people working on it now; finished parts
    // and steps not reached yet are not in anyone's list.
    final told = {w.createdBy, ..._workflowNowIds(w)}
      ..remove(currentEmployee.id)
      ..remove(_activeEmpId);
    if (told.isNotEmpty) {
      postBroadcastNotification(
        title: '🗑️ Removed: ${w.title}',
        content: '${currentEmployee.name} deleted this connected to-do.',
        senderName: currentEmployee.name,
        senderRole: currentEmployee.role,
        targetEmpIds: told.toList(),
      );
    }
    return null;
  }

  /// Konar p45: when an online order is completed, its sales person gets a
  /// to-do to send the Google review link.
  void _addOrderReviewTodo(OnlineOrderModel order) {
    final link = konar.settings.googleReviewLink;
    final handler = order.reallocatedToEmpId ?? order.handledByEmpId;
    final me = currentEmployee;
    // Staff may only create their own to-dos; when someone else finishes the
    // order, the handler gets a notice instead (the database would refuse
    // the to-do).
    if (handler != me.id && !(me.isCeo || me.isHr || me.isTeamLead)) {
      postBroadcastNotification(
        title: '⭐ Send the Google review link to ${order.customerName}',
        content:
            'Order #${order.orderId} is complete. ${link.isEmpty ? 'Share the review QR or link.' : 'Review link: $link'}',
        senderName: me.name,
        senderRole: me.role,
        targetEmpIds: [handler],
      );
      return;
    }
    assignTask(
      empId: order.reallocatedToEmpId ?? order.handledByEmpId,
      title: 'Send the Google review link to ${order.customerName}',
      category: 'Happy Customer',
      priority: 'High Priority',
      due: '06:00 PM',
      assignedByRole: 'system',
      assignedByName: 'Online order #${order.orderId}',
      description: link.isEmpty ? 'Share the review QR or link.' : 'Review link: $link',
    );
  }

  /// Customer phone numbers are kept apart: only the people on the order
  /// or lead, the OSH, the OTM and the CEO can read them.
  void saveCustomerPhone(String id, String phone, List<String> ownerIds) {
    _customerPhones[id] = phone.trim();
    _firebaseEmployeeService.saveDoc('customer_contacts', id, {
      'id': id,
      'phone': phone.trim(),
      'ownerIds': ownerIds,
      'at': DateTime.now().toIso8601String(),
    }, what: 'customer phone');
  }

  final Map<String, String> _customerPhones = {};
  Future<String?> customerPhone(String id) async {
    if (_customerPhones.containsKey(id)) return _customerPhones[id];
    final p = await _firebaseEmployeeService.loadDocField('customer_contacts', id, 'phone');
    if (p != null) _customerPhones[id] = p;
    return p;
  }

  /// OTM / CEO: keep the steps of a workflow as a template for next time.
  String? saveWorkflowTemplate({
    required String name,
    String emoji = '🧩',
    String description = '',
    required List<WorkflowStep> steps,
  }) {
    if (!canStartWorkflows) return 'Only the OTM or the CEO can save templates.';
    if (name.trim().isEmpty) return 'Give the template a name.';
    if (steps.isEmpty) return 'Add at least one step.';
    final t = WorkflowTemplate(
      key: 'saved_${_uniqueSuffix()}',
      name: name.trim(),
      emoji: emoji,
      description: description.trim().isEmpty ? '${steps.length} steps' : description.trim(),
      steps: [
        for (final s in steps)
          WorkflowStepTemplate(
            s.title.trim(),
            s.items,
            {for (final p in s.assignees) ..._employees.where((e) => e.id == p).map(workflowRoleOf)}.toList(),
            type: s.type,
            needsPhoto: s.needsPhoto,
          ),
      ],
      saved: true,
      createdBy: currentEmployee.id,
    );
    WorkflowTemplate.savedTemplates[t.key] = t;
    notifyListeners();
    _firebaseEmployeeService.saveDoc('workflow_templates', t.key, t.toMap(), what: 'workflow template');
    return null;
  }

  void deleteWorkflowTemplate(String key) {
    if (!canStartWorkflows) return;
    WorkflowTemplate.savedTemplates.remove(key);
    notifyListeners();
    _firebaseEmployeeService.deleteDoc('workflow_templates', key, what: 'workflow template');
  }

  void _notifyStep(Workflow w, int i, {bool started = false}) {
    if (i < 0 || i >= w.steps.length) return;
    final s = w.steps[i];
    final others = s.assignees.map(_wfName).join(', ');
    postBroadcastNotification(
      title: started
          ? '🧭 New: ${w.title}'
          : (s.isApproval ? '🖊️ Approval needed: ${w.title}' : '🔓 Your turn: ${w.title}'),
      content: 'Step ${i + 1} of ${w.steps.length}: ${s.title}. With: $others.',
      senderName: currentEmployee.name,
      senderRole: currentEmployee.role,
      targetEmpIds: s.assignees,
    );
  }

  /// The index of [taskId] for the signed-in person (daily routine ids are
  /// shared by everyone with the same role, so match the owner first).
  int _myTaskIndex(String taskId) {
    final mine = <String>{
      _activeEmpId,
      currentEmployee.id,
      if (currentEmployee.empNo.isNotEmpty) currentEmployee.empNo,
    };
    final i = _tasks.indexWhere((t) => t.id == taskId && mine.contains(t.empId));
    return i != -1 ? i : _tasks.indexWhere((t) => t.id == taskId);
  }

  /// Retrieves tasks for any employee, with flexible ID matching and standard task guarantee
  List<TaskItem> getTasksForEmployee(String empId) =>
      // Yesterday's duties are not today's work (missed ones were reported).
      _allTasksForEmployee(empId).where((t) => !t.isPastDuty()).toList();

  List<TaskItem> _allTasksForEmployee(String empId) {
    Employee emp;
    try {
      emp = _employees.firstWhere(
        (e) =>
            e.id == empId ||
            (e.empNo.isNotEmpty && e.empNo == empId) ||
            e.email.toLowerCase() == empId.toLowerCase() ||
            (e.isHr && (empId == 'MN-HR1001' || empId == 'MN-HR001' || empId.toLowerCase() == 'hr')) ||
            (e.isCeo && (empId == 'MN-CEO01' || empId.toLowerCase() == 'ceo')) ||
            ((e.isTeamLead || e.isOtm) && (empId == 'MN-TL1002' || empId.toLowerCase() == 'otm')),
        orElse: () => _noMatchEmployee,
      );
    } catch (_) {
      emp = _noMatchEmployee;
    }
    // Unknown id: return nothing rather than the viewer's own tasks.
    if (identical(emp, _noMatchEmployee)) {
      if (empId != _activeEmpId) {
        return _tasks.where((t) => t.empId == empId).toList();
      }
      emp = currentEmployee;
    }

    final isNaveen = emp.id == 'MN-CEO01' || emp.email.toLowerCase().contains('ceo');
    final isMohan =
        emp.isHr || emp.id == 'MN-HR001' || emp.id == 'MN-HR1001' || emp.email.toLowerCase().contains('hr@');
    final isPraveen =
        emp.id == 'MN-TL1002' ||
        emp.email.toLowerCase().contains('praveen') ||
        (emp.isOtm && emp.dept.toLowerCase().contains('online'));

    final possibleIds = <String>{
      empId,
      emp.id,
      if (emp.empNo.isNotEmpty) emp.empNo,
      emp.email.toLowerCase(),
      if (isNaveen) ...{'MN-CEO01', 'ceo'},
      if (isMohan) ...{'MN-HR001', 'MN-HR1001', 'hr'},
      if (isPraveen) ...{'MN-TL1002', '2', 'otm'},
    };

    ensureEmployeeStandardTasks(emp.id);

    return _tasks.where((t) => possibleIds.contains(t.empId) || t.empId == emp.id).toList();
  }

  List<TaskItem> get currentEmployeeTasks {
    return getTasksForEmployee(_activeEmpId);
  }

  // ---- Working department (people in more than one department) ----
  // When someone also works in other departments, they choose which one they
  // are working in when they open their work (once each time the app opens,
  // changeable any time); their work pages then show that department only.
  String? _workingDept;
  String? _workingDeptFor;

  /// Main department first, then the secondary ones.
  List<String> get myDepts => currentEmployee.allDepts;
  bool get worksInManyDepts => myDepts.length > 1;

  /// True until a person with more than one department picks one.
  bool get needsDeptChoice => worksInManyDepts && _workingDeptFor != currentEmployee.id;

  /// The department the signed-in person is working in now (their main one
  /// until they choose).
  String get workingDept {
    final d = _workingDept;
    if (_workingDeptFor == currentEmployee.id && d != null && currentEmployee.worksIn(d)) return d;
    return currentEmployee.dept;
  }

  void setWorkingDept(String dept) {
    if (!currentEmployee.worksIn(dept)) return;
    _workingDept = dept;
    _workingDeptFor = currentEmployee.id;
    notifyListeners();
  }

  /// The department a to-do belongs to (untagged = the owner's main one).
  static String deptOfTask(TaskItem t, Employee owner) {
    final d = (t.dept ?? '').trim();
    return d.isNotEmpty ? d : owner.dept;
  }

  static bool sameDept(String a, String b) =>
      Employee.normalizeDept(a).toLowerCase() == Employee.normalizeDept(b).toLowerCase();

  /// True when department [d] is part of what a lead of [leadDept] leads (the
  /// online / operations lead leads every online department).
  static bool deptInLeadArea(String leadDept, String d) =>
      isOnlineDept(leadDept) ? isOnlineDept(d) : sameDept(leadDept, d);

  /// [owner]'s to-dos for one department ([dept]); everything when they have
  /// only one department.
  List<TaskItem> tasksInDept(Employee owner, List<TaskItem> tasks, String dept) {
    if (owner.allDepts.length < 2) return tasks;
    return tasks.where((t) => sameDept(deptOfTask(t, owner), dept)).toList();
  }

  /// The signed-in person's to-dos for the department they are working in.
  /// (Reports and the 9 PM summary still use every to-do.)
  List<TaskItem> get myWorkTasks => tasksInDept(currentEmployee, currentEmployeeTasks, workingDept);
  List<TaskItem> get myWorkTasksToday => myWorkTasks.where((t) => t.futureDayLabel() == null).toList();

  /// Which of [assignee]'s departments a to-do from the signed-in person is
  /// for: a department they share, else the assignee's main one.
  String deptForAssignment(Employee assignee) {
    if (assignee.allDepts.length < 2) return assignee.dept;
    final me = currentEmployee;
    for (final d in assignee.allDepts) {
      if (me.worksIn(d)) return d;
    }
    // A lead's task is for the department they lead.
    for (final d in assignee.allDepts) {
      if (!me.isCeo && !me.isHr && deptInLeadArea(me.dept, d)) return d;
    }
    return assignee.dept;
  }

  /// Today's list: everything except to-dos planned for a later day.
  List<TaskItem> get currentEmployeeTasksToday =>
      currentEmployeeTasks.where((t) => t.futureDayLabel() == null).toList();

  /// The signed-in team lead's team (used by the TL portal, Team Directory
  /// and Absentees screens so they always agree). The Online Team Manager
  /// leads the whole online/operations team; other leads see their department.
  List<Employee> get myTeamMembers => teamMembersOf(currentEmployee);

  /// The team [me] leads (see [myTeamMembers]).
  List<Employee> teamMembersOf(Employee me) {
    final curDept = me.dept.trim().toLowerCase();
    final wholeOnlineTeam =
        me.isOtm || me.roleCode == 'OTM' || curDept.contains('online') || curDept.contains('operation');
    return _employees.where((e) {
      if (e.isCeo || e.isHr || e.id == me.id) return false;
      final d = e.dept.trim().toLowerCase();
      // The online team lead leads the online team (incl. its Sales, Media,
      // Technology sub-teams) and its outside support, but not staff of a
      // separately created department (e.g. a new showroom department).
      if (wholeOnlineTeam) {
        return isOnlineDept(e.dept) ||
            e.isExternalSupport ||
            !_isSeparateDepartment(e.dept) ||
            e.secondaryDepts.any(isOnlineDept);
      }
      if (curDept.isEmpty) return false;
      // Staff whose main or secondary department is this lead's department.
      return d == curDept || e.secondaryDepts.any((x) => x.trim().toLowerCase() == curDept);
    }).toList();
  }

  List<TaskItem> get operationsDeptTasks {
    final curDept = currentEmployee.dept.toLowerCase();
    final isLead = isTeamLead;
    final opsEmpIds = _employees
        .where((e) {
          if (e.roleType == 'ceo' || e.roleType == 'hr') return false;
          if (isLead && !isCeo && !isHr) {
            return e.dept.toLowerCase() == curDept;
          }
          return true;
        })
        .map((e) => e.id)
        .toSet();
    // A lead also follows their whole team and the outside support staff.
    if (isLead && !isCeo && !isHr) {
      opsEmpIds.addAll(myTeamWithSupport.map((e) => e.id));
    }
    return _tasks.where((t) => opsEmpIds.contains(t.empId)).toList();
  }

  final FirebaseEmployeeService _firebaseEmployeeService = FirebaseEmployeeService();
  StreamSubscription<List<Employee>>? _employeeSubscription;
  StreamSubscription<List<String>>? _departmentsSubscription;
  StreamSubscription<List<Map<String, dynamic>>>? _departmentDocsSubscription;
  StreamSubscription<Set<String>>? _deletedDepartmentsSubscription;
  StreamSubscription<List<SocialCauseItem>>? _socialCausesSubscription;
  StreamSubscription<List<CompanyNotification>>? _notificationsSubscription;
  StreamSubscription<List<TaskItem>>? _personalTodosSubscription;
  StreamSubscription<List<OnlineOrderModel>>? _onlineOrdersSubscription;
  StreamSubscription<List<ChatMessage>>? _chatMessagesSubscription;
  StreamSubscription<List<KonarBookModel>>? _konarBooksSubscription;
  bool _firebaseSyncActive = false;
  bool get firebaseSyncActive => _firebaseSyncActive;
  bool _remoteEmployeesLoaded = false;

  // Real-time Departments Registry & Blacklist
  final Set<String> _deletedDepartments = {};
  Set<String> get deletedDepartments => Set.unmodifiable(_deletedDepartments);

  final List<String> _registeredDepartments = ['Online Department', Employee.administrationDept];
  List<String> get availableDepartments {
    final set = <String>{'Online Department', Employee.administrationDept, 'External Support Staff [Online]'};
    set.addAll(_registeredDepartments.map(Employee.normalizeDept));
    set.removeWhere((d) {
      final lower = d.trim().toLowerCase();
      return _deletedDepartments.contains(lower) || lower == 'offline department' || lower == 'offline';
    });
    return set.toList();
  }

  /// What each department does and who leads it (by lower-case name).
  final Map<String, DepartmentInfo> _departmentInfo = {};
  DepartmentInfo? departmentInfo(String name) => _departmentInfo[Employee.normalizeDept(name).trim().toLowerCase()];

  /// The CEO and HR can add departments.
  bool get canAddDepartments => _iAmCeo || currentEmployee.isCeo || isHr || currentEmployee.isHr;

  /// Adds a department with its details. Returns null when added, else why not.
  Future<String?> addDepartment({
    required String name,
    String description = '',
    String headEmpId = '',
  }) async {
    if (_isLoggedIn && !canAddDepartments) return 'Only the CEO or HR can add a department.';
    final clean = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (clean.length < 2) return 'Enter the department name.';
    final lower = clean.toLowerCase();
    if (lower == 'offline' || lower == 'offline department') return 'That name cannot be used.';
    if (availableDepartments.any((d) => d.trim().toLowerCase() == lower || Employee.normalizeDept(clean).toLowerCase() == d.toLowerCase())) {
      return '$clean already exists.';
    }
    final head = headEmpId.isEmpty ? null : _employees.firstWhereOrNull((e) => e.id == headEmpId);
    final me = currentEmployee;
    final info = DepartmentInfo(
      name: clean,
      description: description.trim(),
      headEmpId: head?.id ?? '',
      headName: head?.name ?? '',
      createdByEmpId: _activeEmpId.isNotEmpty ? _activeEmpId : me.id,
      createdByName: me.name,
      createdAt: DateTime.now(),
    );
    _deletedDepartments.remove(lower);
    if (!_registeredDepartments.contains(clean)) _registeredDepartments.add(clean);
    _departmentInfo[lower] = info;
    _notificationMessage = 'Department "$clean" added.';
    notifyListeners();
    try {
      await _firebaseEmployeeService.createDepartment(
        name: clean,
        requesterRole: (_iAmCeo || me.isCeo) ? 'ceo' : 'hr',
        details: info.toMap(),
      );
    } catch (e) {
      debugPrint('Error creating department in Firestore: $e');
    }
    return null;
  }

  Future<bool> createNewDepartment(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return false;
    if (availableDepartments.any((d) => d.toLowerCase() == clean.toLowerCase())) return true;
    final error = await addDepartment(name: clean);
    if (error != null) {
      _notificationMessage = error;
      notifyListeners();
      return false;
    }
    return true;
  }

  /// Completely deletes a department with executive workflow (Strictly CEO Privilege)
  /// If [deleteEmployees] is false, reallocates members to [reallocateToDept]
  /// Returns why the department was not deleted, or null when deleted.
  ///
  /// [alsoRemoveStaff]: the CEO chose to remove the people in it too (their
  /// staff records); without it a department with people is never removed.
  Future<String?> deleteDepartmentWithWorkflow({
    required String deptName,
    required bool deleteEmployees,
    String? reallocateToDept,
    bool alsoRemoveStaff = false,
  }) async {
    final cleanDept = deptName.trim();
    if (cleanDept.isEmpty) return 'Choose a department.';
    final lower = cleanDept.toLowerCase();
    if (alsoRemoveStaff && !canRemoveDepartment(cleanDept)) return 'Only the CEO removes this department.';

    // Checkpoint: never delete a department that still has staff in it.
    final members = _employees.where((e) => e.dept.trim().toLowerCase() == lower).toList();
    final moving =
        reallocateToDept != null &&
        reallocateToDept.trim().isNotEmpty &&
        reallocateToDept.trim().toLowerCase() != lower;
    if (members.isNotEmpty && !moving && !(alsoRemoveStaff && deleteEmployees)) {
      final msg =
          '"$cleanDept" still has ${members.length} staff '
          '(${members.take(3).map((e) => e.name).join(', ')}${members.length > 3 ? '…' : ''}). '
          'Move them to another department or relieve them first.';
      _notificationMessage = msg;
      notifyListeners();
      return msg;
    }

    _deletedDepartments.add(lower);
    _registeredDepartments.removeWhere((d) => d.trim().toLowerCase() == lower);
    _konarBooks.removeWhere((b) => b.department.trim().toLowerCase() == lower);

    if (deleteEmployees) {
      _employees.removeWhere((e) => e.dept.trim().toLowerCase() == lower);
    } else if (reallocateToDept != null && reallocateToDept.trim().isNotEmpty) {
      final target = reallocateToDept.trim();
      for (int i = 0; i < _employees.length; i++) {
        if (_employees[i].dept.trim().toLowerCase() == lower) {
          _employees[i] = _employees[i].copyWith(dept: target);
        }
      }
    }

    notifyListeners();

    try {
      await _firebaseEmployeeService.deleteDepartmentWithWorkflow(
        deptName: cleanDept,
        deleteEmployees: deleteEmployees,
        reallocateToDept: reallocateToDept,
        requesterRole: _activeRole,
      );
    } catch (e) {
      debugPrint('Error executing department deletion in Firestore: $e');
    }
    return null;
  }

  /// Whether [dept] was removed (it never comes back by itself).
  bool isDepartmentRemoved(String dept) => _deletedDepartments.contains(dept.trim().toLowerCase());

  /// The CEO can remove any department except Administration, the Online
  /// Department and outside support, which the app is built around.
  bool canRemoveDepartment(String dept) {
    if (!(_iAmCeo || currentEmployee.isCeo || _activeRole.toLowerCase() == 'ceo')) return false;
    final d = dept.trim().toLowerCase();
    if (d.isEmpty || Employee.isAdministrationDept(d) || isOnlineDept(dept)) return false;
    if (d.contains('external support') || d.contains('outside support')) return false;
    return availableDepartments.any((a) => a.trim().toLowerCase() == d);
  }

  // Real-time Workforce Chat Engine
  List<ChatMessage> _chatMessages = [];
  final Set<String> _notifiedChatMessageIds = {};
  bool _initialChatsStreamLoaded = false;

  // Live Official KONAR Books Engine
  List<KonarBookModel> _konarBooks = [KonarBookModel.defaultOnlineDepartment()];
  List<KonarBookModel> get konarBooks {
    final active = _konarBooks.where((b) => !_deletedDepartments.contains(b.department.trim().toLowerCase())).toList();
    final seenDepts = <String>{};
    final deduped = <KonarBookModel>[];
    for (final b in active) {
      final rawKey = b.department.trim().toLowerCase();
      final normKey = (rawKey.contains('online') || b.id.contains('online')) ? 'online department' : rawKey;
      if (!seenDepts.contains(normKey)) {
        seenDepts.add(normKey);
        deduped.add(b);
      }
    }
    return deduped;
  }

  /// A department of its own, outside the online team: leadership desks,
  /// the offline showroom, or any department created in the app.
  bool _isSeparateDepartment(String dept) {
    final d = dept.trim().toLowerCase();
    if (d.isEmpty || isOnlineDept(dept)) return false;
    if (Employee.isAdministrationDept(d) || d == 'offline' || d == 'offline department') return true;
    return _registeredDepartments.any((r) => r.trim().toLowerCase() == d);
  }

  // ---- Role-based scope: the CEO has every department; HR / Asst. HR only
  // the departments and perks the CEO grants in Roles & Access ----
  bool get _iAmCeo => isCeo || _activeRole.toLowerCase() == 'ceo';

  RolePermissions get myPermissions =>
      _iAmCeo ? RolePermissions.defaultForRole(roleType: 'ceo', roleCode: 'CEO') : currentEmployee.permissions;

  /// True when the signed-in person may manage [dept].
  bool canManageDepartment(String dept) {
    if (_iAmCeo || !_isLoggedIn) return true;
    final p = myPermissions;
    if (p.hasAllDepartments) return true;
    final target = Employee.normalizeDept(dept).toLowerCase();
    // A department they added themselves.
    final added = _departmentInfo[target];
    if (added != null && added.createdByEmpId.isNotEmpty && added.createdByEmpId == (_activeEmpId.isNotEmpty ? _activeEmpId : currentEmployee.id)) {
      return true;
    }
    final targetOnline = isOnlineDept(dept);
    return p.departmentAccess.any((d) {
      final a = Employee.normalizeDept(d).toLowerCase();
      return a == target || (targetOnline && isOnlineDept(d));
    });
  }

  /// True when the signed-in person may manage [e] (only the CEO manages the CEO).
  bool canManageEmployee(Employee e) {
    if (_iAmCeo) return true;
    if (e.isCeo) return false;
    if (isHr || _activeRole.toLowerCase() == 'hr') {
      return teamKeyOf(e) == 'online' ? canManageDepartment('Online Department') : canManageDepartment(e.dept);
    }
    if (isTeamLead && e.isExternalSupport) return true;
    return myTeamMembers.any((m) => m.id == e.id);
  }

  /// A team lead's team plus the outside support staff, whom every team
  /// lead can give tasks to and follow up on.
  List<Employee> get myTeamWithSupport {
    final team = myTeamMembers;
    if (!isTeamLead && !_iAmCeo) return team;
    final ids = team.map((e) => e.id).toSet();
    return [...team, ..._employees.where((e) => e.isExternalSupport && !ids.contains(e.id) && e.id != _activeEmpId)];
  }

  /// Everyone the signed-in person may manage.
  List<Employee> get employeesInMyScope {
    if (_iAmCeo) return List.of(_employees);
    if (isHr || _activeRole.toLowerCase() == 'hr') return _employees.where(canManageEmployee).toList();
    return myTeamMembers;
  }

  /// Departments the signed-in person may manage (hire into, view).
  List<String> get departmentsInMyScope => availableDepartments.where(canManageDepartment).toList();

  /// HR perk check: the CEO always passes.
  bool hasPerk(bool Function(RolePermissions p) perk) => _iAmCeo || perk(myPermissions);

  String? _perkRefusal(bool Function(RolePermissions p) perk, String what) =>
      hasPerk(perk) ? null : 'You do not have permission to $what. The CEO can grant it in Roles & Access.';

  // ---- Teams: one team lead per team, plus an optional Assistant TL ----
  static String teamKey(String dept) {
    if (isOnlineDept(dept)) return 'online';
    final slug = dept.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
    return slug.isEmpty ? 'online' : slug;
  }

  /// The team lead of [dept]'s team, if any.
  Employee? teamLeadOf(String dept, {String? exceptEmpId}) {
    final key = teamKey(dept);
    return _employees.firstWhereOrNull(
      (e) =>
          e.id != exceptEmpId &&
          !e.isCeo &&
          !e.isHr &&
          e.isTeamLead &&
          (key == 'online' ? (isOnlineDept(e.dept) || e.isOtm) : teamKey(e.dept) == key),
    );
  }

  /// Why [empId] cannot become team lead of [dept] (it already has one).
  String? teamLeadConflict({required String dept, String? exceptEmpId}) {
    final lead = teamLeadOf(dept, exceptEmpId: exceptEmpId);
    if (lead == null) return null;
    final teamName = isOnlineDept(dept) ? 'the Online team' : dept.trim();
    return '${lead.name} is already the team lead of $teamName. A team can have only one TL. '
        'Add this person as an employee; the TL can make them Assistant TL.';
  }

  final Map<String, Map<String, String>> _teamSettings = {};
  StreamSubscription? _teamSettingsSubscription;

  /// Which team a person belongs to (online sub-teams like Sales or Media
  /// belong to the online team).
  String teamKeyOf(Employee e) {
    if (e.isExternalSupport || isOnlineDept(e.dept) || !_isSeparateDepartment(e.dept)) return 'online';
    return teamKey(e.dept);
  }

  /// The Assistant TL chosen for [dept]'s team, if any (and still on it).
  Employee? assistantLeadOf(String dept) {
    final key = teamKey(dept);
    final id = _teamSettings[key]?['assistantLeadId'] ?? '';
    if (id.isEmpty) return null;
    final e = _employees.firstWhereOrNull((x) => x.id == id);
    if (e == null || teamKeyOf(e) != key) return null;
    return e;
  }

  bool isAssistantLead(String empId) {
    final e = _employees.firstWhereOrNull((x) => x.id == empId);
    if (e == null) return false;
    return assistantLeadOf(e.dept)?.id == empId || _teamSettings[teamKeyOf(e)]?['assistantLeadId'] == empId;
  }

  /// The signed-in team lead (or HR / CEO) picks the Assistant TL for the
  /// lead's team, or clears it with null. Returns why it failed, or null.
  Future<String?> setAssistantLead(String? empId) async {
    final me = currentEmployee;
    final isAdmin = isCeo || isHr || _activeRole == 'ceo' || _activeRole == 'hr';
    if (!me.isTeamLead && !isAdmin) return 'Only the team lead can choose an Assistant TL.';
    final dept = me.dept;
    final key = teamKey(dept);
    String name = '';
    if (empId != null) {
      final member = myTeamMembers.firstWhereOrNull((e) => e.id == empId);
      if (member == null) return 'Choose someone from your own team.';
      if (member.isExternalSupport) return 'Outside support is not MN Jewel Park staff and cannot be Assistant TL.';
      name = member.name;
    }
    final previous = _teamSettings[key]?['assistantLeadId'] ?? '';
    _teamSettings[key] = {'assistantLeadId': empId ?? '', 'assistantLeadName': name};
    notifyListeners();
    try {
      if (FirebaseEmployeeService.isFirebaseAvailable) {
        await _firebaseEmployeeService.saveAssistantLead(teamKey: key, empId: empId ?? '', name: name, setBy: me.name);
      }
    } catch (e) {
      debugPrint('Save assistant lead note: $e');
      return 'Could not save. Check the internet and try again.';
    }
    if (empId != null && empId != previous) {
      _postTargetedNotice(
        id: 'NOTIF-ATL-$key-${DateTime.now().millisecondsSinceEpoch}',
        title: 'You are now Assistant TL',
        body: '${me.name} chose you as Assistant Team Lead of the team.',
        targets: {empId},
      );
    }
    return null;
  }

  /// True for the online team's departments (they all share one book).
  /// A department that is really named online / operations (an empty one
  /// is not), for deciding whether to show the online tools.
  static bool isNamedOnlineDept(String dept) {
    final d = dept.trim().toLowerCase();
    return d.contains('online') || d.contains('operation');
  }

  /// Score Card and Media Review: the CEO, the Online Department and the
  /// outside support staff only.
  bool get canSeeOnlineReviews {
    final me = currentEmployee;
    if (isCeo || me.isCeo || me.isExternalSupport) return true;
    // The online team's own roles, and anyone who also works in the Online
    // Department.
    if (const {'OTM', 'OSH', 'OS1', 'OS2', 'VPE'}.contains(workflowRoleOf(me))) return true;
    return me.allDepts.any(isNamedOnlineDept);
  }

  /// The Meta Analysis page: the CEO and the OTM only (the same people as
  /// meta_analysis in firestore.rules).
  bool get canSeeMetaAnalysis => isCeo || (_isLoggedIn && workflowRoleOf(currentEmployee) == 'OTM');

  static bool isOnlineDept(String dept) {
    final d = dept.trim().toLowerCase();
    return d.isEmpty || d == 'none' || d.contains('online') || d.contains('operation');
  }

  /// The Konar Book for [dept], or null when that department has none yet.
  KonarBookModel? konarBookForDept(String dept) {
    if (isOnlineDept(dept)) return onlineDeptKonarBook;
    final d = dept.trim().toLowerCase();
    return konarBooks.firstWhereOrNull((b) => b.department.trim().toLowerCase() == d);
  }

  /// CEO or that department's team lead may start a department's book.
  bool canCreateKonarBookFor(String dept) {
    if (isCeo || _activeRole.toLowerCase() == 'ceo') return true;
    final me = currentEmployee;
    return me.isTeamLead && me.dept.trim().toLowerCase() == dept.trim().toLowerCase();
  }

  /// Starts an empty Konar Book for [dept]; staff of that department are
  /// notified (see [updateKonarBook]). Returns the new book.
  Future<KonarBookModel> createKonarBookForDepartment({
    required String dept,
    String? title,
    String? description,
  }) async {
    final me = currentEmployee;
    final slug = dept.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
    final code = dept
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty && w != '&')
        .map((w) => w[0].toUpperCase())
        .join();
    final book = KonarBookModel(
      id: slug.isEmpty ? 'department_${DateTime.now().millisecondsSinceEpoch}' : slug,
      department: dept.trim(),
      departmentCode: code.isEmpty ? 'DEPT' : code,
      title: (title ?? '').trim().isNotEmpty ? title!.trim() : '${dept.trim()} KONAR Book',
      description: (description ?? '').trim().isNotEmpty
          ? description!.trim()
          : 'Official handbook and SOPs for ${dept.trim()}.',
      version: 'v1.0',
      lastUpdated: DateTime.now(),
      updatedByName: me.name,
      updatedByRole: me.role,
      updatedByEmpId: me.id,
      sections: const [],
      attachmentFileName: '${slug}_KONAR_Book.pdf',
    );
    await updateKonarBook(book, updaterName: me.name, updaterRole: me.role, updaterEmpId: me.id);
    return book;
  }

  KonarBookModel get onlineDeptKonarBook => _konarBooks.firstWhere(
    (b) => b.id == 'online_department',
    orElse: () => KonarBookModel.defaultOnlineDepartment(),
  );

  /// Toggle KONAR book visibility for department staff (CEO only)
  Future<void> toggleKonarBookVisibility(String bookId, bool isVisible) async {
    final idx = _konarBooks.indexWhere((b) => b.id == bookId);
    if (idx != -1) {
      _konarBooks[idx] = _konarBooks[idx].copyWith(isVisible: isVisible);
      notifyListeners();
    }
    try {
      await _firebaseEmployeeService.toggleKonarBookVisibility(
        bookId: bookId,
        isVisible: isVisible,
        requesterRole: _activeRole,
      );
    } catch (e) {
      debugPrint('Error toggling KONAR book visibility: $e');
    }
  }

  /// Delete KONAR book by ID (CEO only)
  Future<void> deleteKonarBook(String bookId) async {
    _konarBooks.removeWhere((b) => b.id == bookId);
    notifyListeners();
    try {
      await _firebaseEmployeeService.deleteKonarBook(bookId: bookId, requesterRole: _activeRole);
    } catch (e) {
      debugPrint('Error deleting KONAR book: $e');
    }
  }

  // ==========================================
  // Creative Media & DAM Approval Pipeline Engine (VPE, Ass.VPE, CC, OTM, CEO)
  // ==========================================
  final List<CreativeMediaAsset> _mediaAssets = [];
  List<CreativeMediaAsset> get mediaAssets => List.unmodifiable(_mediaAssets);

  int get pendingMediaApprovalsCount => _mediaAssets.where((a) => a.isPendingReview).length;

  int get approvedMediaCount => _mediaAssets.where((a) => a.isApprovedByCeo || a.isPublished).length;

  /// Submit a newly produced or edited media asset for executive CEO review
  Future<void> submitCreativeMediaAsset({
    required String title,
    required String description,
    required String category,
    required String collectionTag,
    required String driveUrl,
    required String captionDraft,
    required List<String> targetChannels,
    String? previewThumbnail,
  }) async {
    final now = DateTime.now();
    final newAsset = CreativeMediaAsset(
      id: 'asset_${DateTime.now().millisecondsSinceEpoch}',
      title: title.trim(),
      description: description.trim(),
      category: category.trim(),
      collectionTag: collectionTag.trim(),
      driveUrl: driveUrl.trim(),
      previewThumbnail: previewThumbnail,
      creatorId: _activeEmpId,
      creatorName: currentEmployee.name,
      creatorRole: currentEmployee.roleCode.isNotEmpty ? currentEmployee.roleCode : currentEmployee.straightCutRole,
      targetChannels: targetChannels.isNotEmpty ? targetChannels : ['Instagram'],
      status: 'pending_review',
      createdAt: now,
      updatedAt: now,
      captionDraft: captionDraft.trim(),
      comments: [
        MediaReviewComment(
          id: 'c_${DateTime.now().millisecondsSinceEpoch}',
          authorId: _activeEmpId,
          authorName: currentEmployee.name,
          authorRole: currentEmployee.roleCode.isNotEmpty ? currentEmployee.roleCode : currentEmployee.straightCutRole,
          comment: 'New draft uploaded and submitted for executive CEO review.',
          timestamp: now,
        ),
      ],
    );

    _mediaAssets.insert(0, newAsset);
    _saveMedia(newAsset);
    notifyListeners();
  }

  /// CEO/Team Lead action: Review a media asset (Approve, Request Changes, or Mark Published)
  Future<void> reviewCreativeMediaAsset({
    required String assetId,
    required String newStatus,
    required String feedbackNote,
  }) async {
    final idx = _mediaAssets.indexWhere((a) => a.id == assetId);
    if (idx == -1) return;

    final now = DateTime.now();
    final isCeoAction = isCeo;
    final updatedComments = List<MediaReviewComment>.from(_mediaAssets[idx].comments);

    if (feedbackNote.trim().isNotEmpty) {
      updatedComments.add(
        MediaReviewComment(
          id: 'c_${DateTime.now().millisecondsSinceEpoch}',
          authorId: _activeEmpId,
          authorName: currentEmployee.name,
          authorRole: isCeoAction ? 'CEO' : (isTeamLead ? 'OTM' : currentEmployee.roleCode),
          comment: feedbackNote.trim(),
          timestamp: now,
          isExecutiveNote: isCeoAction || newStatus == 'approved_by_ceo' || newStatus == 'revisions_requested',
        ),
      );
    }

    _mediaAssets[idx] = _mediaAssets[idx].copyWith(status: newStatus, updatedAt: now, comments: updatedComments);
    _saveMedia(_mediaAssets[idx]);
    notifyListeners();
  }

  /// Add a collaborative review comment to a media asset
  Future<void> addMediaAssetComment({required String assetId, required String comment}) async {
    final idx = _mediaAssets.indexWhere((a) => a.id == assetId);
    if (idx == -1 || comment.trim().isEmpty) return;

    final now = DateTime.now();
    final updatedComments = List<MediaReviewComment>.from(_mediaAssets[idx].comments)
      ..add(
        MediaReviewComment(
          id: 'c_${DateTime.now().millisecondsSinceEpoch}',
          authorId: _activeEmpId,
          authorName: currentEmployee.name,
          authorRole: isCeo ? 'CEO' : (isTeamLead ? 'OTM' : currentEmployee.roleCode),
          comment: comment.trim(),
          timestamp: now,
          isExecutiveNote: isCeo,
        ),
      );

    _mediaAssets[idx] = _mediaAssets[idx].copyWith(updatedAt: now, comments: updatedComments);
    _saveMedia(_mediaAssets[idx]);
    notifyListeners();
  }

  /// Mark an approved asset as officially published on live social channels
  /// An asset already approved (a connected to-do with the CEO's approval
  /// finished its Asset Master step): goes straight into the library as
  /// approved. Once per id.
  void addApprovedMediaAsset({
    required String id,
    required String title,
    required String category,
    String description = '',
  }) {
    if (_mediaAssets.any((a) => a.id == id)) return;
    final now = DateTime.now();
    final a = CreativeMediaAsset(
      id: id,
      title: title,
      description: description,
      category: category,
      collectionTag: 'Daily Wear',
      driveUrl: '',
      creatorId: currentEmployee.id,
      creatorName: currentEmployee.name,
      creatorRole: currentEmployee.roleCode,
      targetChannels: const ['Instagram', 'WhatsApp', 'Website'],
      status: 'approved_by_ceo',
      createdAt: now,
      updatedAt: now,
    );
    _mediaAssets.insert(0, a);
    _saveMedia(a);
    notifyListeners();
  }

  Future<void> markMediaAssetPublished({required String assetId, required String publishedUrl}) async {
    final idx = _mediaAssets.indexWhere((a) => a.id == assetId);
    if (idx == -1) return;

    final now = DateTime.now();
    final updatedComments = List<MediaReviewComment>.from(_mediaAssets[idx].comments)
      ..add(
        MediaReviewComment(
          id: 'c_${DateTime.now().millisecondsSinceEpoch}',
          authorId: _activeEmpId,
          authorName: currentEmployee.name,
          authorRole: isCeo ? 'CEO' : currentEmployee.roleCode,
          comment: 'Post is officially LIVE on social channels: $publishedUrl',
          timestamp: now,
          isExecutiveNote: isCeo,
        ),
      );

    _mediaAssets[idx] = _mediaAssets[idx].copyWith(
      status: 'published',
      publishedUrl: publishedUrl.trim(),
      updatedAt: now,
      comments: updatedComments,
    );
    _saveMedia(_mediaAssets[idx]);
    notifyListeners();
  }

  /// Delete a media asset
  Future<void> deleteCreativeMediaAsset(String assetId) async {
    _mediaAssets.removeWhere((a) => a.id == assetId);
    _firebaseEmployeeService.deleteDoc('media_assets', assetId, what: 'media review');
    notifyListeners();
  }

  // Online Orders Workflow Engine (OS1 & OS2 Handler)
  List<OnlineOrderModel> _onlineOrders = [];
  List<OnlineOrderModel> get onlineOrders => _onlineOrders;

  /// Who handles new orders of [brand]: the person holding the brand's sales
  /// role (MN Jewel Park: OS1, Vadivam: OS2), whoever that is now.
  Employee? orderHandlerFor(String brand) {
    final role = brand == 'Vadivam' ? 'OS2' : 'OS1';
    return _employees.firstWhereOrNull((e) => workflowRoleOf(e) == role);
  }

  List<OnlineOrderModel> get os1Orders => _onlineOrders.where((o) => o.brand != 'Vadivam').toList();
  List<OnlineOrderModel> get os2Orders => _onlineOrders.where((o) => o.brand == 'Vadivam').toList();
  List<OnlineOrderModel> get overdueOnlineOrders => _onlineOrders.where((o) => o.hasAnyOverdueStage).toList();

  // Absentee Tracking & Team Lead Shift Continuity (Synchronized with Live Biometric/Attendance punches)
  final Set<String> _absentEmployeeIds = {};
  final Set<String> _manuallyPresentEmployeeIds = {};

  Set<String> get absentEmployeeIds =>
      _employees.where((e) => e.hasAttendanceAndGrooming && isEmployeeAbsent(e.id)).map((e) => e.id).toSet();

  bool isEmployeeAbsent(String empId) {
    if (empId.isEmpty) return false;
    final emp = _employees.firstWhereOrNull((e) => e.id == empId || e.empNo == empId);
    if (emp == null) return false; // Fixed B-09: Unknown IDs never fall back to currentEmployee
    if (!emp.hasAttendanceAndGrooming) {
      return false; // CEO and OTM Praveenkumar are exempt from attendance
    }
    if (_manuallyPresentEmployeeIds.contains(emp.id) || _manuallyPresentEmployeeIds.contains(emp.empNo)) {
      return false;
    }
    if (_absentEmployeeIds.contains(emp.id) || _absentEmployeeIds.contains(emp.empNo)) {
      return true;
    }

    // 1. Check official HR Google Sheets Master Ledger
    final sheet = hrAttendanceSheet;
    if (sheet != null) {
      final row = sheet.findForEmployee(name: emp.name, empNo: emp.empNo);
      if (row != null) {
        final now = DateTime.now();
        final isTuesday = now.weekday == DateTime.tuesday;
        // Check today's record in current month (none if the sheet is an older month)
        final todayRec = sheet.recordOn(row, now);
        if (todayRec != null && todayRec.type != HrAttendanceDayType.pendingUpdate) {
          if (todayRec.type == HrAttendanceDayType.holiday && isTuesday) {
            return false;
          }
          final isLeaveOrAbsent =
              todayRec.type == HrAttendanceDayType.leaveCl || todayRec.type == HrAttendanceDayType.leaveLop;
          return isLeaveOrAbsent;
        }

        // Today is not in the sheet yet: not absent, just not updated.
        // Active staff recorded on Google Sheets are on-duty by default
        return false;
      }
    }

    // Active corporate staff are on-duty unless marked absent in ledger or manually toggled in _absentEmployeeIds
    return false;
  }

  /// Today's attendance for one person, in the words the team pages use.
  /// People without attendance (CEO, team leads, outside support) are
  /// [TodayAttendance.notTracked]; a day HR has not filled in yet is
  /// [TodayAttendance.yetToUpdate], never "present".
  TodayAttendance todayAttendanceOf(String empId) => todayAttendanceFor([empId])[empId] ?? TodayAttendance.notTracked;

  Map<String, TodayAttendance> todayAttendanceFor(Iterable<String> empIds) {
    final ids = empIds.toSet();
    final summaries = {
      for (final s in allEmployeesTodayAttendance)
        if (ids.contains(s.employeeId)) s.employeeId: s,
    };
    final result = <String, TodayAttendance>{};
    for (final id in ids) {
      final emp = _employees.firstWhereOrNull((e) => e.id == id || e.empNo == id);
      if (emp == null || !emp.hasAttendanceAndGrooming) {
        result[id] = TodayAttendance.notTracked;
        continue;
      }
      final summary = summaries[emp.id];
      if (isEmployeeAbsent(emp.id) || summary?.status == DailyAttendanceStatus.absent) {
        result[id] = TodayAttendance.absent;
      } else if (summary == null || summary.status == DailyAttendanceStatus.yetToUpdate) {
        result[id] = TodayAttendance.yetToUpdate;
      } else if (summary.status == DailyAttendanceStatus.weekOff) {
        result[id] = TodayAttendance.weekOff;
      } else {
        result[id] = TodayAttendance.present;
      }
    }
    return result;
  }

  /// Present / absent / not-updated counts for a group of people.
  AttendanceTally tallyTodayAttendance(Iterable<Employee> people) {
    final map = todayAttendanceFor(people.map((e) => e.id));
    int count(TodayAttendance t) => map.values.where((v) => v == t).length;
    return AttendanceTally(
      present: count(TodayAttendance.present),
      absent: count(TodayAttendance.absent),
      yetToUpdate: count(TodayAttendance.yetToUpdate),
      weekOff: count(TodayAttendance.weekOff),
      notTracked: count(TodayAttendance.notTracked),
    );
  }

  /// Returns true if employee is logged in / clocked in and currently on duty (has not marked shift over)
  bool isEmployeeActiveOnDuty(String empId) {
    if (_absentEmployeeIds.contains(empId)) return false;
    if (_manuallyPresentEmployeeIds.contains(empId)) return true;
    final summaries = allEmployeesTodayAttendance;
    final sIdx = summaries.indexWhere((s) => s.employeeId == empId);
    if (sIdx != -1) {
      final summary = summaries[sIdx];
      return summary.isCurrentlyOnDuty;
    }
    return false;
  }

  void toggleEmployeeAbsentStatus(String empId, {bool? isAbsent, String? reason}) {
    final currentAbsent = isEmployeeAbsent(empId);
    final willBeAbsent = isAbsent ?? !currentAbsent;
    if (willBeAbsent) {
      _absentEmployeeIds.add(empId);
      _manuallyPresentEmployeeIds.remove(empId);
      final emp = _employees.firstWhere((e) => e.id == empId, orElse: () => _employees.first);
      final pendingCount = _tasks.where((t) => t.empId == empId && t.status == 'pending').length;
      _notificationMessage =
          '⚠️ ABSENT ALERT: ${emp.name} is marked Absent today. $pendingCount standard SOP tasks require reallocation or postponement.';
    } else {
      _manuallyPresentEmployeeIds.add(empId);
      _absentEmployeeIds.remove(empId);
      _notificationMessage = null;
    }
    // Shared for today, so every phone (and the 9 PM report) agrees.
    _firebaseEmployeeService.saveDoc(
      'attendance_overrides',
      TaskItem.dayKey(DateTime.now()),
      {
        'marks': {
          empId: {
            'state': willBeAbsent ? 'absent' : 'present',
            'by': currentEmployee.name,
            if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
            'at': DateTime.now().toIso8601String(),
          },
        },
      },
      merge: true,
      what: 'attendance mark',
    );
    notifyListeners();
  }

  void toggleEmployeeAbsent(String empId) => toggleEmployeeAbsentStatus(empId);

  List<Employee> get absentEmployees => _employees.where((e) => isEmployeeAbsent(e.id)).toList();

  List<TaskItem> get absentEmployeesTasks {
    final absIds = absentEmployees.map((e) => e.id).toSet();
    return _tasks.where((t) => absIds.contains(t.empId) && t.status == 'pending').toList();
  }

  EcosystemProvider() {
    _initData();
    _loadLocalPersonalNotesAndDismissed();
    _loadLocalChats();
    FirebaseEmployeeService.onWriteError = _onWriteError;
    _initFirebaseSync();
    _watchAuthState();
    _startAuthRecovery();
    checkAndDispatchCelebrations();
    _startMidnightCelebrationTimer();
  }

  StreamSubscription<User?>? _authStateSubscription;
  String? _syncedForUid;

  /// Firestore rules require a signed-in user, and a snapshot listener that is
  /// rejected with permission-denied never recovers. So the live streams are
  /// (re)started whenever the Firebase Auth user changes.
  void _watchAuthState() {
    if (!FirebaseEmployeeService.isFirebaseAvailable) return;
    try {
      _authStateSubscription = FirebaseAuth.instance.authStateChanges().listen((user) {
        final uid = user?.uid;
        super.notifyListeners();
        if (uid == _syncedForUid) return;
        _syncedForUid = uid;
        _cancelFirebaseStreams();
        if (uid != null) {
          _initialCompanyNotifsLoaded = false;
          _initFirebaseSync();
          _chatSubscribedFor = null;
          _resubscribeChats();
        }
      });
    } catch (e) {
      debugPrint('Auth state watch note: $e');
    }
  }

  Timer? _authRecoveryTimer;

  /// Signed in on this phone but not with Firebase (e.g. the phone was offline
  /// at start-up): keep trying the stored login in the background, so the
  /// live data comes back on its own as soon as it can.
  void _startAuthRecovery() {
    if (!FirebaseEmployeeService.isFirebaseAvailable) return;
    _authRecoveryTimer?.cancel();
    _authRecoveryTimer = Timer.periodic(const Duration(seconds: 60), (_) async {
      if (!_isLoggedIn) return;
      checkOverdueBlockers();
      checkOverdueWorkflows();
      // A new day while the app stays open: follow today's ticks and reset
      // the daily to-dos, as a fresh start would.
      if (_ticksDay != null && _ticksDay != _today()) {
        _subscribeTicks();
        if (_sharedDay != null && _sharedDay != _today()) _subscribeSharedRecords();
        checkAndResetDailySops();
        notifyListeners();
      }
      try {
        if (FirebaseAuth.instance.currentUser != null) return;
        await SessionStore.silentSignIn();
      } catch (_) {}
    });
  }

  void _cancelFirebaseStreams() {
    _employeeSubscription?.cancel();
    _departmentsSubscription?.cancel();
    _departmentDocsSubscription?.cancel();
    _deletedDepartmentsSubscription?.cancel();
    _teamSettingsSubscription?.cancel();
    _socialCausesSubscription?.cancel();
    _notificationsSubscription?.cancel();
    _personalTodosSubscription?.cancel();
    _ticksSubscription?.cancel();
    _ticksSubscription = null;
    _workflowsSubscription?.cancel();
    _workflowsSubscription = null;
    konar.cancel();
    purchase.cancel();
    reminders.cancel();
    for (final sub in _sharedSubs) {
      sub.cancel();
    }
    _sharedSubs.clear();
    _onlineOrdersSubscription?.cancel();
    _konarBooksSubscription?.cancel();
    _chatMessagesSubscription?.cancel();
    _chatMessagesSubscription = null;
    _cancelGroupStreams();
    _firebaseSyncActive = false;
  }

  String? _chatSubscribedFor;

  /// (Re)subscribe to the chat stream for the active user only. Private DMs
  /// between other staff are never downloaded to this device.
  void _resubscribeChats() {
    if (_chatSubscribedFor == _activeEmpId && _chatMessagesSubscription != null) {
      return;
    }
    _chatMessagesSubscription?.cancel();
    _chatMessagesSubscription = null;
    _cancelGroupStreams();
    _chatSubscribedFor = _activeEmpId;
    _initialChatsStreamLoaded = false;
    _mainChats = null;
    if (_activeEmpId.isEmpty) return;
    try {
      _chatMessagesSubscription = _firebaseEmployeeService
          .streamChatMessages(_activeEmpId)
          .listen(
            (msgs) {
              _mainChats = msgs;
              _mergeRemoteChats();
            },
            onError: (err) {
              debugPrint('Firestore chat stream note: $err');
            },
          );
    } catch (e) {
      debugPrint('Firestore chat stream error: $e');
    }
    _subscribeGroups();
  }

  void _onRemoteChats(List<ChatMessage> remoteMsgs) {
    final filteredRemote = remoteMsgs
        .where(
          (m) =>
              !m.id.startsWith('SEED-MSG') && !m.text.contains('Online Department is active') && !isStaffMovementLine(m),
        )
        .toList();
    final remoteIds = filteredRemote.map((m) => m.id).toSet();
    // Keep unsynced local messages, but only ones this user is part of.
    final localOnly = _chatMessages
        .where(
          (m) =>
              !remoteIds.contains(m.id) &&
              (!m.isInMadeGroup || !_groupsLoaded || isInChatGroup(m.receiverId)) &&
              (m.isGroupChat || m.isSentBy(_activeEmpId) || m.receiverId.toLowerCase() == _activeEmpId.toLowerCase()) &&
              !m.id.startsWith('SEED-MSG') &&
              !m.text.contains('Online Department is active') &&
              !isStaffMovementLine(m),
        )
        .toList();
    final merged = [...filteredRemote, ...localOnly];
    merged.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    _chatMessages = merged;

    // Push notifications for incoming chat messages like WhatsApp outside the app
    if (!_initialChatsStreamLoaded) {
      for (final m in filteredRemote) {
        _notifiedChatMessageIds.add(m.id);
      }
      _initialChatsStreamLoaded = true;
    } else {
      var newReports = 0;
      for (final m in filteredRemote) {
        if (!_notifiedChatMessageIds.contains(m.id)) {
          _notifiedChatMessageIds.add(m.id);
          // The 9 PM reports come as a batch: count them, alert once below.
          if (m.isDailyReport) {
            if (_reportShown(m)) newReports++;
            continue;
          }
          final isForMe = m.isGroupChat || m.receiverId.toLowerCase() == _activeEmpId.toLowerCase();
          final convoId = m.isGroupChat ? m.receiverId : m.senderId;
          if (m.senderId.toLowerCase() != _activeEmpId.toLowerCase() &&
              isForMe &&
              !isChatMuted(convoId) &&
              !PushNotificationService.serverPushCovers) {
            final payload = m.isDailyReport
                ? 'chat:DAILY_REPORTS|$dailyReportsGroupName|Automatic 9 PM reports|true'
                : m.isAllHands
                ? 'chat:ALL_HANDS|MN All-Hands Workforce|All Employees|true'
                : m.isInMadeGroup
                ? 'chat:${m.receiverId}|${chatGroup(m.receiverId)?.name ?? 'Group'}|Group|true'
                : 'chat:${m.senderId}|${m.senderName}|${m.senderRole}|false';
            PushNotificationService()
                .showChatNotification(
                  id: m.id,
                  senderName: m.senderName,
                  message: m.text,
                  isGroup: m.isGroupChat,
                  groupName: chatGroup(m.receiverId)?.name,
                  payload: payload,
                )
                .catchError((err) {
                  debugPrint('Push notification incoming chat stream error: $err');
                });
          }
        }
      }
      if (newReports > 0 && !isChatMuted(ChatMessage.dailyReportsId) && !PushNotificationService.serverPushCovers) {
        PushNotificationService()
            .showChatNotification(
              id: 'DR-BATCH-${TaskItem.dayKey(DateTime.now())}',
              senderName: dailyReportsGroupName,
              message: newReports == 1 ? "1 new to-do report is in." : "$newReports to-do reports are in.",
              isGroup: true,
              payload: 'chat:DAILY_REPORTS|$dailyReportsGroupName|Automatic 9 PM reports|true',
            )
            .catchError((err) => debugPrint('Report batch alert note: $err'));
      }
    }

    notifyListeners();
  }

  void _initFirebaseSync() {
    _loadOfflineCacheAndFlushPending();
    if (!FirebaseEmployeeService.isFirebaseAvailable) return;
    // Wait for a signed-in user; _watchAuthState() starts the streams then.
    try {
      if (FirebaseAuth.instance.currentUser == null) return;
    } catch (_) {
      return;
    }
    if (_firebaseSyncActive) return;
    _firebaseSyncActive = true;

    try {
      _employeeSubscription = _firebaseEmployeeService.streamEmployees().listen(
        (remoteEmployees) {
          if (remoteEmployees.isNotEmpty) {
            _remoteEmployeesLoaded = true;
            final Map<String, Employee> deduplicated = {};

            for (final remote in remoteEmployees) {
              deduplicated[remote.id] = remote;

              // Extract workforce punches across all devices
              if (remote.fourPillars != null && remote.fourPillars!['attendance'] is List) {
                final list = remote.fourPillars!['attendance'] as List;
                for (final pMap in list) {
                  try {
                    final punch = AttendancePunchRecord.fromJson(Map<String, dynamic>.from(pMap as Map));
                    final pIdx = _attendancePunches.indexWhere((p) => p.id == punch.id);
                    if (pIdx == -1) {
                      _attendancePunches.add(punch);
                    } else {
                      _attendancePunches[pIdx] = punch;
                    }
                  } catch (_) {}
                }
              }
            }

            _employees = deduplicated.values.toList();
            notifyListeners();
          }
        },
        onError: (err) {
          debugPrint('Firestore employee stream error: $err');
        },
      );
    } catch (e) {
      debugPrint('Firestore employee stream setup error: $e');
    }

    try {
      _teamSettingsSubscription = _firebaseEmployeeService.streamTeamSettings().listen((settings) {
        _teamSettings
          ..clear()
          ..addAll(settings);
        notifyListeners();
      }, onError: (_) {});
    } catch (_) {}

    try {
      _deletedDepartmentsSubscription = _firebaseEmployeeService.streamDeletedDepartments().listen((deleted) {
        _deletedDepartments.addAll(deleted);
        _registeredDepartments.removeWhere((d) => _deletedDepartments.contains(d.trim().toLowerCase()));
        notifyListeners();
      }, onError: (_) {});
    } catch (_) {}

    try {
      _departmentDocsSubscription?.cancel();
      _departmentDocsSubscription = _firebaseEmployeeService.streamDepartmentDocs().listen((docs) {
        for (final m in docs) {
          final info = DepartmentInfo.fromMap(m);
          if (info.name.isEmpty) continue;
          _departmentInfo[Employee.normalizeDept(info.name).toLowerCase()] = info;
        }
        notifyListeners();
      }, onError: (_) {});
      _departmentsSubscription = _firebaseEmployeeService.streamDepartmentNames().listen(
        (remoteDepts) {
          for (final d in remoteDepts) {
            final lower = d.trim().toLowerCase();
            final name = Employee.normalizeDept(d);
            if (lower != 'offline department' && lower != 'offline') {
              if (!_registeredDepartments.contains(name) && !_deletedDepartments.contains(name.toLowerCase())) {
                _registeredDepartments.add(name);
              }
            }
          }
          notifyListeners();
        },
        onError: (err) {
          debugPrint('Firestore departments sync listener note: $err');
        },
      );
    } catch (e) {
      debugPrint('Firestore departments stream error: $e');
    }

    try {
      _socialCausesSubscription = _firebaseEmployeeService.streamSocialCauses().listen(
        (remoteCauses) {
          _socialCauses = remoteCauses;
          notifyListeners();
        },
        onError: (err) {
          debugPrint('Firestore social services sync listener note: $err');
        },
      );
    } catch (e) {
      debugPrint('Firestore social services stream error: $e');
    }

    try {
      _notificationsSubscription = _firebaseEmployeeService.streamCompanyNotifications().listen(
        (remoteNotifs) async {
          _syncAndPushIncomingNotifications(remoteNotifs);
          // Preserve any local dismissed mappings across syncs
          try {
            final prefs = await SharedPreferences.getInstance();
            final dismissedRaw = prefs.getString(_dismissedNotifsStorageKey);
            Map<String, dynamic>? dismissedMap;
            if (dismissedRaw != null && dismissedRaw.isNotEmpty) {
              dismissedMap = jsonDecode(dismissedRaw) as Map<String, dynamic>?;
            }
            final validRemote = remoteNotifs.where((n) => n.isValid).toList();
            final remoteIds = validRemote.map((n) => n.id).toSet();
            final localOnly = _companyNotifications.where((n) => n.isValid && !remoteIds.contains(n.id)).toList();
            final combined = [...validRemote, ...localOnly];
            combined.sort((a, b) => b.timestamp.compareTo(a.timestamp));

            _companyNotifications = combined.map((n) {
              if (dismissedMap != null && dismissedMap.containsKey(n.id)) {
                final localDismissed = List<String>.from(dismissedMap[n.id] as List? ?? []);
                final merged = {...n.dismissedByStaffIds, ...localDismissed}.toList();
                return n.copyWith(dismissedByStaffIds: merged);
              }
              return n;
            }).toList();
          } catch (_) {
            final validRemote = remoteNotifs.where((n) => n.isValid).toList();
            final remoteIds = validRemote.map((n) => n.id).toSet();
            final localOnly = _companyNotifications.where((n) => n.isValid && !remoteIds.contains(n.id)).toList();
            _companyNotifications = [...validRemote, ...localOnly];
            _companyNotifications.sort((a, b) => b.timestamp.compareTo(a.timestamp));
          }

          // Dispatch instant push notifications for new incoming company announcements & notices
          _syncAndPushIncomingNotifications(remoteNotifs.where((n) => n.isValid).toList());

          notifyListeners();
        },
        onError: (err) {
          debugPrint('Firestore notifications sync listener note: $err');
        },
      );
    } catch (e) {
      debugPrint('Firestore notifications stream error: $e');
    }

    _subscribeTicks();
    _subscribeSharedRecords();
    try {
      _workflowsSubscription = _firebaseEmployeeService.streamWorkflows().listen((snap) {
        final (list, fromCache) = snap;
        _workflows = list..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        _workflowsLive = !fromCache;
        checkOverdueWorkflows();
        syncWorkflowAlarms();
        notifyListeners();
      }, onError: (e) => debugPrint('Workflows stream note: $e'));
    } catch (e) {
      debugPrint('Workflows stream error: $e');
    }
    try {
      _personalTodosSubscription = _firebaseEmployeeService.streamPersonalTodos().listen(
        _onRemoteTodos,
        onError: (err) {
          debugPrint('Firestore personal todos stream note: $err');
        },
      );
    } catch (e) {
      debugPrint('Firestore personal todos stream error: $e');
    }

    try {
      _onlineOrdersSubscription = _firebaseEmployeeService.streamOnlineOrders().listen(
        (remoteOrders) {
          _onlineOrders = remoteOrders;
          _ensureMyOrderTodos();
          checkAndEscalateOverdueOrders();
          notifyListeners();
        },
        onError: (err) {
          debugPrint('Firestore online orders stream note: $err');
        },
      );
    } catch (e) {
      debugPrint('Firestore online orders stream error: $e');
    }

    // Chat stream is subscribed per signed-in user in _resubscribeChats(),
    // so each device only downloads All-Hands messages and its own DMs.
    _resubscribeChats();

    try {
      _konarBooksSubscription = _firebaseEmployeeService.streamKonarBooks().listen(
        (remoteBooks) {
          if (remoteBooks.isNotEmpty) {
            final cleanBooks = <KonarBookModel>[];
            final seenDepts = <String>{};
            // Only the CEO / HR phone tidies the stored books; everyone
            // else just shows a clean list (staff may not write books).
            final canTidy = currentEmployee.isCeo || currentEmployee.isHr;
            for (final b in remoteBooks) {
              final isOnline =
                  b.id == 'online_department' ||
                  b.id == 'online_dept' ||
                  b.department.trim().toLowerCase().contains('online');
              final normDeptKey = isOnline ? 'online department' : b.department.trim().toLowerCase();

              if (seenDepts.contains(normDeptKey)) {
                // Clean up redundant / duplicate book entry in Firestore
                if (canTidy && b.id != 'online_department' && !b.hasPdfAttachment) {
                  _firebaseEmployeeService.deleteKonarBook(
                    bookId: b.id,
                    requesterRole: currentEmployee.isCeo ? 'ceo' : 'hr',
                  );
                }
                continue;
              }
              seenDepts.add(normDeptKey);

              if (isOnline) {
                // Only an empty / broken Online book is replaced with the
                // built-in one; an edited book or one with an uploaded
                // PDF is never overwritten.
                final broken = b.sections.isEmpty && !b.hasPdfAttachment;
                if (broken) {
                  final fixed = KonarBookModel.defaultOnlineDepartment();
                  cleanBooks.add(fixed);
                  if (canTidy) _firebaseEmployeeService.saveKonarBook(fixed);
                  continue;
                }
              }
              cleanBooks.add(b);
            }
            _konarBooks = cleanBooks.isNotEmpty ? cleanBooks : [KonarBookModel.defaultOnlineDepartment()];
            notifyListeners();
          }
        },
        onError: (err) {
          debugPrint('Firestore KONAR Books stream note: $err');
        },
      );
    } catch (e) {
      debugPrint('Firestore KONAR Books stream error: $e');
    }
  }

  Future<void> _loadOfflineCacheAndFlushPending() async {
    try {
      final cached = await OfflineSyncService.loadCachedPunches();
      if (cached.isNotEmpty) {
        for (final p in cached) {
          if (!_attendancePunches.any((e) => e.id == p.id)) {
            _attendancePunches.add(p);
          }
        }
        notifyListeners();
      }

      // Flush pending punches to Cloud Firestore (B-03: only dequeue on confirmed success)
      final pendingPunches = await OfflineSyncService.getPendingPunches();
      for (final p in pendingPunches) {
        try {
          await _firebaseEmployeeService.saveEmployeePillar(
            empId: p.enrollNumber,
            pillarKey: 'attendance',
            data: _attendancePunches.where((e) => e.enrollNumber == p.enrollNumber).map((e) => e.toJson()).toList(),
          );
          await OfflineSyncService.removePendingPunch(p.id);
          debugPrint('Synced offline punch ${p.id} to cloud successfully.');
        } catch (e) {
          debugPrint('Offline punch sync retry failed: $e');
        }
      }

      // Flush pending task completions (B-02: upload before dequeuing)
      final pendingTasks = await OfflineSyncService.getPendingTaskCompletions();
      for (final pTask in pendingTasks) {
        final taskId = pTask['taskId']?.toString() ?? '';
        final taskIdx = _tasks.indexWhere((t) => t.id == taskId);
        if (taskIdx != -1) {
          final t = _tasks[taskIdx];
          if (!t.isDefaultSop) {
            try {
              await _firebaseEmployeeService.savePersonalTodo(t);
              await OfflineSyncService.removePendingTaskCompletion(taskId);
              debugPrint('Synced offline task completion $taskId to cloud.');
            } catch (e) {
              debugPrint('Offline task sync retry failed: $e');
            }
          } else {
            await OfflineSyncService.removePendingTaskCompletion(taskId);
          }
        }
      }
    } catch (e) {
      debugPrint('Offline sync flusher error: $e');
    }
  }

  void _initData() {
    // 1. Official Corporate Team Profiles (Image 2 & KONAR Book)
    // Only CEO, HR, and the confirmed official team members are present
    _employees = [
      // 1. Master CEO
      Employee(
        id: 'MN-CEO01',
        name: 'M N Naveenraaj',
        role: 'Managing Director & CEO',
        roleType: 'ceo',
        roleCode: 'CEO',
        dept: Employee.administrationDept,
        phone: '+91 98450 00001',
        email: 'ceoofmn@mnjpark.com',
        avatar: '',
        initials: 'MN',
        doj: '2020-01-01',
        experienceYears: '25 yrs in Fine Jewellery',
        experienceCategory: 'experienced',
        probationWeeks: 0,
        probationStatus: 'cleared',
        probationEndDate: 'Completed',
        profileCompletion: ProfileCompletion(
          percentage: 100,
          isAuthorized: true,
          photoVerified: true,
          addressVerified: true,
          kycVerified: true,
          sopRolesAcknowledged: true,
        ),
        status: 'active',
        ragStatus: 'green',
        lastActive: 'Active now',
        dob: '1975-01-15',
        relationshipStatus: 'Married',
        anniversaryDate: '',
      ),

      // 2. HR Management - Employee Number 50 (Bharathi Raja V)
      Employee(
        id: '50',
        empNo: '50',
        name: 'Bharathi Raja V',
        role: 'Head of Human Resources',
        roleType: 'hr',
        roleCode: 'HR',
        dept: Employee.administrationDept,
        phone: '+91 94433 11000',
        email: 'hr@mnj.com',
        avatar: '',
        initials: 'BR',
        doj: '2021-03-10',
        experienceYears: '8 yrs in HR Management',
        experienceCategory: 'experienced',
        probationWeeks: 0,
        probationStatus: 'cleared',
        probationEndDate: 'Completed',
        profileCompletion: ProfileCompletion(
          percentage: 100,
          isAuthorized: true,
          photoVerified: true,
          addressVerified: true,
          kycVerified: true,
          sopRolesAcknowledged: true,
        ),
        status: 'active',
        ragStatus: 'green',
        lastActive: 'Active now',
        dob: '1993-04-10',
        relationshipStatus: 'Married',
        anniversaryDate: '',
      ),

      // 3. OTM - Online Team Manager / Team Lead (Praveenkumar M)
      // Exempt from daily attendance and grooming
      Employee(
        id: 'MN-TL1002',
        empNo: '',
        name: 'Praveenkumar M',
        role: 'Team Lead',
        roleType: 'team_lead',
        roleCode: 'OTM',
        dept: 'Online Department',
        phone: '+91 94420 11001',
        email: 'praveenkumarotm@mnj.com',
        avatar: '',
        initials: 'PK',
        doj: '2021-06-15',
        experienceYears: '6 yrs in Digital Media',
        experienceCategory: 'experienced',
        probationWeeks: 0,
        probationStatus: 'cleared',
        probationEndDate: 'Completed',
        profileCompletion: ProfileCompletion(
          percentage: 100,
          isAuthorized: true,
          photoVerified: true,
          addressVerified: true,
          kycVerified: true,
          sopRolesAcknowledged: true,
        ),
        status: 'active',
        ragStatus: 'green',
        lastActive: 'Active now',
        dob: '1999-09-18',
        gender: 'male',
        relationshipStatus: 'Single',
        anniversaryDate: '',
      ),

      // 4. OSH - Online Sale Head - Employee Number 6
      Employee(
        id: '6',
        empNo: '6',
        name: 'Gokulakrishnan K',
        role: 'Online Sale Head',
        roleType: 'employee',
        roleCode: 'OSH',
        dept: 'Sales',
        phone: '+91 94420 11002',
        email: 'gokulakrishnanosh@mnj.com',
        avatar: '',
        initials: 'KG',
        doj: '2022-01-10',
        experienceYears: '5 yrs in Retail Sales',
        experienceCategory: 'experienced',
        probationWeeks: 0,
        probationStatus: 'cleared',
        probationEndDate: 'Completed',
        profileCompletion: ProfileCompletion(
          percentage: 100,
          isAuthorized: true,
          photoVerified: true,
          addressVerified: true,
          kycVerified: true,
          sopRolesAcknowledged: true,
        ),
        status: 'active',
        ragStatus: 'green',
        lastActive: 'Active now',
        dob: '1995-05-12',
        relationshipStatus: 'Single',
        anniversaryDate: '',
      ),

      // 5. VPE - Chief Photographer & Video Editor
      Employee(
        id: 'EXT-VPE',
        empNo: '',
        name: 'Aravinda Samy',
        role: 'Chief Photographer & Video Editor',
        roleType: 'external_support',
        roleCode: 'VPE',
        dept: 'External Support Staff [Online]',
        phone: '+91 94420 11010',
        email: 'aravindasamyvpe@mnj.com',
        avatar: '',
        initials: 'AS',
        doj: '2022-03-01',
        experienceYears: '7 yrs in Videography & Direction',
        experienceCategory: 'experienced',
        probationWeeks: 0,
        probationStatus: 'cleared',
        probationEndDate: 'Completed',
        profileCompletion: ProfileCompletion(
          percentage: 100,
          isAuthorized: true,
          photoVerified: true,
          addressVerified: true,
          kycVerified: true,
          sopRolesAcknowledged: true,
        ),
        status: 'active',
        ragStatus: 'green',
        lastActive: 'Active now',
        dob: '1992-06-18',
        relationshipStatus: 'Single',
        anniversaryDate: '',
      ),

      // 6. Ass.VPE - Assistant Photographer & Videographer - Employee Number 33
      Employee(
        id: '33',
        empNo: '33',
        name: 'Mithra M',
        role: 'Assistant Photographer & Videographer',
        roleType: 'employee',
        roleCode: 'Ass.VPE',
        dept: 'Media',
        phone: '+91 94420 11004',
        email: 'mithraassvpe@mnj.com',
        avatar: '',
        initials: 'MM',
        doj: '2022-04-15',
        experienceYears: '3 yrs in Photography',
        experienceCategory: 'experienced',
        probationWeeks: 0,
        probationStatus: 'cleared',
        probationEndDate: 'Completed',
        profileCompletion: ProfileCompletion(
          percentage: 100,
          isAuthorized: true,
          photoVerified: true,
          addressVerified: true,
          kycVerified: true,
          sopRolesAcknowledged: true,
        ),
        status: 'active',
        ragStatus: 'green',
        lastActive: 'Active now',
        dob: '1997-10-08',
        relationshipStatus: 'Single',
        anniversaryDate: '',
      ),

      // 7. ECE - E-Commerce Executive - Online team, Employee Number 73
      Employee(
        id: '73',
        empNo: '73',
        name: 'Bernet Asha',
        role: 'E-Commerce Executive',
        roleType: 'employee',
        roleCode: 'ECE',
        dept: 'Online Department',
        phone: '+91 94420 11005',
        email: 'aashaece@mnj.com',
        avatar: '',
        initials: 'BA',
        doj: '2022-05-01',
        experienceYears: '4 yrs in E-Commerce Cataloging & Integrations',
        experienceCategory: 'experienced',
        probationWeeks: 0,
        probationStatus: 'cleared',
        probationEndDate: 'Completed',
        profileCompletion: ProfileCompletion(
          percentage: 100,
          isAuthorized: true,
          photoVerified: true,
          addressVerified: true,
          kycVerified: true,
          sopRolesAcknowledged: true,
        ),
        status: 'active',
        ragStatus: 'green',
        lastActive: 'Active now',
        dob: '1996-08-20',
        relationshipStatus: 'Single',
        anniversaryDate: '',
      ),

      // 8. OS1 - Online Sale Person 1 - Employee Number 65
      Employee(
        id: '65',
        empNo: '65',
        name: 'Kaaviya',
        role: 'Online Sale Person 1',
        roleType: 'employee',
        roleCode: 'OS1',
        dept: 'Sales',
        phone: '+91 80567 36999',
        email: 'kaaviyaos1@mnj.com',
        avatar: '',
        initials: 'KV',
        doj: '2022-07-15',
        experienceYears: '3 yrs in Jewelry Sales',
        experienceCategory: 'experienced',
        probationWeeks: 0,
        probationStatus: 'cleared',
        probationEndDate: 'Completed',
        profileCompletion: ProfileCompletion(
          percentage: 100,
          isAuthorized: true,
          photoVerified: true,
          addressVerified: true,
          kycVerified: true,
          sopRolesAcknowledged: true,
        ),
        status: 'active',
        ragStatus: 'green',
        lastActive: 'Active now',
        dob: '1999-07-11',
        relationshipStatus: 'Single',
        anniversaryDate: '',
      ),

      // 9. OS2 - Online Sale Person 2 - Employee Number 67
      Employee(
        id: '67',
        empNo: '67',
        name: 'Nisha',
        role: 'Online Sale Person 2',
        roleType: 'employee',
        roleCode: 'OS2',
        dept: 'Sales',
        phone: '+91 89258 68077',
        email: 'nishaos2@mnj.com',
        avatar: '',
        initials: 'NS',
        doj: '2022-08-01',
        experienceYears: '3 yrs in Customer Care',
        experienceCategory: 'experienced',
        probationWeeks: 0,
        probationStatus: 'cleared',
        probationEndDate: 'Completed',
        profileCompletion: ProfileCompletion(
          percentage: 100,
          isAuthorized: true,
          photoVerified: true,
          addressVerified: true,
          kycVerified: true,
          sopRolesAcknowledged: true,
        ),
        status: 'active',
        ragStatus: 'green',
        lastActive: 'Active now',
        dob: '1999-12-05',
        relationshipStatus: 'Single',
        anniversaryDate: '',
      ),

      // 10. GTM Engineer (code AC)
      Employee(
        id: 'EXT-AC',
        empNo: '',
        name: 'Midhun Kumar',
        role: 'GTM Engineer',
        roleType: 'external_support',
        roleCode: 'AC',
        dept: 'External Support Staff [Online]',
        phone: '+91 94420 11011',
        email: 'midhunkumarac@mnj.com',
        avatar: '',
        initials: 'MK',
        doj: '2022-05-15',
        experienceYears: '6 yrs in Ads & Search Analytics',
        experienceCategory: 'experienced',
        probationWeeks: 0,
        probationStatus: 'cleared',
        probationEndDate: 'Completed',
        profileCompletion: ProfileCompletion(
          percentage: 100,
          isAuthorized: true,
          photoVerified: true,
          addressVerified: true,
          kycVerified: true,
          sopRolesAcknowledged: true,
        ),
        status: 'active',
        ragStatus: 'green',
        lastActive: 'Active now',
        dob: '1994-03-22',
        relationshipStatus: 'Single',
        anniversaryDate: '',
      ),

      // 11. OSS - Online Support & Strategist
      Employee(
        id: 'EXT-OSS',
        empNo: '',
        name: 'Subash',
        role: 'Online Support & Strategist',
        roleType: 'external_support',
        roleCode: 'OSS',
        dept: 'External Support Staff [Online]',
        phone: '+91 94420 11012',
        email: 'subashoss@mnj.com',
        avatar: '',
        initials: 'SB',
        doj: '2022-07-01',
        experienceYears: '5 yrs in Campaign Strategy',
        experienceCategory: 'experienced',
        probationWeeks: 0,
        probationStatus: 'cleared',
        probationEndDate: 'Completed',
        profileCompletion: ProfileCompletion(
          percentage: 100,
          isAuthorized: true,
          photoVerified: true,
          addressVerified: true,
          kycVerified: true,
          sopRolesAcknowledged: true,
        ),
        status: 'active',
        ragStatus: 'green',
        lastActive: 'Active now',
        dob: '1995-11-09',
        relationshipStatus: 'Single',
        anniversaryDate: '',
      ),

      // 12. DVP - Developer
      Employee(
        id: 'EXT-DVP',
        empNo: '',
        name: 'K B Eshwar',
        role: 'Developer',
        roleType: 'external_support',
        roleCode: 'DVP',
        dept: 'External Support Staff [Online]',
        phone: '+91 94420 11013',
        email: 'eshwardvp@mnj.com',
        avatar: '',
        initials: 'KE',
        doj: '2022-02-10',
        experienceYears: '6 yrs in Web & Mobile Engineering',
        experienceCategory: 'experienced',
        probationWeeks: 0,
        probationStatus: 'cleared',
        probationEndDate: 'Completed',
        profileCompletion: ProfileCompletion(
          percentage: 100,
          isAuthorized: true,
          photoVerified: true,
          addressVerified: true,
          kycVerified: true,
          sopRolesAcknowledged: true,
        ),
        status: 'active',
        ragStatus: 'green',
        lastActive: 'Active now',
        dob: '1993-09-30',
        relationshipStatus: 'Single',
        anniversaryDate: '',
      ),

      // 13. CC - Content Creator
      Employee(
        id: 'EXT-CC',
        empNo: '',
        name: 'Sam Roy',
        role: 'Content Creator',
        roleType: 'external_support',
        roleCode: 'CC',
        dept: 'External Support Staff [Online]',
        phone: '+91 94420 11014',
        email: 'samroycc@mnj.com',
        avatar: '',
        initials: 'SR',
        doj: '2022-08-15',
        experienceYears: '4 yrs in Scripting & Content Creation',
        experienceCategory: 'experienced',
        probationWeeks: 0,
        probationStatus: 'cleared',
        probationEndDate: 'Completed',
        profileCompletion: ProfileCompletion(
          percentage: 100,
          isAuthorized: true,
          photoVerified: true,
          addressVerified: true,
          kycVerified: true,
          sopRolesAcknowledged: true,
        ),
        status: 'active',
        ragStatus: 'green',
        lastActive: 'Active now',
        dob: '1998-04-14',
        relationshipStatus: 'Single',
        anniversaryDate: '',
      ),
    ];

    // 2. Pre-populate Standard Work / SOP Tasks for every role based on the KONAR Book
    _tasks = [];
    for (final emp in _employees) {
      if (!seedStandardTasks) break;
      final code = KonarTaskCatalog.resolveRoleCode(emp.role, emp.email, emp.id);
      _tasks.addAll(KonarTaskCatalog.getStandardTasksForEmployee(emp.id, code, emp.name));
    }
    _handovers = [];
    _blockers = [];

    // Store Opening Readiness Gate (All unsigned by default)
    _readinessGate = ReadinessGate(
      status: 'Pending Setup (0/6 Signed)',
      targetTime: '10:00 AM',
      signedCount: 0,
      totalCount: 6,
      depts: [
        ReadinessDept(
          name: 'Housekeeping',
          task: 'Floor deep-clean & velvet glass mirror polish verified',
          signed: false,
          signedBy: '',
          time: '--',
        ),
        ReadinessDept(
          name: 'Vault & Logistics',
          task: 'Morning display trays issued to counters',
          signed: false,
          signedBy: '',
          time: '--',
        ),
        ReadinessDept(
          name: 'Security & CCTV',
          task: '360° CCTV scan & emergency exit sensor clearance',
          signed: false,
          signedBy: '',
          time: '--',
        ),
        ReadinessDept(
          name: 'Operations & Assay',
          task: 'Digital 0.001g scales calibrated & hallmarking active',
          signed: false,
          signedBy: '',
          time: '--',
        ),
        ReadinessDept(
          name: 'Showroom Sales',
          task: 'Staff groomed, velvet spotlights calibrated to 4000K',
          signed: false,
          signedBy: '',
          time: '--',
        ),
        ReadinessDept(
          name: 'Finance & Accounts',
          task: 'Daily 22K gold rate synchronized on billing',
          signed: false,
          signedBy: '',
          time: '--',
        ),
      ],
    );

    _incidents = [];
    _shiftHandovers = [];
    _delayCauses = [];
    _delegations = [];

    // Health Pillar (0.0 kg / 0.0 cm / 0 meals / 0 workouts)
    _weightHistory = [];
    _dailyFoodLogs = [];
    _dailyWorkoutLogs = [];

    // Family Pillar (0 hrs / 0 activities logged)
    _familyActivityLogs = [];

    // Profile Pillar Documents (0 submitted documents)
    _originalDocuments = [];

    // Attendance Pillar Punches (0 punches recorded)
    _attendancePunches = [];

    // Grooming Audits (Clean state: 0 audits until audited by HR)
    _groomingAudits = [];

    // Permissions & Leaves (0 records)
    _permissionRecords = [];
    _medicalLeaveRecords = [];

    // Sales Records (₹0 achieved)
    _salesRecords = [];

    // Social Cause Pillar 5 (Clean state: only real data submitted by staff or streamed from Firestore)
    _socialCauses = [];

    // Company Universal Notifications (Clean state: only real notifications issued by HR/CEO or streamed from Firestore)
    _companyNotifications = [];

    // Online Orders Handler (Clean state: only real data created or streamed from Firestore)
    _onlineOrders = [];

    // Real-time Workforce Chat Engine (Clean state: only real messages sent by users or streamed from Firestore)
    _chatMessages = [];

    // Pre-seed with the embedded November ledger only while it is actually
    // November; in any other month it would be shown as the wrong month's data.
    // (Tests always load it, so they do not depend on today's month.)
    if (DateTime.now().month == 11 || seedSampleAttendanceSheet) {
      _hrAttendanceSheet = GoogleSheetsAttendanceService.parseCsvToAttendanceSheet(
        GoogleSheetsAttendanceService.embeddedNovemberSeedCsv,
      );
      _attendanceSheetLastSynced = DateTime.now();
    }

    // Fetch live Google Sheets immediately upon initialization
    syncGoogleSheetsAttendance(notifyIfUpdated: false);
  }

  // --- ACTIONS ---

  // CEO Role & Privilege Allocation Action
  /// Role type from a job title. Only clear titles make someone a lead:
  /// "Lead Videographer" stays an employee.
  static String roleTypeForTitle(String title, {String fallback = 'employee'}) {
    final r = title.toLowerCase();
    if (RegExp(r'\bceo\b|managing director').hasMatch(r)) return 'ceo';
    if (RegExp(r'\bhr\b|human resources').hasMatch(r)) return 'hr';
    if (RegExp(r'assistant (team lead|tl)|\batl\b').hasMatch(r)) return 'employee';
    if (RegExp(r'team lead|\btl\b|dept\.? head|department head|online team manager|\botm\b').hasMatch(r)) {
      return 'team_lead';
    }
    if (r.contains('external support') || r.contains('outside support')) return 'external_support';
    return fallback == 'external_support' ? fallback : 'employee';
  }

  /// Returns why the change was refused, or null when saved.
  Future<String?> allocateEmployeeRole({
    required String empId,
    required String newRole,
    required String newDept,
    List<String>? perks,
    List<String>? responsibilities,
  }) async {
    final idx = _employees.indexWhere((e) => e.id == empId || e.empNo == empId);
    if (idx != -1) {
      final existing = _employees[idx];
      final newRoleType = roleTypeForTitle(newRole, fallback: existing.roleType);
      if (newRoleType == 'team_lead') {
        final conflict = teamLeadConflict(dept: newDept, exceptEmpId: existing.id);
        if (conflict != null) {
          _notificationMessage = conflict;
          notifyListeners();
          return conflict;
        }
      }

      final updated = existing.copyWith(role: newRole, dept: newDept, roleType: newRoleType);
      _employees[idx] = updated;

      if (empId == _activeEmpId) {
        _activeRole = newRoleType;
      }

      // Sync updated employee to Firestore (moves the record and updates the login role)
      await _firebaseEmployeeService.saveEmployee(updated, previousDept: existing.dept);

      // Create personal notification targeted ONLY to this specific employee
      final notifId = 'ROLE_${DateTime.now().millisecondsSinceEpoch}_$empId';
      final perksText = (perks != null && perks.isNotEmpty)
          ? '\n\nExecutive Privileges Granted:\n• ${perks.join('\n• ')}'
          : '';
      final roleNotif = CompanyNotification(
        id: notifId,
        title: '🎖️ Role & Privileges Assigned: $newRole',
        content:
            'Executive Management (CEO) has officially assigned you the role of $newRole in $newDept.$perksText\n\nYour portal account is updated with active executive privileges.',
        type: CompanyNotificationType.broadcastNotice,
        timestamp: DateTime.now(),
        senderName: 'M N Naveenraaj',
        senderRole: 'Managing Director & CEO',
        actionTag: 'ROLE_PRIVILEGE',
        targetEmpId: empId,
      );

      _companyNotifications.insert(0, roleNotif);
      await _firebaseEmployeeService.saveCompanyNotification(roleNotif);

      notifyListeners();
    }
    return null;
  }

  // HR Grooming Point Audits
  static const int maxDailyGroomingPoints = 50;
  static const int pointsPerChecklistItem = 10;

  static List<String> getMaleGroomingChecklist() => const [
    'Shirt tucked in neatly',
    'Professional hairstyle & well groomed',
    'Full hand (full sleeve) formal shirt',
    'Clean shave / neat beard trim',
    'Company ID card visibly worn & formal shoes',
  ];

  static List<String> getFemaleGroomingChecklist() => const [
    'Uniform saree properly draped & pinned',
    'Neat hairstyle (tied / pinned back)',
    'Company ID card visibly worn',
    'Formal footwear / closed sandals',
    'Professional grooming & minimal jewelry',
  ];

  List<GroomingAuditItem> getEmployeeGroomingAudits(String empId) =>
      _groomingAudits.where((g) => g.empId == empId).toList();

  int getEmployeeGroomingScore(String empId) => getEmployeeGroomingPercentage(empId).round();

  void recordDailyGroomingAudit({
    required String empId,
    required List<String> followedItems,
    required int pointsEarned,
    int maxPoints = 50,
    required String reason,
    String auditedBy = 'HR Department',
  }) {
    final now = DateTime.now();
    _groomingAudits.removeWhere(
      (a) => a.empId == empId && a.date.year == now.year && a.date.month == now.month && a.date.day == now.day,
    );

    _groomingAudits.insert(
      0,
      GroomingAuditItem(
        id: 'GRM-${now.millisecondsSinceEpoch}',
        empId: empId,
        date: now,
        category: 'Daily Attire & Grooming Audit',
        pointsChange: pointsEarned,
        pointsEarned: pointsEarned,
        maxPoints: maxPoints,
        followedItems: followedItems,
        reason: reason,
        auditedBy: auditedBy,
      ),
    );
    notifyListeners();

    _firebaseEmployeeService.saveEmployeePillar(
      empId: empId,
      pillarKey: 'grooming',
      data: _groomingAudits.where((a) => a.empId == empId).map((a) => a.toMap()).toList(),
    );
  }

  void addGroomingAudit({
    required String empId,
    required String category,
    required int pointsChange,
    required String reason,
    String auditedBy = 'HR Admin',
  }) {
    final currentPts = getEmployeeGroomingDailyPoints(empId);
    final newPts = (currentPts + pointsChange).clamp(0, 50);
    final isFem = empId == 'MN-004' || empId == 'MN-006';
    final checklist = isFem ? getFemaleGroomingChecklist() : getMaleGroomingChecklist();
    recordDailyGroomingAudit(
      empId: empId,
      followedItems: pointsChange >= 0 ? checklist : [],
      pointsEarned: newPts,
      reason: reason,
      auditedBy: auditedBy,
    );
  }

  // ---------------------------------------------------------------------------
  // Permission / leave persistence & cross-device delivery
  // ---------------------------------------------------------------------------

  /// IDs of the CEO account(s).
  Set<String> _ceoIds() => {'MN-CEO01', ..._employees.where((e) => e.isCeo).map((e) => e.id)};

  /// IDs of everyone who approves permissions / leave (HR + CEO).
  Set<String> _leaveApproverIds() => {
    ..._ceoIds(),
    'MN-HR1001',
    ..._employees.where((e) => e.isHr).map((e) => e.id),
  };

  /// Posts a company notification visible (and pushed) only to [targets],
  /// saved to Firestore so it reaches their devices.
  void _postTargetedNotice({
    required String id,
    required String title,
    required String body,
    required Set<String> targets,
  }) {
    final notif = CompanyNotification(
      id: id,
      title: title,
      content: body,
      type: CompanyNotificationType.broadcastNotice,
      timestamp: DateTime.now(),
      senderName: currentEmployee.name,
      senderRole: currentEmployee.role,
      targetEmpIds: targets.where((t) => t.isNotEmpty).toList(),
    );
    _companyNotifications.removeWhere((n) => n.id == id);
    _companyNotifications.insert(0, notif);
    _notifiedCompanyNotifIds.add(id);
    _firebaseEmployeeService.saveCompanyNotification(notif).catchError((err) {
      debugPrint('Firestore targeted notice note: $err');
    });
  }

  /// Writes [empId]'s permission & medical-leave records to their Firestore
  /// pillar. Remote records are merged by id first (local copy wins) so an
  /// approver with a partial in-memory list never erases other requests.
  Future<void> _persistLeaveRecords(String empId) async {
    if (empId.isEmpty) return;
    try {
      final remote = await _firebaseEmployeeService.loadEmployeePillars(empId);
      List<Map<String, dynamic>> merge(String key, Iterable<Map<String, dynamic>> local) {
        final byId = <String, Map<String, dynamic>>{};
        final remoteList = remote?[key];
        if (remoteList is List) {
          for (final r in remoteList) {
            if (r is Map && r['id'] != null) {
              byId[r['id'].toString()] = Map<String, dynamic>.from(r);
            }
          }
        }
        for (final m in local) {
          byId[m['id'].toString()] = m;
        }
        return byId.values.toList();
      }

      await _firebaseEmployeeService.saveEmployeePillar(
        empId: empId,
        pillarKey: 'permissions',
        data: merge('permissions', _permissionRecords.where((p) => p.empId == empId).map((p) => p.toMap())),
      );
      // Migrate any prescription image still embedded in a leave record
      // (remote or local) into leave_prescriptions/{id} before stripping it.
      final embedded = <String, String>{};
      final remoteLeaves = remote?['medicalLeaves'];
      if (remoteLeaves is List) {
        for (final r in remoteLeaves) {
          if (r is Map) {
            final data = r['prescriptionBase64']?.toString() ?? '';
            if (data.isNotEmpty && r['id'] != null) embedded[r['id'].toString()] = data;
          }
        }
      }
      for (final m in _medicalLeaveRecords.where((m) => m.empId == empId)) {
        if (m.prescriptionBase64.isNotEmpty) embedded[m.id] = m.prescriptionBase64;
      }
      for (final e in embedded.entries.toList()) {
        try {
          await _firebaseEmployeeService.savePrescription(leaveId: e.key, empId: empId, base64: e.value);
        } catch (err) {
          // Keep the image embedded if it could not be moved
          debugPrint('Prescription migrate note: $err');
          embedded.remove(e.key);
        }
      }

      await _firebaseEmployeeService.saveEmployeePillar(
        empId: empId,
        pillarKey: 'medicalLeaves',
        data: merge(
          'medicalLeaves',
          _medicalLeaveRecords.where((m) => m.empId == empId).map((m) {
            final map = m.toMap();
            if (!embedded.containsKey(m.id) && m.prescriptionBase64.isNotEmpty) {
              return map; // could not be moved; leave it embedded
            }
            map['prescriptionBase64'] = ''; // stored in leave_prescriptions/{id}
            map['hasPrescription'] = true;
            return map;
          }),
        ),
      );
    } catch (e) {
      debugPrint('Persist leave records ($empId) note: $e');
    }
  }

  /// Returns [leave] with its prescription image loaded (fetched from
  /// Firestore when it is not already in memory).
  Future<MedicalLeaveRecord> withLoadedPrescription(MedicalLeaveRecord leave) async {
    if (leave.prescriptionBase64.isNotEmpty) return leave;
    final data = await _firebaseEmployeeService.loadPrescription(leave.id);
    if (data == null || data.isEmpty) return leave;
    final loaded = leave.withPrescription(data);
    final idx = _medicalLeaveRecords.indexWhere((m) => m.id == leave.id);
    if (idx != -1) _medicalLeaveRecords[idx] = loaded;
    return loaded;
  }

  bool _staffLeaveRecordsLoading = false;

  /// HR / CEO / Team Leads: pull every employee's permission & leave records
  /// from Firestore so requests made on other devices appear for approval.
  Future<void> loadAllStaffLeaveRecords() async {
    if (_staffLeaveRecordsLoading || !(isHr || isCeo || isTeamLead)) return;
    _staffLeaveRecordsLoading = true;
    try {
      for (final emp in List<Employee>.from(_employees)) {
        if (emp.id.isEmpty) continue;
        final pillars = await _firebaseEmployeeService.loadEmployeePillars(emp.id);
        if (pillars == null) continue;
        if (pillars['permissions'] is List) {
          for (final raw in pillars['permissions'] as List) {
            if (raw is! Map) continue;
            final p = PermissionRecord.fromMap(Map<String, dynamic>.from(raw));
            _permissionRecords.removeWhere((x) => x.id == p.id);
            _permissionRecords.add(p);
          }
        }
        if (pillars['medicalLeaves'] is List) {
          for (final raw in pillars['medicalLeaves'] as List) {
            if (raw is! Map) continue;
            final m = MedicalLeaveRecord.fromMap(Map<String, dynamic>.from(raw));
            _medicalLeaveRecords.removeWhere((x) => x.id == m.id);
            _medicalLeaveRecords.add(m);
          }
        }
      }
      _permissionRecords.sort((a, b) => b.date.compareTo(a.date));
      _medicalLeaveRecords.sort((a, b) => b.date.compareTo(a.date));
      notifyListeners();
    } catch (e) {
      debugPrint('Load staff leave records note: $e');
    } finally {
      _staffLeaveRecordsLoading = false;
    }
  }

  // ---- Checkpoint 3: leave and permission rules ----
  String? _lastLeaveRequestProblem;
  String? get lastLeaveRequestProblem => _lastLeaveRequestProblem;

  static bool _isRejected(String status) => status.toLowerCase().contains('reject');
  static DateTime _dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);
  static String _shortDate(DateTime d) {
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day} ${m[d.month - 1]}';
  }

  /// Returns why a leave ([leaveDays] > 0) or permission ([permissionHours]
  /// > 0) request cannot go ahead, or null when it is fine.
  String? leaveRequestProblem({
    required String empId,
    required DateTime date,
    int leaveDays = 0,
    double permissionHours = 0,
  }) {
    final emp = _employees.firstWhereOrNull((e) => e.id == empId || e.empNo == empId);
    final start = _dayOnly(date);
    final isLeave = leaveDays > 0;
    final end = start.add(Duration(days: (isLeave ? leaveDays : 1) - 1));
    final showroomStaff = emp != null && emp.hasAttendanceAndGrooming;

    if (showroomStaff && start.weekday == DateTime.tuesday) {
      return isLeave
          ? 'Leave cannot start on a Tuesday — it is the showroom week off. Start it from Wednesday.'
          : 'Tuesday is the showroom week off, so no permission is needed.';
    }

    for (final l in _medicalLeaveRecords) {
      if (l.empId != empId || _isRejected(l.status)) continue;
      final lStart = _dayOnly(l.date);
      final lEnd = lStart.add(Duration(days: (l.days < 1 ? 1 : l.days) - 1));
      if (!start.isAfter(lEnd) && !end.isBefore(lStart)) {
        final range = lStart == lEnd ? _shortDate(lStart) : '${_shortDate(lStart)} – ${_shortDate(lEnd)}';
        return isLeave
            ? 'You already have leave on $range. This request overlaps it.'
            : 'You are on leave on $range, so permission is not needed.';
      }
    }

    if (!isLeave && permissionHours > 0) {
      final used = _permissionRecords
          .where(
            (p) =>
                p.empId == empId &&
                !p.isCasualLeave &&
                !_isRejected(p.status) &&
                p.date.year == start.year &&
                p.date.month == start.month,
          )
          .fold(0.0, (sum, p) => sum + p.actualHoursUsed);
      if (used + permissionHours > _monthlyPermissionHoursLimit) {
        String h(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
        final left = (_monthlyPermissionHoursLimit - used).clamp(0, _monthlyPermissionHoursLimit).toDouble();
        return 'This goes past the monthly permission limit of ${h(_monthlyPermissionHoursLimit)} hours '
            '(${h(used)} h used, ${h(left)} h left). Ask HR, or apply for leave instead.';
      }
    }
    return null;
  }

  // Permission & Late Arrival Request (4.0 hrs limit & 1 CL rule)
  void requestPermission({
    required String empId,
    required double requestedHours,
    required double actualHoursUsed,
    required String reason,
    bool isCasualLeave = false,
  }) {
    final now = DateTime.now();
    final currentUsed = totalPermissionHoursUsed;
    final willExceed = (currentUsed + actualHoursUsed) > _monthlyPermissionHoursLimit;
    final currentCL = casualLeavesUsed;
    final isSalaryDeduct = isCasualLeave && (currentCL >= _monthlyCasualLeavesLimit);

    _permissionRecords.insert(
      0,
      PermissionRecord(
        id: 'PERM-${DateTime.now().millisecondsSinceEpoch}',
        empId: empId,
        date: now,
        requestedHours: requestedHours,
        actualHoursUsed: actualHoursUsed,
        reason: reason,
        status: 'Approved',
        isHalfDayTriggered: willExceed && !isCasualLeave,
        isCasualLeave: isCasualLeave,
        isSalaryDeducted: isSalaryDeduct,
      ),
    );
    notifyListeners();

    _persistLeaveRecords(empId);
  }

  // HR marks/grants permission directly to employee
  void markPermissionByHr({
    required String empId,
    required double hours,
    required String reason,
    DateTime? date,
    bool isCasualLeave = false,
  }) {
    final targetDate = date ?? DateTime.now();
    final currentUsed = _permissionRecords
        .where((p) => p.empId == empId && !p.isCasualLeave && p.status != 'Rejected' && _isCurrentMonth(p.date))
        .fold(0.0, (sum, p) => sum + p.actualHoursUsed);
    final willExceed = (currentUsed + hours) > _monthlyPermissionHoursLimit;

    final record = PermissionRecord(
      id: 'PERM-${DateTime.now().millisecondsSinceEpoch}',
      empId: empId,
      date: targetDate,
      requestedHours: hours,
      actualHoursUsed: hours,
      reason: reason,
      status: 'Approved',
      isHalfDayTriggered: willExceed && !isCasualLeave,
      isCasualLeave: isCasualLeave,
      isSalaryDeducted: false,
      grantedBy: 'HR (${currentEmployee.name})',
    );
    _permissionRecords.insert(0, record);

    final emp = _employees.firstWhereOrNull((e) => e.id == empId) ?? currentEmployee;
    dispatchAcceptanceNotification(
      requestType: AcceptanceRequestType.permission,
      employeeId: empId,
      employeeName: emp.name,
      durationOrDays: '$hours Hours',
      reason: reason,
      approvedBy: 'HR (${currentEmployee.name})',
      requesterRole: emp.role,
      department: emp.dept,
    );

    _persistLeaveRecords(empId);
  }

  // Employee requests standard permission. Returns why it was refused, or null.
  String? requestEmployeePermission({
    required String empId,
    required double requestedHours,
    required String reason,
    DateTime? date,
  }) {
    final targetDate = date ?? DateTime.now();
    _lastLeaveRequestProblem = leaveRequestProblem(empId: empId, date: targetDate, permissionHours: requestedHours);
    if (_lastLeaveRequestProblem != null) {
      notifyListeners();
      return _lastLeaveRequestProblem;
    }
    final currentUsed = totalPermissionHoursUsed;
    final willExceed = (currentUsed + requestedHours) > _monthlyPermissionHoursLimit;

    final emp = _employees.firstWhereOrNull((e) => e.id == empId) ?? currentEmployee;
    final record = PermissionRecord(
      id: 'PERM-${DateTime.now().millisecondsSinceEpoch}',
      empId: empId,
      date: targetDate,
      requestedHours: requestedHours,
      actualHoursUsed: requestedHours,
      reason: reason,
      status: 'Pending',
      isHalfDayTriggered: willExceed,
      isCasualLeave: false,
      isSalaryDeducted: false,
      grantedBy: 'Employee Request',
      employeeName: emp.name,
      department: emp.dept,
      requesterRole: emp.role,
      isOver2Hours: requestedHours > 2.0 || willExceed,
    );
    _permissionRecords.insert(0, record);

    // Notify CEO and HR on their own devices (Firestore-targeted notice)
    _postTargetedNotice(
      id: 'NOTIF-REQ-${record.id}',
      title: 'New Permission Request: ${requestedHours}h',
      body: '${emp.name} (${emp.role}) requested permission for "$reason".',
      targets: _leaveApproverIds(),
    );
    notifyListeners();
    _persistLeaveRecords(empId);
    return null;
  }

  // Request Emergency Permission (15m, 30m, 1h, 2h, >2h custom).
  // Returns why it was refused, or null.
  String? requestEmergencyPermission({
    required String empId,
    required double hours,
    required String reason,
    required String requesterRole,
  }) {
    final now = requestClock();
    _lastLeaveRequestProblem = leaveRequestProblem(empId: empId, date: now, permissionHours: hours);
    if (_lastLeaveRequestProblem != null) {
      notifyListeners();
      return _lastLeaveRequestProblem;
    }
    final emp = _employees.firstWhereOrNull((e) => e.id == empId) ?? currentEmployee;

    // Tally in 2-hour permission section:
    // If request exceeds 2 hrs OR month used + request exceeds 2 hrs, flag as isOver2Hours (Orange mark)
    final currentMonthUsed = _permissionRecords
        .where((p) => p.empId == empId && !p.isCasualLeave && p.status != 'Rejected' && _isCurrentMonth(p.date))
        .fold(0.0, (sum, p) => sum + p.actualHoursUsed);
    final willExceed = (currentMonthUsed + hours) > _monthlyPermissionHoursLimit || hours > 2.0;

    final isHrRequester = requesterRole.toLowerCase().contains('hr');
    // HR directly requests from CEO; Employee & TL need HR & CEO approval flow
    final initialStatus = isHrRequester ? 'Pending CEO' : 'Pending HR & CEO';

    final durationFormatted = hours < 1.0 ? '${(hours * 60).round()}m' : '${hours.toStringAsFixed(1)}h';

    final record = PermissionRecord(
      id: 'EMERG-PERM-${DateTime.now().millisecondsSinceEpoch}',
      empId: empId,
      date: now,
      requestedHours: hours,
      actualHoursUsed: hours,
      reason: reason,
      status: initialStatus,
      isHalfDayTriggered: willExceed,
      isCasualLeave: false,
      isSalaryDeducted: false,
      grantedBy: '$requesterRole Emergency Request',
      isEmergency: true,
      employeeName: emp.name,
      department: emp.dept,
      requesterRole: requesterRole,
      isOver2Hours: willExceed,
    );
    _permissionRecords.insert(0, record);

    // Notify CEO and HR on their own devices (Firestore-targeted notice)
    _postTargetedNotice(
      id: 'NOTIF-REQ-${record.id}',
      title: '🚨 Emergency Permission Request ($durationFormatted)',
      body: '${emp.name} ($requesterRole) requested emergency permission to step out: "$reason".',
      targets: _leaveApproverIds(),
    );
    notifyListeners();
    _persistLeaveRecords(empId);
    return null;
  }

  // Request Emergency Medical Leave with Mandatory Doctor Prescription (<= 150 KB)
  Future<bool> requestEmergencyMedicalLeave({
    required String empId,
    required int days,
    required String reason,
    required String prescriptionBase64,
    required String requesterRole,
  }) async {
    // Prescription is strictly required
    if (prescriptionBase64.trim().isEmpty) {
      _lastLeaveRequestProblem = 'A doctor prescription is required.';
      return false;
    }

    final now = requestClock();
    _lastLeaveRequestProblem = leaveRequestProblem(empId: empId, date: now, leaveDays: days);
    if (_lastLeaveRequestProblem != null) {
      notifyListeners();
      return false;
    }
    final emp = _employees.firstWhereOrNull((e) => e.id == empId) ?? currentEmployee;
    final isHrRequester = requesterRole.toLowerCase().contains('hr');
    final initialStatus = isHrRequester ? 'Pending CEO' : 'Pending HR & CEO';

    final record = MedicalLeaveRecord(
      id: 'MED-LEAVE-${DateTime.now().millisecondsSinceEpoch}',
      empId: empId,
      empName: emp.name,
      empRole: requesterRole,
      department: emp.dept,
      date: now,
      days: days,
      reason: reason,
      prescriptionBase64: prescriptionBase64,
      status: initialStatus,
      isEmergency: true,
    );
    _medicalLeaveRecords.insert(0, record);

    // Notify CEO and HR on their own devices (Firestore-targeted notice)
    _postTargetedNotice(
      id: 'NOTIF-REQ-${record.id}',
      title: '🚨 Emergency Medical Leave ($days Days)',
      body: '${emp.name} ($requesterRole) submitted emergency medical leave with prescription: "$reason".',
      targets: _leaveApproverIds(),
    );

    notifyListeners();
    try {
      await _firebaseEmployeeService.savePrescription(leaveId: record.id, empId: empId, base64: prescriptionBase64);
    } catch (e) {
      debugPrint('Save prescription note: $e');
    }
    await _persistLeaveRecords(empId);
    return true;
  }

  // HR grants / endorses employee or TL permission request
  void hrGrantPermission(String permId) {
    if (_isLoggedIn && !hasPerk((p) => p.canApproveLeave)) {
      _notificationMessage = _perkRefusal((p) => p.canApproveLeave, 'approve permissions and leave');
      notifyListeners();
      return;
    }
    final idx = _permissionRecords.indexWhere((p) => p.id == permId);
    if (idx != -1) {
      final old = _permissionRecords[idx];
      _permissionRecords[idx] = PermissionRecord(
        id: old.id,
        empId: old.empId,
        date: old.date,
        requestedHours: old.requestedHours,
        actualHoursUsed: old.actualHoursUsed,
        reason: old.reason,
        status: 'Granted by HR (Pending CEO Approval)',
        isHalfDayTriggered: old.isHalfDayTriggered,
        isCasualLeave: old.isCasualLeave,
        isSalaryDeducted: old.isSalaryDeducted,
        grantedBy: 'HR (${currentEmployee.name}) Granted',
        isEmergency: old.isEmergency,
        employeeName: old.employeeName,
        department: old.department,
        requesterRole: old.requesterRole,
        isOver2Hours: old.isOver2Hours,
        hrApprovedBy: '${currentEmployee.name} (HR)',
        ceoApprovedBy: old.ceoApprovedBy,
      );
      final emp =
          _employees.firstWhereOrNull((e) => e.id == old.empId) ??
          Employee.simple(id: old.empId, name: old.employeeName ?? old.empId, role: '');
      _postTargetedNotice(
        id: 'NOTIF-HR-GRANT-${old.id}',
        title: 'HR Granted Permission: CEO Acceptance Required',
        body: 'HR granted permission for ${emp.name} (${old.actualHoursUsed}h). Final CEO acceptance needed.',
        targets: {..._ceoIds(), old.empId},
      );
      notifyListeners();
      _persistLeaveRecords(old.empId);
    }
  }

  // HR approves permission directly (fallback compatibility)
  void approvePermission(String permId) {
    if (_isLoggedIn && !hasPerk((p) => p.canApproveLeave)) {
      _notificationMessage = _perkRefusal((p) => p.canApproveLeave, 'approve permissions and leave');
      notifyListeners();
      return;
    }
    final idx = _permissionRecords.indexWhere((p) => p.id == permId);
    if (idx != -1) {
      final old = _permissionRecords[idx];
      _permissionRecords[idx] = PermissionRecord(
        id: old.id,
        empId: old.empId,
        date: old.date,
        requestedHours: old.requestedHours,
        actualHoursUsed: old.actualHoursUsed,
        reason: old.reason,
        status: 'Approved',
        isHalfDayTriggered: old.isHalfDayTriggered,
        isCasualLeave: old.isCasualLeave,
        isSalaryDeducted: old.isSalaryDeducted,
        grantedBy: 'HR Approved',
        isEmergency: old.isEmergency,
        employeeName: old.employeeName,
        department: old.department,
        requesterRole: old.requesterRole,
        isOver2Hours: old.isOver2Hours,
        hrApprovedBy: '${currentEmployee.name} (HR)',
        ceoApprovedBy: old.ceoApprovedBy,
      );
      final emp =
          _employees.firstWhereOrNull((e) => e.id == old.empId) ??
          Employee.simple(id: old.empId, name: old.employeeName ?? old.empId, role: '');
      dispatchAcceptanceNotification(
        requestType: AcceptanceRequestType.permission,
        employeeId: old.empId,
        employeeName: emp.name,
        durationOrDays: '${old.actualHoursUsed} Hours',
        reason: old.reason,
        approvedBy: 'HR (${currentEmployee.name})',
        requesterRole: old.requesterRole,
        department: old.department,
      );
      notifyListeners();
      _persistLeaveRecords(old.empId);
    }
  }

  // CEO final acceptance / approval for permission
  void ceoApprovePermission(String permId) {
    final idx = _permissionRecords.indexWhere((p) => p.id == permId);
    if (idx != -1) {
      final old = _permissionRecords[idx];
      _permissionRecords[idx] = PermissionRecord(
        id: old.id,
        empId: old.empId,
        date: old.date,
        requestedHours: old.requestedHours,
        actualHoursUsed: old.actualHoursUsed,
        reason: old.reason,
        status: 'Approved',
        isHalfDayTriggered: old.isHalfDayTriggered,
        isCasualLeave: old.isCasualLeave,
        isSalaryDeducted: old.isSalaryDeducted,
        grantedBy: 'CEO (${currentEmployee.name}) Approved',
        isEmergency: old.isEmergency,
        employeeName: old.employeeName,
        department: old.department,
        requesterRole: old.requesterRole,
        isOver2Hours: old.isOver2Hours,
        hrApprovedBy: old.hrApprovedBy,
        ceoApprovedBy: '${currentEmployee.name} (CEO)',
      );
      final emp =
          _employees.firstWhereOrNull((e) => e.id == old.empId) ??
          Employee.simple(id: old.empId, name: old.employeeName ?? old.empId, role: '');
      dispatchAcceptanceNotification(
        requestType: AcceptanceRequestType.permission,
        employeeId: old.empId,
        employeeName: emp.name,
        durationOrDays: '${old.actualHoursUsed} Hours',
        reason: old.reason,
        approvedBy: 'CEO (${currentEmployee.name})',
        requesterRole: old.requesterRole,
        department: old.department,
      );
      notifyListeners();
      _persistLeaveRecords(old.empId);
    }
  }

  // Rejection of permission request
  void rejectPermission(String permId, {String? rejectedBy}) {
    if (_isLoggedIn && !hasPerk((p) => p.canApproveLeave)) {
      _notificationMessage = _perkRefusal((p) => p.canApproveLeave, 'approve permissions and leave');
      notifyListeners();
      return;
    }
    final idx = _permissionRecords.indexWhere((p) => p.id == permId);
    if (idx != -1) {
      final old = _permissionRecords[idx];
      final rejector = rejectedBy ?? 'HR/CEO';
      _permissionRecords[idx] = PermissionRecord(
        id: old.id,
        empId: old.empId,
        date: old.date,
        requestedHours: old.requestedHours,
        actualHoursUsed: old.actualHoursUsed,
        reason: old.reason,
        status: 'Rejected',
        isHalfDayTriggered: old.isHalfDayTriggered,
        isCasualLeave: old.isCasualLeave,
        isSalaryDeducted: old.isSalaryDeducted,
        grantedBy: '$rejector Rejected',
        isEmergency: old.isEmergency,
        employeeName: old.employeeName,
        department: old.department,
        requesterRole: old.requesterRole,
        isOver2Hours: old.isOver2Hours,
      );
      final emp =
          _employees.firstWhereOrNull((e) => e.id == old.empId) ??
          Employee.simple(id: old.empId, name: old.employeeName ?? old.empId, role: '');
      _postTargetedNotice(
        id: 'NOTIF-REJ-${old.id}',
        title: '❌ Permission Request Rejected',
        body: 'Permission request for ${emp.name} was rejected by $rejector.',
        targets: {old.empId, ..._leaveApproverIds()},
      );
      notifyListeners();
      _persistLeaveRecords(old.empId);
    }
  }

  // HR grants / endorses emergency medical leave
  void hrGrantMedicalLeave(String leaveId) {
    if (_isLoggedIn && !hasPerk((p) => p.canApproveLeave)) {
      _notificationMessage = _perkRefusal((p) => p.canApproveLeave, 'approve permissions and leave');
      notifyListeners();
      return;
    }
    final idx = _medicalLeaveRecords.indexWhere((m) => m.id == leaveId);
    if (idx != -1) {
      final old = _medicalLeaveRecords[idx];
      _medicalLeaveRecords[idx] = MedicalLeaveRecord(
        id: old.id,
        empId: old.empId,
        empName: old.empName,
        empRole: old.empRole,
        department: old.department,
        date: old.date,
        days: old.days,
        reason: old.reason,
        prescriptionBase64: old.prescriptionBase64,
        status: 'Granted by HR (Pending CEO Approval)',
        hrApprovedBy: '${currentEmployee.name} (HR)',
        ceoApprovedBy: old.ceoApprovedBy,
        reviewedAt: DateTime.now(),
        isEmergency: old.isEmergency,
      );
      _postTargetedNotice(
        id: 'NOTIF-HR-MED-${old.id}',
        title: 'HR Endorsed Medical Leave: CEO Acceptance Required',
        body: 'HR verified prescription for ${old.empName} (${old.days} days). Awaiting CEO approval.',
        targets: {..._ceoIds(), old.empId},
      );
      notifyListeners();
      _persistLeaveRecords(old.empId);
    }
  }

  // CEO final acceptance / approval for emergency medical leave
  void ceoApproveMedicalLeave(String leaveId) {
    final idx = _medicalLeaveRecords.indexWhere((m) => m.id == leaveId);
    if (idx != -1) {
      final old = _medicalLeaveRecords[idx];
      _medicalLeaveRecords[idx] = MedicalLeaveRecord(
        id: old.id,
        empId: old.empId,
        empName: old.empName,
        empRole: old.empRole,
        department: old.department,
        date: old.date,
        days: old.days,
        reason: old.reason,
        prescriptionBase64: old.prescriptionBase64,
        status: 'Approved',
        hrApprovedBy: old.hrApprovedBy,
        ceoApprovedBy: '${currentEmployee.name} (CEO)',
        reviewedAt: DateTime.now(),
        isEmergency: old.isEmergency,
      );
      dispatchAcceptanceNotification(
        requestType: AcceptanceRequestType.leave,
        employeeId: old.empId,
        employeeName: old.empName,
        durationOrDays: '${old.days} Days Medical Leave',
        reason: old.reason,
        approvedBy: 'CEO (${currentEmployee.name})',
        requesterRole: old.empRole,
        department: old.department,
      );
      notifyListeners();
      _persistLeaveRecords(old.empId);
    }
  }

  // Rejection of medical leave
  void rejectMedicalLeave(String leaveId, {String? rejectedBy}) {
    if (_isLoggedIn && !hasPerk((p) => p.canApproveLeave)) {
      _notificationMessage = _perkRefusal((p) => p.canApproveLeave, 'approve permissions and leave');
      notifyListeners();
      return;
    }
    final idx = _medicalLeaveRecords.indexWhere((m) => m.id == leaveId);
    if (idx != -1) {
      final old = _medicalLeaveRecords[idx];
      final rejector = rejectedBy ?? 'HR/CEO';
      _medicalLeaveRecords[idx] = MedicalLeaveRecord(
        id: old.id,
        empId: old.empId,
        empName: old.empName,
        empRole: old.empRole,
        department: old.department,
        date: old.date,
        days: old.days,
        reason: old.reason,
        prescriptionBase64: old.prescriptionBase64,
        status: 'Rejected',
        hrApprovedBy: old.hrApprovedBy,
        ceoApprovedBy: old.ceoApprovedBy,
        reviewedAt: DateTime.now(),
        isEmergency: old.isEmergency,
      );
      _postTargetedNotice(
        id: 'NOTIF-MED-REJ-${old.id}',
        title: '❌ Medical Leave Rejected',
        body: 'Emergency medical leave for ${old.empName} was rejected by $rejector.',
        targets: {old.empId, ..._leaveApproverIds()},
      );
      notifyListeners();
      _persistLeaveRecords(old.empId);
    }
  }

  // Individual Sales Record Action
  void addSalesRecord({
    required String empId,
    required String billNumber,
    required String category,
    required double amount,
    required double weightGrams,
    required String customerName,
  }) {
    _salesRecords.insert(
      0,
      SalesRecord(
        id: 'SLS-${DateTime.now().millisecondsSinceEpoch}',
        empId: empId,
        billNumber: billNumber,
        date: DateTime.now(),
        itemCategory: category,
        amountInInr: amount,
        weightGrams: weightGrams,
        customerName: customerName,
      ),
    );
    notifyListeners();
  }

  // Health Pillar 1 Actions
  /// Realistic adult ranges used to reject typos (e.g. 1700 cm or 0 kg).
  static const double minHeightCm = 90, maxHeightCm = 250;
  static const double minWeightKg = 25, maxWeightKg = 300;

  /// Returns an error message for out-of-range body metrics, or null if valid.
  static String? validateBodyMetrics(double heightCm, double weightKg) {
    if (heightCm < minHeightCm || heightCm > maxHeightCm) {
      return 'Height must be between ${minHeightCm.toInt()} and ${maxHeightCm.toInt()} cm.';
    }
    if (weightKg < minWeightKg || weightKg > maxWeightKg) {
      return 'Weight must be between ${minWeightKg.toInt()} and ${maxWeightKg.toInt()} kg.';
    }
    return null;
  }

  void completeHealthOnboarding({required double heightCm, required double weightKg}) {
    if (validateBodyMetrics(heightCm, weightKg) != null) return;
    _userHeightCm = heightCm;
    _userWeightKg = weightKg;
    _healthOnboarded = true;
    final now = DateTime.now();
    final timeStr =
        '${now.hour % 12 == 0 ? 12 : now.hour % 12}:${now.minute.toString().padLeft(2, '0')} ${now.hour >= 12 ? 'PM' : 'AM'}';
    _weightHistory.insert(
      0,
      WeightHeightRecord(
        weightKg: weightKg,
        heightCm: heightCm,
        bmi: currentBmi,
        date: now,
        dateString: '${now.day} ${_monthName(now.month)} ${now.year}, $timeStr',
      ),
    );
    notifyListeners();

    _firebaseEmployeeService.saveEmployeePillar(
      empId: _activeEmpId,
      pillarKey: 'health',
      data: {'heightCm': heightCm, 'weightKg': weightKg, 'onboarded': true},
    );
    SharedPreferences.getInstance()
        .then((prefs) {
          prefs.setDouble('health_height_$_activeEmpId', heightCm);
          prefs.setDouble('health_weight_$_activeEmpId', weightKg);
          prefs.setBool('health_onboarded_$_activeEmpId', true);
        })
        .catchError((_) {});
  }

  void updateWeightAndHeight({required double heightCm, required double weightKg}) {
    if (validateBodyMetrics(heightCm, weightKg) != null) return;
    _userHeightCm = heightCm;
    _userWeightKg = weightKg;
    final now = DateTime.now();
    final timeStr =
        '${now.hour % 12 == 0 ? 12 : now.hour % 12}:${now.minute.toString().padLeft(2, '0')} ${now.hour >= 12 ? 'PM' : 'AM'}';
    _weightHistory.insert(
      0,
      WeightHeightRecord(
        weightKg: weightKg,
        heightCm: heightCm,
        bmi: currentBmi,
        date: now,
        dateString: '${now.day} ${_monthName(now.month)} ${now.year}, $timeStr',
      ),
    );
    notifyListeners();

    _firebaseEmployeeService.saveEmployeePillar(
      empId: _activeEmpId,
      pillarKey: 'health',
      data: {'heightCm': heightCm, 'weightKg': weightKg, 'onboarded': true},
    );
    SharedPreferences.getInstance()
        .then((prefs) {
          prefs.setDouble('health_height_$_activeEmpId', heightCm);
          prefs.setDouble('health_weight_$_activeEmpId', weightKg);
          prefs.setBool('health_onboarded_$_activeEmpId', true);
        })
        .catchError((_) {});
  }

  void setDailyCalorieTarget(double target) {
    target = target.clamp(800.0, 6000.0).toDouble();
    _dailyCalorieTarget = target;
    notifyListeners();
    _firebaseEmployeeService.saveEmployeePillar(
      empId: _activeEmpId,
      pillarKey: 'health',
      data: {
        'heightCm': _userHeightCm,
        'weightKg': _userWeightKg,
        'onboarded': _healthOnboarded,
        'dailyCalorieTarget': target,
      },
    );
  }

  void setStepPermissionGranted(bool granted) {
    _stepPermissionGranted = granted;
    notifyListeners();
  }

  // ---- Automatic steps (Health Connect on Android, Apple Health on iPhone) ----
  bool _autoStepsEnabled = false;
  AutoStepsStatus _autoStepsStatus = AutoStepsStatus.off;
  DateTime? _autoStepsLastSync;
  bool _autoStepsSyncing = false;
  bool _autoStepsNoData = false;
  final Set<String> _autoStepDays = {};

  /// Where each day's steps came from: 'phone' or 'typed'.
  Map<String, String> _stepSources = {};

  // ---- Water (glasses) and sleep (minutes), typed in each day ----
  Map<String, int> _waterGlasses = {};
  Map<String, int> _sleepMinutes = {};

  /// Bedtime and wake-up time of each night, as minutes after midnight
  /// ("1410-405" = 11:30 PM to 6:45 AM). A night is filed under the day the
  /// person WOKE UP: sleep from the night of 30 Nov into 1 Dec counts on 1 Dec.
  Map<String, String> _sleepTimes = {};
  static const int defaultWaterGoalGlasses = 8;
  static const int defaultSleepGoalMinutes = 8 * 60;
  int _waterGoalGlasses = defaultWaterGoalGlasses;
  int _sleepGoalMinutes = defaultSleepGoalMinutes;

  /// The user's own daily goals (editable on the Health page).
  int get waterGoalGlasses => _waterGoalGlasses;
  int get sleepGoalMinutes => _sleepGoalMinutes;

  void setWaterGoalGlasses(int glasses) {
    _waterGoalGlasses = glasses.clamp(1, 30);
    notifyListeners();
    _firebaseEmployeeService
        .saveEmployeePillar(empId: _activeEmpId, pillarKey: 'health', data: {'waterGoalGlasses': _waterGoalGlasses})
        .catchError((Object e) => debugPrint('Saving water goal failed: $e'));
  }

  void setSleepGoalMinutes(int minutes) {
    _sleepGoalMinutes = minutes.clamp(60, 14 * 60);
    notifyListeners();
    _firebaseEmployeeService
        .saveEmployeePillar(empId: _activeEmpId, pillarKey: 'health', data: {'sleepGoalMinutes': _sleepGoalMinutes})
        .catchError((Object e) => debugPrint('Saving sleep goal failed: $e'));
  }

  int getWaterForDate(DateTime d) => _waterGlasses[_stepDayKey(d)] ?? 0;
  int getSleepMinutesForDate(DateTime d) => _sleepMinutes[_stepDayKey(d)] ?? 0;

  void setWaterForDate(DateTime d, int glasses) {
    _waterGlasses[_stepDayKey(d)] = glasses.clamp(0, 30);
    notifyListeners();
    _saveHealthSteps();
  }

  void setSleepMinutesForDate(DateTime d, int minutes) {
    _sleepMinutes[_stepDayKey(d)] = minutes.clamp(0, 24 * 60);
    notifyListeners();
    _saveHealthSteps();
  }

  /// Minutes slept from [bedMinutes] to [wakeMinutes] (both minutes after
  /// midnight). Going to bed before midnight and waking after it works:
  /// 23:30 -> 06:45 is 7h 15m.
  static int sleepDuration(int bedMinutes, int wakeMinutes) =>
      ((wakeMinutes - bedMinutes) % (24 * 60) + 24 * 60) % (24 * 60);

  /// The bedtime / wake-up time saved for the night that ended on [wakeDay].
  ({int bed, int wake})? getSleepTimesForDate(DateTime wakeDay) {
    final raw = _sleepTimes[_stepDayKey(wakeDay)];
    if (raw == null) return null;
    final parts = raw.split('-');
    if (parts.length != 2) return null;
    final bed = int.tryParse(parts[0]);
    final wake = int.tryParse(parts[1]);
    if (bed == null || wake == null) return null;
    return (bed: bed, wake: wake);
  }

  /// Logs a night's sleep under the day the person woke up ([wakeDay]).
  void setSleepForWakeDay(DateTime wakeDay, {required int bedMinutes, required int wakeMinutes}) {
    final key = _stepDayKey(wakeDay);
    _sleepTimes[key] = '${bedMinutes % 1440}-${wakeMinutes % 1440}';
    _sleepMinutes[key] = sleepDuration(bedMinutes, wakeMinutes);
    notifyListeners();
    _saveHealthSteps();
  }

  /// Share of calories from protein, carbs and fat, and fibre grams per
  /// 100 kcal, by food type (typical Indian meals). Used to estimate macros.
  static const Map<String, (double, double, double, double)> _macroProfiles = {
    'Breakfast': (0.12, 0.70, 0.18, 1.5),
    'Main Course': (0.14, 0.60, 0.26, 1.2),
    'Lentils & Curries': (0.22, 0.50, 0.28, 3.0),
    'Dairy & Sides': (0.20, 0.30, 0.50, 0.3),
    'Snacks & Beverages': (0.08, 0.55, 0.37, 1.0),
    'Fruits & Healthy': (0.06, 0.86, 0.08, 3.5),
    'Fast Food & Global': (0.15, 0.45, 0.40, 1.0),
    'Sweets & Desserts': (0.05, 0.60, 0.35, 0.5),
  };

  /// Estimated grams of protein, carbs, fat and fibre eaten on [d].
  ({double protein, double carbs, double fat, double fibre}) macrosForDate(DateTime d) {
    var p = 0.0, c = 0.0, f = 0.0, fi = 0.0;
    for (final log in getFoodLogsForDate(d)) {
      final food = FoodDatabase.catalog.firstWhereOrNull((x) => x.name.toLowerCase() == log.foodName.toLowerCase());
      final prof = _macroProfiles[food?.category] ?? (0.15, 0.55, 0.30, 1.5);
      p += log.calories * prof.$1 / 4;
      c += log.calories * prof.$2 / 4;
      f += log.calories * prof.$3 / 9;
      fi += log.calories / 100 * prof.$4;
    }
    return (protein: p, carbs: c, fat: f, fibre: fi);
  }

  /// Daily macro goals in grams, worked out from the user's own calorie
  /// target and body:
  /// - protein: 1 g per kg of body weight (for BMI above 25 the weight at
  ///   BMI 25 is used), kept between 15% and 30% of the calories;
  /// - fat: 27% of the calories;
  /// - carbs: whatever calories are left;
  /// - fibre: 14 g per 1000 kcal.
  /// Without height and weight, protein falls back to 20% of the calories.
  ({double protein, double carbs, double fat, double fibre}) get macroGoals {
    final double kcal = dailyCalorieTarget > 0 ? dailyCalorieTarget : 2000.0;
    double protein = kcal * 0.20 / 4;
    if (_userWeightKg > 0) {
      var w = _userWeightKg;
      if (_userHeightCm > 0) {
        final m = _userHeightCm / 100;
        final leanCap = 25 * m * m; // weight at BMI 25
        if (w > leanCap) w = leanCap;
      }
      protein = w.clamp(kcal * 0.15 / 4, kcal * 0.30 / 4).toDouble();
    }
    final fat = kcal * 0.27 / 9;
    final carbs = ((kcal - protein * 4 - fat * 9) / 4).clamp(0, double.infinity).toDouble();
    return (protein: protein, carbs: carbs, fat: fat, fibre: kcal * 14 / 1000);
  }

  /// More than this in one day is flagged as unusual.
  static const int unusualStepsPerDay = 40000;
  bool isUnusualSteps(int steps) => steps > unusualStepsPerDay;

  /// 'phone', 'typed', or null when nothing was recorded that day.
  String? stepSourceFor(DateTime date) {
    final key = _stepDayKey(date);
    if (!_dailyStepsMap.containsKey(key)) return null;
    return _stepSources[key] ?? 'typed';
  }

  bool get autoStepsSupported => AutoStepsService.isSupported;
  bool get autoStepsEnabled => _autoStepsEnabled;
  AutoStepsStatus get autoStepsStatus => _autoStepsEnabled ? _autoStepsStatus : AutoStepsStatus.off;
  DateTime? get autoStepsLastSync => _autoStepsLastSync;
  bool get autoStepsSyncing => _autoStepsSyncing;

  /// True when sync worked but the phone returned no steps at all this week
  /// (on iPhone this usually means Health access was not allowed).
  bool get autoStepsNoData => _autoStepsNoData;
  String get autoStepsSourceName => AutoStepsService.sourceName;
  bool isAutoStepsDay(DateTime date) => _autoStepDays.contains(_stepDayKey(date));

  String _stepDayKey(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  String get _autoStepsPrefKey => 'auto_steps_$_activeEmpId';

  Future<void> _loadAutoStepsPref() async {
    final empId = _activeEmpId;
    if (empId.isEmpty || !AutoStepsService.isSupported) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (empId != _activeEmpId) return;
      _autoStepsEnabled = prefs.getBool(_autoStepsPrefKey) ?? false;
    } catch (_) {
      return;
    }
    if (_autoStepsEnabled) {
      notifyListeners();
      await syncAutoSteps(force: true);
    }
  }

  Future<void> _saveAutoStepsPref() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_autoStepsPrefKey, _autoStepsEnabled);
    } catch (_) {}
  }

  /// Turns automatic steps on: asks the phone for step access, then syncs.
  Future<AutoStepsStatus> enableAutoSteps() async {
    final status = await AutoStepsService.enable();
    _autoStepsStatus = status;
    _autoStepsEnabled = status == AutoStepsStatus.on;
    await _saveAutoStepsPref();
    notifyListeners();
    if (_autoStepsEnabled) await syncAutoSteps(force: true);
    return status;
  }

  Future<void> disableAutoSteps() async {
    _autoStepsEnabled = false;
    _autoStepsStatus = AutoStepsStatus.off;
    _autoStepsNoData = false;
    await _saveAutoStepsPref();
    notifyListeners();
  }

  Future<void> openHealthConnectInstall() => AutoStepsService.installHealthConnect();

  /// Reads the last 7 days of steps from the phone. A higher number typed in
  /// by hand is kept. Runs at most every 90 seconds unless [force] is set.
  Future<void> syncAutoSteps({bool force = false}) async {
    if (!_autoStepsEnabled || _autoStepsSyncing || _activeEmpId.isEmpty) return;
    final last = _autoStepsLastSync;
    if (!force && last != null && DateTime.now().difference(last).inSeconds < 90) return;
    final empId = _activeEmpId;
    _autoStepsSyncing = true;
    notifyListeners();
    try {
      _autoStepsStatus = await AutoStepsService.check();
      if (_autoStepsStatus != AutoStepsStatus.on) return;
      final today = DateTime.now();
      var changed = false;
      var anySteps = false;
      for (var i = 0; i < 7; i++) {
        final day = DateTime(today.year, today.month, today.day).subtract(Duration(days: i));
        final steps = await AutoStepsService.stepsForDay(day);
        if (empId != _activeEmpId) return; // account switched mid-sync
        if (steps == null) continue;
        if (steps > 0) anySteps = true;
        final key = _stepDayKey(day);
        _autoStepDays.add(key);
        final clamped = steps.clamp(0, 100000);
        if (clamped > (_dailyStepsMap[key] ?? 0)) {
          _dailyStepsMap[key] = clamped;
          _stepSources[key] = 'phone';
          changed = true;
        }
      }
      _autoStepsNoData = !anySteps;
      _autoStepsLastSync = DateTime.now();
      if (changed) _saveHealthSteps();
    } finally {
      _autoStepsSyncing = false;
      notifyListeners();
    }
  }

  void _saveHealthSteps() {
    _firebaseEmployeeService
        .saveEmployeePillar(
          empId: _activeEmpId,
          pillarKey: 'health',
          data: {
            'heightCm': _userHeightCm,
            'weightKg': _userWeightKg,
            'onboarded': _healthOnboarded,
            if (_dailyCalorieTarget != null) 'dailyCalorieTarget': _dailyCalorieTarget,
            'dailySteps': _dailyStepsMap,
            'dailyStepsSource': _stepSources,
            'dailyWater': _waterGlasses,
            'dailySleepMinutes': _sleepMinutes,
            'dailySleepTimes': _sleepTimes,
          },
        )
        .catchError((Object e) => debugPrint('Saving steps failed: $e'));
  }

  void recordDailySteps({required DateTime date, required int steps}) {
    steps = steps.clamp(0, 100000);
    final key = '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    _dailyStepsMap[key] = steps;
    _stepSources[key] = 'typed';
    notifyListeners();
    _firebaseEmployeeService.saveEmployeePillar(
      empId: _activeEmpId,
      pillarKey: 'health',
      data: {
        'heightCm': _userHeightCm,
        'weightKg': _userWeightKg,
        'onboarded': _healthOnboarded,
        if (_dailyCalorieTarget != null) 'dailyCalorieTarget': _dailyCalorieTarget,
        'dailySteps': _dailyStepsMap,
        'dailyStepsSource': _stepSources,
        'dailyWater': _waterGlasses,
        'dailySleepMinutes': _sleepMinutes,
        'dailySleepTimes': _sleepTimes,
      },
    );
  }

  void addFoodLog({
    required String foodName,
    required String mealType,
    required double grams,
    required double calories,
    DateTime? logDate,
    String portionSize = 'Normal',
    double quantity = 1.0,
  }) {
    // Reject impossible entries (negative or absurd values from typos)
    grams = grams.clamp(0.0, 5000.0).toDouble();
    calories = calories.clamp(0.0, 10000.0).toDouble();
    final targetDate = logDate ?? DateTime.now();
    final timeStr =
        '${targetDate.day} ${_monthName(targetDate.month)} ${targetDate.year}, ${targetDate.hour % 12 == 0 ? 12 : targetDate.hour % 12}:${targetDate.minute.toString().padLeft(2, '0')} ${targetDate.hour >= 12 ? 'PM' : 'AM'}';
    _dailyFoodLogs.insert(
      0,
      FoodLogItem(
        id: 'FOOD-${DateTime.now().millisecondsSinceEpoch}',
        foodName: foodName,
        mealType: mealType,
        grams: grams,
        calories: calories,
        timestamp: targetDate,
        timeString: timeStr,
        portionSize: portionSize,
        quantity: quantity,
      ),
    );
    notifyListeners();

    _firebaseEmployeeService.saveEmployeePillar(
      empId: _activeEmpId,
      pillarKey: 'meals',
      data: _dailyFoodLogs.map((e) => e.toMap()).toList(),
    );
  }

  void deleteFoodLog(String id) {
    _dailyFoodLogs.removeWhere((f) => f.id == id);
    notifyListeners();

    _firebaseEmployeeService.saveEmployeePillar(
      empId: _activeEmpId,
      pillarKey: 'meals',
      data: _dailyFoodLogs.map((e) => e.toMap()).toList(),
    );
  }

  void addWorkoutLog({
    required String activityName,
    required int durationMinutes,
    required int steps,
    required double distanceKm,
    required double caloriesBurned,
    required String intensity,
    required String timeAllocation,
    DateTime? logDate,
    String notes = '',
    int laps = 0,
    int sets = 0,
    int rounds = 0,
    String customMetric = '',
  }) {
    final targetDate = logDate ?? DateTime.now();
    final timeStr =
        '${targetDate.day} ${_monthName(targetDate.month)} ${targetDate.year}, ${targetDate.hour % 12 == 0 ? 12 : targetDate.hour % 12}:${targetDate.minute.toString().padLeft(2, '0')} ${targetDate.hour >= 12 ? 'PM' : 'AM'}';
    _dailyWorkoutLogs.insert(
      0,
      WorkoutLogItem(
        id: 'WO-${DateTime.now().millisecondsSinceEpoch}',
        activityName: activityName,
        durationMinutes: durationMinutes,
        steps: steps,
        distanceKm: distanceKm,
        caloriesBurned: caloriesBurned,
        intensity: intensity,
        timeAllocation: timeAllocation,
        timestamp: targetDate,
        timeString: timeStr,
        notes: notes,
        laps: laps,
        sets: sets,
        rounds: rounds,
        customMetric: customMetric,
      ),
    );
    notifyListeners();

    _firebaseEmployeeService.saveEmployeePillar(
      empId: _activeEmpId,
      pillarKey: 'workouts',
      data: _dailyWorkoutLogs.map((e) => e.toMap()).toList(),
    );
  }

  void deleteWorkoutLog(String id) {
    _dailyWorkoutLogs.removeWhere((w) => w.id == id);
    notifyListeners();

    _firebaseEmployeeService.saveEmployeePillar(
      empId: _activeEmpId,
      pillarKey: 'workouts',
      data: _dailyWorkoutLogs.map((e) => e.toMap()).toList(),
    );
  }

  void resetHealthOnboarding() {
    _healthOnboarded = false;
    notifyListeners();
    // Saved, so the reset stays after the app is reopened.
    _firebaseEmployeeService.saveEmployeePillar(empId: _activeEmpId, pillarKey: 'health', data: {'onboarded': false});
  }

  void setActiveRole(String role) {
    _activeRole = role;
    if (role == 'ceo') {
      _activeEmpId = 'MN-CEO01';
    } else if (role == 'hr') {
      // Whoever holds the HR role (not a fixed id).
      _activeEmpId = _employees.firstWhereOrNull((e) => e.isHr)?.id ?? 'MN-HR1001';
    } else if (role == 'team_lead' || role == 'dept_head') {
      _activeEmpId = 'MN-TL1002';
    }
    notifyListeners();
  }

  void setActiveEmpId(String empId, {String? fallbackRole}) {
    _activeEmpId = empId;
    if (empId == 'MN-CEO01') {
      _activeRole = 'ceo';
    } else if (empId == 'MN-HR1001') {
      _activeRole = 'hr';
    } else if (empId == 'MN-TL1002') {
      _activeRole = 'team_lead';
    } else {
      final emp = _employees.firstWhereOrNull((e) => e.id == empId || e.empNo == empId);
      // Unknown yet (directory still loading): keep the saved role instead of
      // degrading the session to 'guest'.
      _activeRole = emp?.roleType ?? fallbackRole ?? _activeRole;
    }
    loadEmployeeFourPillars(empId).catchError((_) {}).then((_) => _loadAutoStepsPref());
    _resubscribeChats();
    try {
      PushNotificationService().syncActiveUserToNative(empId, currentEmployee.name);
      FirebaseEmployeeService.currentEmpId = empId;
      PushNotificationService().registerPushToken(empId);
      _loadMutedChats();
      _loadMyTicks();
      _scheduleDailyReportSnapshot();
    } catch (_) {}
    // Keep the saved session in step, but never overwrite it with a
    // half-loaded (guest) profile while the staff directory is still loading.
    if (_isLoggedIn && _activeRole != 'guest' && _activeEmpId.isNotEmpty) {
      final email = currentEmployee.email;
      SharedPreferences.getInstance()
          .then((prefs) {
            prefs.setString('saved_emp_id', _activeEmpId);
            prefs.setString('saved_role', _activeRole);
            if (email.contains('@')) prefs.setString('saved_email', email);
          })
          .catchError((_) {});
    }
    checkAndDispatchCelebrations();
    notifyListeners();
  }

  // 1. Instant corporate directory verification
  static final Map<String, ({String roleType, String empId, String defaultEmail})> corporateRegistry = {
    // 1. CEO Executive CEO (M N Naveenraaj)
    'ceoofmn@mnjpark.com': (roleType: 'ceo', empId: 'MN-CEO01', defaultEmail: 'ceoofmn@mnjpark.com'),
    'ceo@mnj.com': (roleType: 'ceo', empId: 'MN-CEO01', defaultEmail: 'ceoofmn@mnjpark.com'),
    'admin@mnj.com': (roleType: 'ceo', empId: 'MN-CEO01', defaultEmail: 'admin@mnj.com'),
    'mn-ceo01': (roleType: 'ceo', empId: 'MN-CEO01', defaultEmail: 'ceoofmn@mnjpark.com'),
    'ceo': (roleType: 'ceo', empId: 'MN-CEO01', defaultEmail: 'ceoofmn@mnjpark.com'),
    'naveenraaj': (roleType: 'ceo', empId: 'MN-CEO01', defaultEmail: 'ceoofmn@mnjpark.com'),
    'naveen': (roleType: 'ceo', empId: 'MN-CEO01', defaultEmail: 'ceoofmn@mnjpark.com'),
    'ceoofmn': (roleType: 'ceo', empId: 'MN-CEO01', defaultEmail: 'ceoofmn@mnjpark.com'),

    // 2. Head of Human Resources - Bharathi Raja V (Emp #50)
    '50': (roleType: 'hr', empId: '50', defaultEmail: 'hr@mnj.com'),
    'hr@mnj.com': (roleType: 'hr', empId: '50', defaultEmail: 'hr@mnj.com'),
    'mn-hr1001': (roleType: 'hr', empId: '50', defaultEmail: 'hr@mnj.com'),
    'hr': (roleType: 'hr', empId: '50', defaultEmail: 'hr@mnj.com'),
    'bharathi': (roleType: 'hr', empId: '50', defaultEmail: 'hr@mnj.com'),

    // 3. Team Lead / OTM - Mr. M. Praveen Kumar
    'praveenkumarotm@mnj.com': (roleType: 'dept_head', empId: 'MN-TL1002', defaultEmail: 'praveenkumarotm@mnj.com'),
    'mn-tl1002': (roleType: 'dept_head', empId: 'MN-TL1002', defaultEmail: 'praveenkumarotm@mnj.com'),
    'praveen@mnj.com': (roleType: 'dept_head', empId: 'MN-TL1002', defaultEmail: 'praveenkumarotm@mnj.com'),
    'otm': (roleType: 'dept_head', empId: 'MN-TL1002', defaultEmail: 'praveenkumarotm@mnj.com'),
    'praveen': (roleType: 'dept_head', empId: 'MN-TL1002', defaultEmail: 'praveenkumarotm@mnj.com'),

    // 4. Online Sale Head (OSH) - Mr. K. Gokulakrishnan (Emp #6)
    '6': (roleType: 'employee', empId: '6', defaultEmail: 'gokulakrishnanosh@mnj.com'),
    'gokulakrishnanosh@mnj.com': (roleType: 'employee', empId: '6', defaultEmail: 'gokulakrishnanosh@mnj.com'),
    'gokulakrishnan@mnj.com': (roleType: 'employee', empId: '6', defaultEmail: 'gokulakrishnanosh@mnj.com'),
    'gokul@mnj.com': (roleType: 'employee', empId: '6', defaultEmail: 'gokulakrishnanosh@mnj.com'),
    'osh': (roleType: 'employee', empId: '6', defaultEmail: 'gokulakrishnanosh@mnj.com'),
    'gokul': (roleType: 'employee', empId: '6', defaultEmail: 'gokulakrishnanosh@mnj.com'),

    // 5. Chief Photographer & Video Editor (VPE) - Mr. Y. Aravinda Samy
    'ext-vpe': (roleType: 'employee', empId: 'EXT-VPE', defaultEmail: 'aravindasamyvpe@mnj.com'),
    'aravindasamyvpe@mnj.com': (roleType: 'employee', empId: 'EXT-VPE', defaultEmail: 'aravindasamyvpe@mnj.com'),
    'aravindasamy@mnj.com': (roleType: 'employee', empId: 'EXT-VPE', defaultEmail: 'aravindasamyvpe@mnj.com'),
    'aravind@mnj.com': (roleType: 'employee', empId: 'EXT-VPE', defaultEmail: 'aravindasamyvpe@mnj.com'),
    'vpe': (roleType: 'employee', empId: 'EXT-VPE', defaultEmail: 'aravindasamyvpe@mnj.com'),

    // 6. Assistant Photographer & Videographer (Ass.VPE) - Mrs. M. Mithra (Emp #33)
    '33': (roleType: 'employee', empId: '33', defaultEmail: 'mithraassvpe@mnj.com'),
    'mithraassvpe@mnj.com': (roleType: 'employee', empId: '33', defaultEmail: 'mithraassvpe@mnj.com'),
    'mithra@mnj.com': (roleType: 'employee', empId: '33', defaultEmail: 'mithraassvpe@mnj.com'),
    'assvpe': (roleType: 'employee', empId: '33', defaultEmail: 'mithraassvpe@mnj.com'),
    'ass.vpe': (roleType: 'employee', empId: '33', defaultEmail: 'mithraassvpe@mnj.com'),

    // 7. E-Commerce Executive (ECE) - Bernet Asha (Emp #73), Online team
    '73': (roleType: 'employee', empId: '73', defaultEmail: 'aashaece@mnj.com'),
    'aashaece@mnj.com': (roleType: 'employee', empId: '73', defaultEmail: 'aashaece@mnj.com'),
    // Old login and old id, kept so they still find Bernet Asha's record.
    'ext-ece': (roleType: 'employee', empId: '73', defaultEmail: 'aashaece@mnj.com'),
    'ece@mnj.com': (roleType: 'employee', empId: '73', defaultEmail: 'aashaece@mnj.com'),
    'ece': (roleType: 'employee', empId: '73', defaultEmail: 'aashaece@mnj.com'),

    // 8. Online Sale Person 1 (OS1) - Ms. Kaaviya (Emp #65)
    '65': (roleType: 'employee', empId: '65', defaultEmail: 'kaaviyaos1@mnj.com'),
    'kaaviyaos1@mnj.com': (roleType: 'employee', empId: '65', defaultEmail: 'kaaviyaos1@mnj.com'),
    'kaaviya@mnj.com': (roleType: 'employee', empId: '65', defaultEmail: 'kaaviyaos1@mnj.com'),
    'os1': (roleType: 'employee', empId: '65', defaultEmail: 'kaaviyaos1@mnj.com'),

    // 9. Online Sale Person 2 (OS2) - Ms. Nisha (Emp #67)
    '67': (roleType: 'employee', empId: '67', defaultEmail: 'nishaos2@mnj.com'),
    'nishaos2@mnj.com': (roleType: 'employee', empId: '67', defaultEmail: 'nishaos2@mnj.com'),
    'nisha@mnj.com': (roleType: 'employee', empId: '67', defaultEmail: 'nishaos2@mnj.com'),
    'os2': (roleType: 'employee', empId: '67', defaultEmail: 'nishaos2@mnj.com'),

    // 10. GTM Engineer (code AC) - Mr. J. Midhun Kumar
    'ext-ac': (roleType: 'employee', empId: 'EXT-AC', defaultEmail: 'midhunkumarac@mnj.com'),
    'midhunkumarac@mnj.com': (roleType: 'employee', empId: 'EXT-AC', defaultEmail: 'midhunkumarac@mnj.com'),
    'midhunkumar@mnj.com': (roleType: 'employee', empId: 'EXT-AC', defaultEmail: 'midhunkumarac@mnj.com'),
    'ac': (roleType: 'employee', empId: 'EXT-AC', defaultEmail: 'midhunkumarac@mnj.com'),
    'midhun': (roleType: 'employee', empId: 'EXT-AC', defaultEmail: 'midhunkumarac@mnj.com'),

    // 11. Online Support & Strategist (OSS) - Mr. Subash
    'ext-oss': (roleType: 'employee', empId: 'EXT-OSS', defaultEmail: 'subashoss@mnj.com'),
    'subashoss@mnj.com': (roleType: 'employee', empId: 'EXT-OSS', defaultEmail: 'subashoss@mnj.com'),
    'subash@mnj.com': (roleType: 'employee', empId: 'EXT-OSS', defaultEmail: 'subashoss@mnj.com'),
    'oss': (roleType: 'employee', empId: 'EXT-OSS', defaultEmail: 'subashoss@mnj.com'),
    'subash': (roleType: 'employee', empId: 'EXT-OSS', defaultEmail: 'subashoss@mnj.com'),

    // 12. Developer (DVP) - Mr. K.B. Eshwar
    'ext-dvp': (roleType: 'employee', empId: 'EXT-DVP', defaultEmail: 'eshwardvp@mnj.com'),
    'eshwardvp@mnj.com': (roleType: 'employee', empId: 'EXT-DVP', defaultEmail: 'eshwardvp@mnj.com'),
    'kbeshwar@mnj.com': (roleType: 'employee', empId: 'EXT-DVP', defaultEmail: 'eshwardvp@mnj.com'),
    'dvp': (roleType: 'employee', empId: 'EXT-DVP', defaultEmail: 'eshwardvp@mnj.com'),
    'eshwar': (roleType: 'employee', empId: 'EXT-DVP', defaultEmail: 'eshwardvp@mnj.com'),

    // 13. Content Creator (CC) - Mr. Sam Roy
    'ext-cc': (roleType: 'employee', empId: 'EXT-CC', defaultEmail: 'samroycc@mnj.com'),
    'samroycc@mnj.com': (roleType: 'employee', empId: 'EXT-CC', defaultEmail: 'samroycc@mnj.com'),
    'samroy@mnj.com': (roleType: 'employee', empId: 'EXT-CC', defaultEmail: 'samroycc@mnj.com'),
    'cc': (roleType: 'employee', empId: 'EXT-CC', defaultEmail: 'samroycc@mnj.com'),
    'sam': (roleType: 'employee', empId: 'EXT-CC', defaultEmail: 'samroycc@mnj.com'),
    'samroy': (roleType: 'employee', empId: 'EXT-CC', defaultEmail: 'samroycc@mnj.com'),
  };

  /// Dynamic login connecting Firebase Auth & Cloud Firestore
  /// Returns authenticated activeRole ('hr', 'team_lead', 'employee', 'ceo')
  /// Strictly validates credentials and throws Exception('Email / Password incorrect') on failure.
  Future<String> loginWithFirebase({required String email, required String password}) async {
    final cleanEmail = email.trim().toLowerCase();
    final cleanPass = password.trim();

    if (cleanEmail.isEmpty || cleanPass.isEmpty) {
      throw Exception('Email / Password incorrect');
    }

    // NOTE: session state (role / empId / isLoggedIn) must only change AFTER
    // authentication succeeds. Mutating it beforehand left a failed "Switch Role"
    // attempt impersonating the target account in memory.
    final reg = corporateRegistry[cleanEmail];

    // Authenticate through Firebase Auth and Cloud Firestore (S-01, S-02, S-03, S-04)
    final userProfile = await _firebaseEmployeeService.authenticateUser(emailOrId: cleanEmail, password: cleanPass);
    if (userProfile == null) {
      throw Exception('Email / Password incorrect');
    }

    final roleType = (userProfile['roleType'] ?? userProfile['role'] ?? 'employee').toString().toLowerCase();
    final empId = (userProfile['empId'] ?? reg?.empId ?? '').toString();

    // Never fall back to someone else's ID: a lead or HR whose record has
    // no staff ID would otherwise have been signed in as the OTM or as HR.
    if (empId.isEmpty && roleType != 'ceo') {
      await _firebaseEmployeeService.signOut();
      throw Exception('Your staff record has no staff ID yet. Please ask HR to fix it.');
    }
    final String newRole;
    final String newEmpId;
    if (roleType == 'hr') {
      if (empId == 'MN-CEO01') {
        await _firebaseEmployeeService.signOut();
        throw Exception('Your staff record has the wrong staff ID. Please ask HR to fix it.');
      }
      newRole = 'hr';
      newEmpId = empId;
    } else if (roleType == 'team_lead' || roleType == 'dept_head') {
      newRole = 'dept_head';
      newEmpId = empId;
    } else if (roleType == 'ceo' || empId == 'MN-CEO01') {
      newRole = 'ceo';
      newEmpId = 'MN-CEO01';
    } else {
      newRole = 'employee';
      newEmpId = empId;
    }

    // Switching to a different account: drop the previous user's in-memory data
    if (newEmpId != _activeEmpId) {
      _clearPerUserState();
    }
    _activeRole = newRole;
    _activeEmpId = newEmpId;
    _isLoggedIn = true;
    _resubscribeChats();
    _firebaseEmployeeService.ensureFirebaseAuthSession(cleanEmail, cleanPass);
    await loadEmployeeFourPillars(_activeEmpId);
    checkAndResetDailySops();
    _loadMutedChats();
    _loadMyTicks();
    // Same per-person start-up as a restored session: stamp the sender on
    // notices and register this phone for closed-app pushes right away.
    FirebaseEmployeeService.currentEmpId = _activeEmpId;
    PushNotificationService().registerPushToken(_activeEmpId);
    try {
      PushNotificationService().requestAllPriorPermissions(empId: _activeEmpId, empName: currentEmployee.name);
    } catch (_) {}
    notifyListeners();
    return _activeRole;
  }

  // --- EMPLOYEE PROFILE & CREDENTIALS ACTIONS ---

  /// Sets (or clears, with an empty string) an employee's profile photo.
  /// [avatar] is a small 150x150 PNG data URI produced by AvatarPicker.
  /// Returns null on success or an error message.
  Future<String?> updateEmployeeAvatar({required String empId, required String avatar}) async {
    final idx = _employees.indexWhere((e) => e.id == empId);
    if (idx == -1) return 'Employee profile not found.';
    final previous = _employees[idx];
    _employees[idx] = previous.copyWith(avatar: avatar);
    notifyListeners();
    try {
      await _firebaseEmployeeService.updateEmployeeProfileFields(
        empId: empId,
        fields: {'avatar': avatar},
        // Photo lives on the employee record only (not the login record).
        email: null,
        dept: previous.dept,
      );
      return null;
    } catch (e) {
      debugPrint('Firebase avatar update note: $e');
      _employees[idx] = previous;
      notifyListeners();
      return 'Could not save your photo. Check your connection and try again.';
    }
  }

  // ---- Checkpoint 4: profile details ----
  static String _phoneDigits(String phone) {
    var d = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (d.length == 12 && d.startsWith('91')) d = d.substring(2);
    if (d.length == 11 && d.startsWith('0')) d = d.substring(1);
    return d;
  }

  /// Parses YYYY-MM-DD or DD-MM-YYYY (also with "/").
  static DateTime? parseDob(String raw) {
    final t = raw.trim().replaceAll('/', '-');
    final a = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(t);
    final b = RegExp(r'^(\d{1,2})-(\d{1,2})-(\d{4})$').firstMatch(t);
    int? y, m, d;
    if (a != null) {
      y = int.parse(a.group(1)!);
      m = int.parse(a.group(2)!);
      d = int.parse(a.group(3)!);
    } else if (b != null) {
      d = int.parse(b.group(1)!);
      m = int.parse(b.group(2)!);
      y = int.parse(b.group(3)!);
    } else {
      return null;
    }
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    final date = DateTime(y, m, d);
    return date.month == m ? date : null;
  }

  /// Checks a phone number, date of birth and email. Returns the first
  /// problem or null. [exceptEmpId] is the person being edited.
  String? staffDetailsProblem({String? phone, String? dob, String? email, String? exceptEmpId}) {
    final others = _employees.where((e) => e.id != exceptEmpId).toList();
    if (phone != null && phone.trim().isNotEmpty) {
      final digits = _phoneDigits(phone);
      if (!RegExp(r'^[6-9]\d{9}$').hasMatch(digits)) {
        return 'Enter a valid 10-digit mobile number (it should start with 6, 7, 8 or 9).';
      }
      final clash = others.firstWhereOrNull((e) => _phoneDigits(e.phone) == digits);
      if (clash != null) return 'This mobile number is already used by ${clash.name}.';
    }
    if (dob != null && dob.trim().isNotEmpty) {
      final date = parseDob(dob);
      if (date == null) return 'Enter the date of birth as YYYY-MM-DD.';
      final now = DateTime.now();
      var age = now.year - date.year;
      if (now.month < date.month || (now.month == date.month && now.day < date.day)) age--;
      if (date.isAfter(now)) return 'Date of birth cannot be in the future.';
      if (age < 18) return 'Staff must be at least 18 years old. Check the date of birth.';
      if (age > 80) return 'Check the date of birth — that makes them over 80.';
    }
    if (email != null && email.trim().isNotEmpty) {
      final clean = email.trim().toLowerCase();
      if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(clean)) return 'Enter a valid email address.';
      final clash = others.firstWhereOrNull((e) => e.email.trim().toLowerCase() == clean);
      if (clash != null) return 'This email is already used by ${clash.name}.';
    }
    return null;
  }

  /// Updates personal details (Name, Phone, DOB, Relationship Status, Anniversary Date, Gender).
  /// Returns why the details were refused, or null when saved.
  Future<String?> updateEmployeePersonalDetails({
    required String empId,
    required String name,
    required String phone,
    required String dob,
    required String relationshipStatus,
    String? anniversaryDate,
    String? gender,
  }) async {
    final idx = _employees.indexWhere((e) => e.id == empId);
    if (idx == -1) return 'Employee profile not found.';
    if (name.trim().isEmpty) return 'Enter the name.';
    {
      final oldEmp = _employees[idx];
      final problem = staffDetailsProblem(
        phone: _phoneDigits(phone) == _phoneDigits(oldEmp.phone) ? null : phone,
        dob: dob.trim() == oldEmp.dob.trim() ? null : dob,
        exceptEmpId: empId,
      );
      if (problem != null) return problem;
      final newInitials = name
          .trim()
          .split(RegExp(r'\s+'))
          .map((e) => e.isNotEmpty ? e[0] : '')
          .take(2)
          .join('')
          .toUpperCase();
      final updatedInitials = newInitials.isNotEmpty ? newInitials : oldEmp.initials;
      final updatedGender = gender ?? oldEmp.gender;

      _employees[idx] = oldEmp.copyWith(
        name: name,
        initials: updatedInitials,
        phone: phone,
        dob: dob,
        relationshipStatus: relationshipStatus,
        anniversaryDate: relationshipStatus == 'Married' ? (anniversaryDate ?? '') : '',
        gender: updatedGender,
      );
      notifyListeners();
      checkAndDispatchCelebrations();

      try {
        await _firebaseEmployeeService.updateEmployeeProfileFields(
          empId: empId,
          fields: {
            'name': name,
            'initials': updatedInitials,
            'phone': phone,
            'dob': dob,
            'relationshipStatus': relationshipStatus,
            'anniversaryDate': relationshipStatus == 'Married' ? (anniversaryDate ?? '') : '',
            if (updatedGender.isNotEmpty) 'gender': updatedGender,
          },
          email: oldEmp.email,
        );
        checkAndDispatchCelebrations();
      } catch (e) {
        debugPrint('Firebase profile sync note: $e');
      }
    }
    return null;
  }

  /// Changes the signed-in user's own password after verifying the old one.
  Future<bool> changeEmployeePassword({
    required String empId,
    required String oldPassword,
    required String newPassword,
  }) async =>
      await changeEmployeePasswordWithReason(empId: empId, oldPassword: oldPassword, newPassword: newPassword) == null;

  /// Same as [changeEmployeePassword] but returns `null` on success or a
  /// specific, user-facing reason on failure.
  Future<String?> changeEmployeePasswordWithReason({
    required String empId,
    required String oldPassword,
    required String newPassword,
  }) async {
    final idx = _employees.indexWhere((e) => e.id == empId);
    if (idx == -1) return 'Employee profile not found.';
    final emp = _employees[idx];

    final user = FirebaseAuth.instance.currentUser;
    // Only the signed-in user may change their own password here.
    if (user == null ||
        user.email == null ||
        (emp.email.isNotEmpty && user.email!.toLowerCase() != emp.email.trim().toLowerCase())) {
      return 'You can only change your own password while signed in.';
    }
    try {
      final cred = EmailAuthProvider.credential(email: user.email!, password: oldPassword);
      await user.reauthenticateWithCredential(cred);
      await user.updatePassword(newPassword);
      _employees[idx] = emp.copyWith(password: '');
      notifyListeners();
      return null;
    } on FirebaseAuthException catch (e) {
      debugPrint('Firebase password update note: ${e.code}');
      switch (e.code) {
        case 'wrong-password':
        case 'invalid-credential':
          return 'Your current password is incorrect.';
        case 'weak-password':
          return 'The new password is too weak. Use at least 6 characters.';
        case 'too-many-requests':
          return 'Too many attempts. Please wait a few minutes and try again.';
        case 'network-request-failed':
          return 'Network error. Check your connection and try again.';
        case 'requires-recent-login':
          return 'Please log out and sign in again, then change your password.';
        default:
          return 'Could not change password (${e.code}).';
      }
    } catch (e) {
      debugPrint('Firebase password update note: $e');
      return 'Could not change password. Please try again.';
    }
  }

  /// HR or CEO triggers a password reset for another employee.
  ///
  /// The Firebase client SDK can only change the password of the account that
  /// is currently signed in, so we must never call `updatePassword` here (it
  /// used to overwrite the HR/CEO's OWN password). Instead a Firebase password
  /// reset link is emailed to the employee. Returns `null` on success or a
  /// human-readable error message.
  Future<String?> adminResetEmployeePassword({required String empId}) async {
    if (!isCeo && !isHr) {
      return 'Only HR and CEO can reset staff passwords.';
    }
    final emp = _employees.firstWhereOrNull((e) => e.id == empId);
    if (emp == null) return 'Employee not found.';
    final email = emp.email.trim().toLowerCase();
    if (!email.contains('@')) {
      return '${emp.name} has no login email on file.';
    }
    try {
      await _firebaseEmployeeService.sendPasswordResetEmail(email);
      return null;
    } catch (e) {
      debugPrint('Admin reset password note: $e');
      return 'Could not send reset link: ${e.toString().replaceFirst('Exception: ', '')}';
    }
  }

  /// Update employee role code, designation, department, and granular RBAC permissions
  Future<void> updateEmployeeRoleAndAccess({
    required String employeeId,
    required String newRoleCode,
    required String newRoleType,
    required String newRole,
    required String newDept,
    required RolePermissions permissions,
  }) async {
    // Security check: Protect CEO from lockout
    if (employeeId.toUpperCase() == 'MN-CEO01') {
      if (!permissions.canAccessCeoSuite || !permissions.canManageRoles) {
        throw ArgumentError('Cannot revoke CEO Suite or Role Management from Executive CEO.');
      }
    }

    // One team lead per team.
    if (newRoleType == 'team_lead' || newRoleType == 'dept_head') {
      final conflict = teamLeadConflict(dept: newDept, exceptEmpId: employeeId);
      if (conflict != null) throw ArgumentError(conflict);
    }

    final index = _employees.indexWhere((e) => e.id.toLowerCase() == employeeId.toLowerCase());
    Employee? before;
    Employee? updated;
    if (index != -1) {
      before = _employees[index];
      updated = before.copyWith(
        role: newRole,
        dept: newDept,
        roleType: newRoleType,
        roleCode: newRoleCode,
        permissions: permissions,
      );
      _employees[index] = updated;
    }

    // Persist to Cloud Firestore
    try {
      // Department or role changed: move the record and update the sign-in role.
      if (before != null &&
          updated != null &&
          (Employee.normalizeDept(before.dept) != Employee.normalizeDept(newDept) || before.roleType != newRoleType)) {
        await _firebaseEmployeeService.saveEmployee(updated, previousDept: before.dept);
      }
      await _firebaseEmployeeService.updateEmployeeRoleAndPermissions(
        employeeId: employeeId,
        newRoleCode: newRoleCode,
        newRoleType: newRoleType,
        newRole: newRole,
        newDept: newDept,
        permissions: permissions,
      );
    } catch (e) {
      debugPrint('updateEmployeeRoleAndAccess error: $e');
    }

    notifyListeners();
  }

  // --- ABSENTEEISM & TL TASK CONTINUITY ACTIONS ---

  /// Shift an absent staff member's task to next day
  void shiftTaskToNextDay(String taskId) {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx != -1) {
      final t = _tasks[idx];
      _tasks[idx] = t.copyWith(due: 'Tomorrow 11:00 AM', status: 'postponed');
      _syncTask(_tasks[idx]);
      _notificationMessage = 'Task "${t.title}" shifted to tomorrow by Team Lead.';
      notifyListeners();
    }
  }

  /// Reassign an absent staff member's task to another team member
  void reassignTask({
    required String taskId,
    required String newEmpId,
    String? assignedByName,
    String? assignedByRole,
  }) {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx != -1) {
      final t = _tasks[idx];
      final prevEmp =
          _employees.firstWhereOrNull((e) => e.id == t.empId) ?? Employee.simple(id: t.empId, name: t.empId, role: '');
      final newEmp = _employees.firstWhereOrNull((e) => e.id == newEmpId);
      if (newEmp == null) return;

      final byName = assignedByName ?? 'TL / Manager';
      final byRole = assignedByRole ?? _activeRole;

      _tasks[idx] = t.copyWith(
        empId: newEmpId,
        assignedByName: 'Reallocated from ${prevEmp.name} (Absent) by $byName',
        assignedByRole: byRole,
        status: 'pending',
      );
      _syncTask(_tasks[idx]);
      _notificationMessage = 'Task "${t.title}" reallocated to ${newEmp.name} successfully.';

      final notif = CompanyNotification(
        id: 'NOTIF-REASSIGN-${DateTime.now().millisecondsSinceEpoch}',
        title: 'Task Reallocated to You: ${t.title}',
        content: '$byName ($byRole) reallocated: "${t.title}" from ${prevEmp.name} (Absent) to you.',
        type: CompanyNotificationType.broadcastNotice,
        timestamp: DateTime.now(),
        senderName: byName,
        senderRole: byRole,
        isRead: false,
        targetEmpIds: [newEmpId],
      );
      _companyNotifications.insert(0, notif);
      _notifiedCompanyNotifIds.add(notif.id);
      _firebaseEmployeeService.saveCompanyNotification(notif).catchError((err) {
        debugPrint('Firestore save reassign notif note: $err');
      });
      notifyListeners();
    }
  }

  /// Batch reassign all pending tasks of an absent staff member to another colleague
  void batchReassignAbsentTasks({
    required String fromEmpId,
    required String toEmpId,
    String? authorizedByName,
    String? authorizedByRole,
  }) {
    final fromEmp =
        _employees.firstWhereOrNull((e) => e.id == fromEmpId) ??
        Employee.simple(id: fromEmpId, name: fromEmpId, role: '');
    final toEmp = _employees.firstWhereOrNull((e) => e.id == toEmpId);
    if (toEmp == null) return;
    final byName = authorizedByName ?? 'Manager';
    final byRole = authorizedByRole ?? _activeRole;

    int count = 0;
    for (int i = 0; i < _tasks.length; i++) {
      if (_tasks[i].empId == fromEmpId && _tasks[i].status == 'pending') {
        _tasks[i] = _tasks[i].copyWith(
          empId: toEmpId,
          assignedByName: 'Reallocated from ${fromEmp.name} (Absent) by $byName',
          assignedByRole: byRole,
        );
        _syncTask(_tasks[i]);
        count++;
      }
    }
    _notificationMessage = '$count tasks reallocated from ${fromEmp.name} to ${toEmp.name}.';

    if (count > 0) {
      final notif = CompanyNotification(
        id: 'NOTIF-BATCH-${DateTime.now().millisecondsSinceEpoch}',
        title: '$count Tasks Reallocated to You',
        content: '$byName ($byRole) reallocated all $count pending tasks from ${fromEmp.name} (Absent) to you.',
        type: CompanyNotificationType.broadcastNotice,
        timestamp: DateTime.now(),
        senderName: byName,
        senderRole: byRole,
        isRead: false,
        targetEmpIds: [toEmpId],
      );
      _companyNotifications.insert(0, notif);
      _notifiedCompanyNotifIds.add(notif.id);
      _firebaseEmployeeService.saveCompanyNotification(notif).catchError((err) {
        debugPrint('Firestore save reassign notif note: $err');
      });
    }

    notifyListeners();
  }

  String? _lastLoadedEmpId;

  /// Load real-time 4-Pillars for the logged-in employee from Firestore
  Future<void> loadEmployeeFourPillars(String empId) async {
    if (_lastLoadedEmpId != empId) {
      // Category 1, Item 3: Reset in-memory buffers to prevent cross-account state leakage
      _userHeightCm = 0.0;
      _userWeightKg = 0.0;
      _healthOnboarded = false;
      _dailyFoodLogs = [];
      _dailyWorkoutLogs = [];
      _familyActivityLogs = [];
      _originalDocuments = _employeeDocuments[empId] ?? [];
      _lastLoadedEmpId = empId;
    }
    checkAndResetDailySops();
    try {
      final pillars = await _firebaseEmployeeService.loadEmployeePillars(empId);
      // A newer account switch happened while this load was in flight: drop
      // the stale result instead of writing it into the new user's session.
      if (empId != _activeEmpId && _activeEmpId.isNotEmpty) return;
      if (pillars != null) {
        // 1. Health Pillar
        if (pillars['health'] is Map) {
          final h = Map<String, dynamic>.from(pillars['health'] as Map);
          _userHeightCm = (h['heightCm'] as num?)?.toDouble() ?? _userHeightCm;
          _userWeightKg = (h['weightKg'] as num?)?.toDouble() ?? _userWeightKg;
          _healthOnboarded = h['onboarded'] as bool? ?? _healthOnboarded;
          if (h['dailyCalorieTarget'] != null) {
            _dailyCalorieTarget = (h['dailyCalorieTarget'] as num?)?.toDouble();
          }
          if (h['dailyStepGoal'] != null) {
            _dailyStepGoal = (h['dailyStepGoal'] as num).toInt();
          }
          if (h['dailySteps'] is Map) {
            _dailyStepsMap = (h['dailySteps'] as Map).map((k, v) => MapEntry(k.toString(), (v as num).toInt()));
          }
          if (h['dailyWater'] is Map) {
            _waterGlasses = (h['dailyWater'] as Map).map((k, v) => MapEntry(k.toString(), (v as num).toInt()));
          }
          if (h['waterGoalGlasses'] is num) {
            _waterGoalGlasses = (h['waterGoalGlasses'] as num).toInt().clamp(1, 30);
          }
          if (h['sleepGoalMinutes'] is num) {
            _sleepGoalMinutes = (h['sleepGoalMinutes'] as num).toInt().clamp(60, 14 * 60);
          }
          if (h['dailySleepTimes'] is Map) {
            _sleepTimes = (h['dailySleepTimes'] as Map).map((k, v) => MapEntry(k.toString(), v.toString()));
          }
          if (h['dailySleepMinutes'] is Map) {
            _sleepMinutes = (h['dailySleepMinutes'] as Map).map((k, v) => MapEntry(k.toString(), (v as num).toInt()));
          }
          if (h['dailyStepsSource'] is Map) {
            _stepSources = (h['dailyStepsSource'] as Map).map((k, v) => MapEntry(k.toString(), v.toString()));
          }
        }
        if (pillars['socialGoals'] is Map) {
          final g = Map<String, dynamic>.from(pillars['socialGoals'] as Map);
          _socialAmountGoal = (g['amount'] as num?)?.toDouble() ?? _socialAmountGoal;
          _socialAmountPeriod = g['amountPeriod'] == 'day' ? 'day' : 'month';
          _socialCountGoal = (g['count'] as num?)?.toInt() ?? _socialCountGoal;
          _socialCountPeriod = g['countPeriod'] == 'day' ? 'day' : 'month';
        }
        if (pillars['meals'] is List) {
          _dailyFoodLogs = (pillars['meals'] as List)
              .map((m) => FoodLogItem.fromMap(Map<String, dynamic>.from(m as Map)))
              .toList();
        }
        if (pillars['workouts'] is List) {
          _dailyWorkoutLogs = (pillars['workouts'] as List)
              .map((w) => WorkoutLogItem.fromMap(Map<String, dynamic>.from(w as Map)))
              .toList();
        }

        // 2. Family Pillar
        if (pillars['family'] is List) {
          _familyActivityLogs = (pillars['family'] as List)
              .map((f) => FamilyActivityItem.fromMap(Map<String, dynamic>.from(f as Map)))
              .toList();
        }

        // 3. Profile Pillar (Original Documents Custody)
        if (pillars['documents'] is List && (pillars['documents'] as List).isNotEmpty) {
          final loadedDocs = (pillars['documents'] as List)
              .map((d) => OriginalDocumentItem.fromMap(Map<String, dynamic>.from(d as Map)))
              .toList();
          _employeeDocuments[empId] = loadedDocs;
          if (empId == _activeEmpId) {
            _originalDocuments = loadedDocs;
          }
        } else {
          _employeeDocuments.putIfAbsent(empId, () => []);
          if (empId == _activeEmpId) {
            _originalDocuments = _employeeDocuments[empId]!;
          }
        }

        // 4. Attendance Pillar Punches
        if (pillars['attendance'] is List) {
          final loadedPunches = (pillars['attendance'] as List)
              .map((p) => AttendancePunchRecord.fromJson(Map<String, dynamic>.from(p as Map)))
              .toList();
          for (final p in loadedPunches) {
            if (!_attendancePunches.any((existing) => existing.id == p.id)) {
              _attendancePunches.insert(0, p);
            }
          }
        }

        // 5. Grooming Audits
        if (pillars['grooming'] is List) {
          final loadedGrooming = (pillars['grooming'] as List)
              .map((g) => GroomingAuditItem.fromMap(Map<String, dynamic>.from(g as Map)))
              .toList();
          for (final g in loadedGrooming) {
            _groomingAudits.removeWhere((existing) => existing.id == g.id);
            _groomingAudits.insert(0, g);
          }
        }

        // 6. Sales Records
        if (pillars['sales'] is List) {
          final loadedSales = (pillars['sales'] as List)
              .map((s) => SalesRecord.fromMap(Map<String, dynamic>.from(s as Map)))
              .toList();
          for (final s in loadedSales) {
            _salesRecords.removeWhere((existing) => existing.id == s.id);
            _salesRecords.insert(0, s);
          }
        }

        // 7. Permission Records
        if (pillars['permissions'] is List) {
          final loadedPerms = (pillars['permissions'] as List)
              .map((p) => PermissionRecord.fromMap(Map<String, dynamic>.from(p as Map)))
              .toList();
          for (final p in loadedPerms) {
            _permissionRecords.removeWhere((existing) => existing.id == p.id);
            _permissionRecords.insert(0, p);
          }
        }

        // 8. Emergency Medical Leaves
        if (pillars['medicalLeaves'] is List) {
          final loadedMed = (pillars['medicalLeaves'] as List)
              .map((m) => MedicalLeaveRecord.fromMap(Map<String, dynamic>.from(m as Map)))
              .toList();
          for (final m in loadedMed) {
            _medicalLeaveRecords.removeWhere((existing) => existing.id == m.id);
            _medicalLeaveRecords.insert(0, m);
          }
        }

        // Sync calculated holistic score to Cloud Firestore
        _firebaseEmployeeService.saveEmployeePillar(
          empId: empId,
          pillarKey: 'holisticStatus',
          data: {
            'score': holisticEquilibriumScore,
            'tierName': holisticTierName,
            'pillar1Health': pillar1HealthScore,
            'pillar2Family': pillar2FamilyScore,
            'pillar3Profile': pillar3ProfileScore,
            'pillar4Attendance': pillar4AttendanceScore,
            'lastCalculated': DateTime.now().toIso8601String(),
          },
        );

        notifyListeners();
      }

      // Ensure fallback defaults if Firestore had no record or missing fields
      if (_originalDocuments.isEmpty) {
        _originalDocuments = _employeeDocuments[empId] ?? [];
      }
      if (_userHeightCm <= 0 || _userWeightKg <= 0) {
        try {
          final prefs = await SharedPreferences.getInstance();
          final savedH = prefs.getDouble('health_height_$empId');
          final savedW = prefs.getDouble('health_weight_$empId');
          final savedOnb = prefs.getBool('health_onboarded_$empId');
          final savedGoal = prefs.getInt('health_step_goal_$empId');
          if (savedGoal != null && savedGoal > 0) {
            _dailyStepGoal = savedGoal;
          }
          if (savedH != null && savedW != null && savedH > 0 && savedW > 0) {
            _userHeightCm = savedH;
            _userWeightKg = savedW;
            _healthOnboarded = savedOnb ?? true;
          }
        } catch (_) {}
      }
      notifyListeners();
    } catch (e) {
      debugPrint('Firestore loadEmployeeFourPillars note: $e');
    }
    // Approvers also need everyone else's pending permission / leave requests.
    if (empId == _activeEmpId) {
      loadAllStaffLeaveRecords();
      syncPersonalNotes();
    }
  }

  /// Leadership Inspection (CEO & HR): Load live 4-Pillars input data for any employee
  Future<Map<String, dynamic>> loadEmployeePillarsForInspection(String empId) async {
    final now = DateTime.now();
    // If the active user is the inspected employee, return live data from provider
    if (empId == _activeEmpId) {
      return {
        'health': {
          'heightCm': _userHeightCm,
          'weightKg': _userWeightKg,
          'bmi': currentBmi,
          'bmiCategory': bmiCategory,
          'dailyCalorieTarget': _dailyCalorieTarget,
          'todayCalories': getCaloriesConsumedForDate(now),
          'dailyStepGoal': _dailyStepGoal,
          'todaySteps': getStepsForDate(now),
          'dailySteps': Map<String, int>.from(_dailyStepsMap),
          'waterIntakeMl': 0,
          'meals': List<FoodLogItem>.from(_dailyFoodLogs),
          'workouts': List<WorkoutLogItem>.from(_dailyWorkoutLogs),
          'workoutMinutesToday': totalWorkoutMinutes,
        },
        'family': {
          'activities': List<FamilyActivityItem>.from(_familyActivityLogs),
          'totalFamilyHoursToday': totalFamilyHoursToday,
          'totalFriendsHoursToday': totalFriendsHoursToday,
          'totalSocialHoursToday': totalFamilyHoursToday + totalFriendsHoursToday,
        },
      };
    }

    // Otherwise, fetch from Firestore for that specific employee
    try {
      final pillars = await _firebaseEmployeeService.loadEmployeePillars(empId);
      final healthMap = (pillars != null && pillars['health'] is Map)
          ? Map<String, dynamic>.from(pillars['health'] as Map)
          : <String, dynamic>{};

      final double hCm = (healthMap['heightCm'] as num?)?.toDouble() ?? 0.0;
      final double wKg = (healthMap['weightKg'] as num?)?.toDouble() ?? 0.0;
      final double bmi = (hCm > 0 && wKg > 0) ? (wKg / ((hCm / 100.0) * (hCm / 100.0))) : 0.0;
      final String bCategory = bmi <= 0
          ? 'Not Calibrated'
          : (bmi < 18.5 ? 'Underweight' : (bmi < 25.0 ? 'Healthy (Ideal)' : (bmi < 30.0 ? 'Overweight' : 'Obese')));

      final mealsList = (pillars != null && pillars['meals'] is List)
          ? (pillars['meals'] as List).map((m) => FoodLogItem.fromMap(Map<String, dynamic>.from(m as Map))).toList()
          : <FoodLogItem>[];

      final workoutsList = (pillars != null && pillars['workouts'] is List)
          ? (pillars['workouts'] as List)
                .map((w) => WorkoutLogItem.fromMap(Map<String, dynamic>.from(w as Map)))
                .toList()
          : <WorkoutLogItem>[];

      final familyList = (pillars != null && pillars['family'] is List)
          ? (pillars['family'] as List)
                .map((f) => FamilyActivityItem.fromMap(Map<String, dynamic>.from(f as Map)))
                .toList()
          : <FamilyActivityItem>[];

      final now = DateTime.now();
      bool isToday(DateTime d) => d.year == now.year && d.month == now.month && d.day == now.day;

      final todayMeals = mealsList.where((m) => isToday(m.timestamp)).toList();
      final double todayCalories = todayMeals.fold(0.0, (sum, m) => sum + m.calories);

      final todayWorkouts = workoutsList.where((w) => isToday(w.timestamp)).toList();
      final int workoutMins = todayWorkouts.fold(0, (sum, w) => sum + w.durationMinutes);

      final todayFamily = familyList.where((f) => isToday(f.timestamp) && f.category == 'Family').toList();
      final double familyHoursToday = todayFamily.fold(0.0, (sum, f) => sum + f.hoursSpent);

      final todayFriends = familyList.where((f) => isToday(f.timestamp) && f.category != 'Family').toList();
      final double friendsHoursToday = todayFriends.fold(0.0, (sum, f) => sum + f.hoursSpent);

      final todayKey = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      int todaySteps = 0;
      final dailySteps = <String, int>{};
      if (healthMap['dailySteps'] is Map) {
        final stepsMap = Map<String, dynamic>.from(healthMap['dailySteps'] as Map);
        todaySteps = (stepsMap[todayKey] as num?)?.toInt() ?? 0;
        stepsMap.forEach((k, v) {
          if (v is num) dailySteps[k] = v.toInt();
        });
      }

      return {
        'health': {
          'heightCm': hCm,
          'weightKg': wKg,
          'bmi': bmi,
          'bmiCategory': bCategory,
          'dailyCalorieTarget': (healthMap['dailyCalorieTarget'] as num?)?.toDouble(),
          'todayCalories': todayCalories,
          'dailyStepGoal': (healthMap['dailyStepGoal'] as num?)?.toInt() ?? 10000,
          'todaySteps': todaySteps,
          'dailySteps': dailySteps,
          'waterIntakeMl': (healthMap['waterIntakeMl'] as num?)?.toInt() ?? 0,
          'meals': mealsList,
          'workouts': workoutsList,
          'workoutMinutesToday': workoutMins,
        },
        'family': {
          'activities': familyList,
          'totalFamilyHoursToday': familyHoursToday,
          'totalFriendsHoursToday': friendsHoursToday,
          'totalSocialHoursToday': familyHoursToday + friendsHoursToday,
        },
      };
    } catch (e) {
      debugPrint('loadEmployeePillarsForInspection error: $e');
      return {
        'health': {
          'heightCm': 0.0,
          'weightKg': 0.0,
          'bmi': 0.0,
          'bmiCategory': 'Not Calibrated',
          'dailyCalorieTarget': null,
          'todayCalories': 0.0,
          'dailyStepGoal': 10000,
          'todaySteps': 0,
          'waterIntakeMl': 0,
          'meals': <FoodLogItem>[],
          'workouts': <WorkoutLogItem>[],
          'workoutMinutesToday': 0,
        },
        'family': {
          'activities': <FamilyActivityItem>[],
          'totalFamilyHoursToday': 0.0,
          'totalFriendsHoursToday': 0.0,
          'totalSocialHoursToday': 0.0,
        },
      };
    }
  }

  // Family & Harmony Pillar 2 Actions
  void addFamilyActivity({
    required String activityName,
    required String category,
    String subCategory = 'General',
    required double hoursSpent,
    String iconEmoji = '❤️',
    String? notes,
    String? imageUrl,
    DateTime? date,
  }) {
    final now = DateTime.now();
    final entryDate = date != null ? DateTime(date.year, date.month, date.day, now.hour, now.minute) : now;
    final timeStr =
        '${entryDate.day} ${_monthName(entryDate.month)} ${entryDate.year}, ${entryDate.hour % 12 == 0 ? 12 : entryDate.hour % 12}:${entryDate.minute.toString().padLeft(2, '0')} ${entryDate.hour >= 12 ? 'PM' : 'AM'}';
    _familyActivityLogs.insert(
      0,
      FamilyActivityItem(
        id: 'FAM-${DateTime.now().microsecondsSinceEpoch}',
        activityName: activityName,
        category: category,
        subCategory: subCategory,
        hoursSpent: hoursSpent,
        iconEmoji: iconEmoji,
        notes: notes,
        imageUrl: imageUrl,
        timestamp: entryDate,
        timeString: timeStr,
      ),
    );
    notifyListeners();

    _firebaseEmployeeService.saveEmployeePillar(
      empId: _activeEmpId,
      pillarKey: 'family',
      data: _familyActivityLogs.map((e) => e.toMap()).toList(),
    );
  }

  void deleteFamilyActivity(String id) {
    final cleanId = id.trim();
    _familyActivityLogs.removeWhere((a) => a.id.trim() == cleanId);
    notifyListeners();

    _firebaseEmployeeService.saveEmployeePillar(
      empId: _activeEmpId,
      pillarKey: 'family',
      data: _familyActivityLogs.map((e) => e.toMap()).toList(),
    );
  }

  void deleteFamilyActivityItem(FamilyActivityItem item) {
    final cleanId = item.id.trim();
    int targetIndex = _familyActivityLogs.indexWhere(
      (a) =>
          identical(a, item) ||
          (cleanId.isNotEmpty && a.id.trim() == cleanId) ||
          (a.activityName.trim().toLowerCase() == item.activityName.trim().toLowerCase() &&
              (a.hoursSpent - item.hoursSpent).abs() < 0.05 &&
              _isSameDayDate(a.timestamp, item.timestamp)),
    );

    if (targetIndex != -1) {
      _familyActivityLogs.removeAt(targetIndex);
    } else if (cleanId.isNotEmpty) {
      _familyActivityLogs.removeWhere((a) => a.id.trim() == cleanId);
    } else {
      // Fallback: match by name and hours
      final fallbackIdx = _familyActivityLogs.indexWhere(
        (a) =>
            a.activityName.trim().toLowerCase() == item.activityName.trim().toLowerCase() &&
            (a.hoursSpent - item.hoursSpent).abs() < 0.05,
      );
      if (fallbackIdx != -1) {
        _familyActivityLogs.removeAt(fallbackIdx);
      }
    }
    notifyListeners();

    _firebaseEmployeeService.saveEmployeePillar(
      empId: _activeEmpId,
      pillarKey: 'family',
      data: _familyActivityLogs.map((e) => e.toMap()).toList(),
    );
  }

  void resetFamilyHoursForDate(DateTime date) {
    _familyActivityLogs.removeWhere((a) => _isSameDayDate(a.timestamp, date));
    notifyListeners();

    _firebaseEmployeeService.saveEmployeePillar(
      empId: _activeEmpId,
      pillarKey: 'family',
      data: _familyActivityLogs.map((e) => e.toMap()).toList(),
    );
  }

  DateTime? _lastPunchRecordedAt;
  bool _isPunching = false;

  // Attendance Pillar 4 Actions: eSSL Biometric Communication
  bool recordThumbImpressionPunch({
    required AttendancePunchType punchType,
    AttendanceVerifyMethod verifyMethod = AttendanceVerifyMethod.thumbImpression,
    String? empId,
  }) {
    final now = DateTime.now();

    // Category 4, Item 14: Debounce throttle (3 seconds)
    if (_isPunching || (_lastPunchRecordedAt != null && now.difference(_lastPunchRecordedAt!).inSeconds < 3)) {
      debugPrint('Punch ignored: debounced within 3 seconds');
      return false;
    }

    final targetId = empId ?? _activeEmpId;

    // Category 2, Item 9: Defense against client-side device clock rollback
    DateTime verifiedTime = now;
    if (_attendancePunches.isNotEmpty) {
      final latestPunchTime = _attendancePunches.map((p) => p.timestamp).reduce((a, b) => a.isAfter(b) ? a : b);
      if (verifiedTime.isBefore(latestPunchTime)) {
        debugPrint('Warning: Device clock rollback detected ($verifiedTime < $latestPunchTime). Adjusting timestamp.');
        verifiedTime = latestPunchTime.add(const Duration(seconds: 1));
      }
    }

    // Category 4: Robust Punch Sequence Validation for target employee
    final todayEmpPunches =
        _attendancePunches
            .where(
              (p) =>
                  p.enrollNumber == targetId &&
                  p.timestamp.year == now.year &&
                  p.timestamp.month == now.month &&
                  p.timestamp.day == now.day,
            )
            .toList()
          ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

    final hasLogin = todayEmpPunches.any((p) => p.punchType == AttendancePunchType.login);
    final hasLogout = todayEmpPunches.any((p) => p.punchType == AttendancePunchType.logout);

    final recentLunchOut = todayEmpPunches.where((p) => p.punchType == AttendancePunchType.breakOut).toList();
    final recentLunchIn = todayEmpPunches.where((p) => p.punchType == AttendancePunchType.breakIn).toList();
    final isCurrentlyOnLunch =
        recentLunchOut.isNotEmpty &&
        (recentLunchIn.isEmpty || recentLunchOut.first.timestamp.isAfter(recentLunchIn.first.timestamp));

    if (punchType == AttendancePunchType.login && hasLogin) {
      _notificationMessage = 'Work Login already recorded for today.';
      notifyListeners();
      return false;
    }
    if (punchType == AttendancePunchType.logout) {
      if (!hasLogin) {
        _notificationMessage = 'Cannot record Logout: No Work Login punch found for today.';
        notifyListeners();
        return false;
      }
      if (hasLogout) {
        _notificationMessage = 'Work Logout already recorded for today.';
        notifyListeners();
        return false;
      }
    }
    if (punchType == AttendancePunchType.breakOut) {
      if (!hasLogin) {
        _notificationMessage = 'Cannot start Lunch Break: You have not punched in for work yet.';
        notifyListeners();
        return false;
      }
      if (hasLogout) {
        _notificationMessage = 'Cannot start Lunch Break: Already punched out for the day.';
        notifyListeners();
        return false;
      }
      if (isCurrentlyOnLunch) {
        _notificationMessage = 'Already on Lunch Break.';
        notifyListeners();
        return false;
      }
    }
    if (punchType == AttendancePunchType.breakIn) {
      if (!hasLogin) {
        _notificationMessage = 'Cannot record Lunch In: No Work Login punch found.';
        notifyListeners();
        return false;
      }
      if (!isCurrentlyOnLunch) {
        _notificationMessage = 'Cannot record Lunch In: You are not currently on Lunch Break.';
        notifyListeners();
        return false;
      }
    }

    // Debounce duplicate rapid punch: ignore identical punchType within 5 seconds
    final lastPunchForEmp = _attendancePunches.where((p) => p.enrollNumber == targetId).firstOrNull;
    if (lastPunchForEmp != null &&
        lastPunchForEmp.punchType == punchType &&
        verifiedTime.difference(lastPunchForEmp.timestamp).inSeconds.abs() < 5) {
      debugPrint('Debounced duplicate punch: $punchType within 5s');
      _notificationMessage = 'Punch already recorded just now.';
      notifyListeners();
      return false;
    }

    _isPunching = true;
    _lastPunchRecordedAt = now;

    final newPunch = AttendancePunchRecord(
      id: 'PUNCH-${verifiedTime.millisecondsSinceEpoch}',
      enrollNumber: targetId,
      timestamp: verifiedTime,
      punchType: punchType,
      verifyMethod: verifyMethod,
      terminalIp: _esslConfig.deviceIp,
      terminalName: _esslConfig.modelName,
    );

    _attendancePunches.insert(0, newPunch);
    OfflineSyncService.enqueuePunch(newPunch);
    _esslConfig = _esslConfig.copyWith(lastSyncTime: verifiedTime, totalDeviceLogs: _esslConfig.totalDeviceLogs + 1);
    notifyListeners();

    _firebaseEmployeeService
        .saveEmployeePillar(
          empId: targetId,
          pillarKey: 'attendance',
          data: _attendancePunches.where((p) => p.enrollNumber == targetId).map((p) => p.toJson()).toList(),
        )
        .then((_) {
          OfflineSyncService.removePendingPunch(newPunch.id);
        })
        .catchError((err) {
          debugPrint('Punch saved locally to offline queue, pending sync: $err');
        });

    // Asynchronously notify bridge server if active
    _pushPunchToBridgeServer(newPunch);
    _isPunching = false;
    return true;
  }

  void _pushPunchToBridgeServer(AttendancePunchRecord punch) async {
    final candidateUrls = ['http://127.0.0.1:5055/api/attendance/punch', 'http://10.0.2.2:5055/api/attendance/punch'];
    for (final url in candidateUrls) {
      try {
        await http
            .post(Uri.parse(url), headers: {'Content-Type': 'application/json'}, body: jsonEncode(punch.toJson()))
            .timeout(const Duration(milliseconds: 1000));
        break;
      } catch (_) {}
    }
  }

  /// Reads today's punches from the eSSL bridge on the office network.
  /// Returns how many new punches came in, or null when no device answered
  /// (then nothing is marked as synced).
  Future<int?> syncFromEsslDevice() async {
    // Attempt global roster sync first, then fallback to single employee
    final candidateUrls = [
      'http://127.0.0.1:5055/api/attendance/summary/today',
      'http://127.0.0.1:5055/api/attendance/today?empId=$_activeEmpId',
      'http://10.0.2.2:5055/api/attendance/summary/today',
      'http://10.0.2.2:5055/api/attendance/today?empId=$_activeEmpId',
      'http://${_esslConfig.deviceIp}:5055/api/attendance/summary/today',
    ];

    int? added;
    for (final url in candidateUrls) {
      try {
        final res = await http.get(Uri.parse(url)).timeout(const Duration(milliseconds: 1200));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body);
          if (data['punches'] is List) {
            final List punchList = data['punches'];
            final loaded = punchList
                .map((item) => AttendancePunchRecord.fromJson(item as Map<String, dynamic>))
                .toList();
            added = 0;
            for (final p in loaded) {
              if (!_attendancePunches.any((existing) => existing.id == p.id)) {
                _attendancePunches.insert(0, p);
                added = added! + 1;
              }
            }
            break;
          }
        }
      } catch (_) {
        // Fallback safely to current records
      }
    }

    // Only a device that answered counts as connected / synced.
    _esslConfig = added == null
        ? _esslConfig.copyWith(isConnected: false)
        : _esslConfig.copyWith(lastSyncTime: DateTime.now(), isConnected: true);
    notifyListeners();
    return added;
  }

  /// Universal data refresh across local cache, Firestore, and device punch state
  /// After the CEO deletes company activity data on the server, drop this
  /// phone's cached copies so removed items do not linger on screen.
  Future<void> clearLocalActivityAfterWipe() async {
    _companyNotifications.clear();
    _socialCauses.clear();
    _chatMessages = [];
    _personalNotes = [];
    _onlineOrders = [];
    _tasks.removeWhere((t) => !t.isDefaultSop);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_chatsStorageKey);
      await prefs.remove(_personalNotesStorageKey);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> refreshAllData() async {
    checkAndResetDailySops();
    await _loadOfflineCacheAndFlushPending();
    if (_activeEmpId.isNotEmpty) {
      _lastLoadedEmpId = null;
      await loadEmployeeFourPillars(_activeEmpId);
    }
    try {
      await syncFromEsslDevice();
    } catch (_) {}
    notifyListeners();
  }

  void updateEsslConfig({String? ip, int? port, int? machineNumber, String? modelName}) {
    _esslConfig = _esslConfig.copyWith(deviceIp: ip, port: port, machineNumber: machineNumber, modelName: modelName);
    notifyListeners();
  }

  void resetTodayAttendance() {
    final now = DateTime.now();
    _attendancePunches.removeWhere(
      (p) =>
          p.enrollNumber == _activeEmpId &&
          p.timestamp.year == now.year &&
          p.timestamp.month == now.month &&
          p.timestamp.day == now.day,
    );
    notifyListeners();
  }

  // Profile Pillar 3 Actions: Original Documents Custody (Per-Employee Scoped)
  void addOriginalDocument({
    String? targetEmpId,
    required String title,
    required String category,
    String certificateNumber = 'N/A',
    DocumentSubmissionStatus status = DocumentSubmissionStatus.submitted,
    String? submissionDate,
    String vaultLockerRef = '',
    bool isMandatory = true,
    String iconEmoji = '📜',
    String? remarks,
  }) {
    final effectiveEmpId = targetEmpId ?? _activeEmpId;
    final now = DateTime.now();
    final timeStr =
        '${now.hour % 12 == 0 ? 12 : now.hour % 12}:${now.minute.toString().padLeft(2, '0')} ${now.hour >= 12 ? 'PM' : 'AM'}';
    final dateStr = submissionDate ?? '${now.day} ${_monthName(now.month)} ${now.year}, $timeStr';
    final newDoc = OriginalDocumentItem(
      id: 'DOC-${DateTime.now().millisecondsSinceEpoch}',
      title: title,
      category: category,
      certificateNumber: certificateNumber,
      status: status,
      submissionDate: dateStr,
      vaultLockerRef: vaultLockerRef,
      isMandatory: isMandatory,
      iconEmoji: iconEmoji,
      remarks: remarks,
    );

    _employeeDocuments.putIfAbsent(effectiveEmpId, () => []);
    _employeeDocuments[effectiveEmpId]!.insert(0, newDoc);

    if (effectiveEmpId == _activeEmpId) {
      _originalDocuments = List.from(_employeeDocuments[effectiveEmpId]!);
    }
    notifyListeners();

    _firebaseEmployeeService.saveEmployeePillar(
      empId: effectiveEmpId,
      pillarKey: 'documents',
      data: _employeeDocuments[effectiveEmpId]!.map((d) => d.toMap()).toList(),
    );
  }

  void updateOriginalDocumentStatus(String id, DocumentSubmissionStatus newStatus, [String? targetEmpId]) {
    final effectiveEmpId = targetEmpId ?? _activeEmpId;
    final list = _employeeDocuments[effectiveEmpId] ?? _originalDocuments;
    final idx = list.indexWhere((d) => d.id == id);
    if (idx != -1) {
      final now = DateTime.now();
      final timeStr =
          '${now.hour % 12 == 0 ? 12 : now.hour % 12}:${now.minute.toString().padLeft(2, '0')} ${now.hour >= 12 ? 'PM' : 'AM'}';
      list[idx] = list[idx].copyWith(
        status: newStatus,
        submissionDate: '${now.day} ${_monthName(now.month)} ${now.year}, $timeStr',
      );
      _employeeDocuments[effectiveEmpId] = list;
      if (effectiveEmpId == _activeEmpId) {
        _originalDocuments = List.from(list);
      }
      notifyListeners();

      _firebaseEmployeeService.saveEmployeePillar(
        empId: effectiveEmpId,
        pillarKey: 'documents',
        data: list.map((d) => d.toMap()).toList(),
      );
    }
  }

  void deleteOriginalDocument(String id, [String? targetEmpId]) {
    final effectiveEmpId = targetEmpId ?? _activeEmpId;
    final list = _employeeDocuments[effectiveEmpId] ?? _originalDocuments;
    list.removeWhere((d) => d.id == id);
    _employeeDocuments[effectiveEmpId] = list;
    if (effectiveEmpId == _activeEmpId) {
      _originalDocuments = List.from(list);
    }
    notifyListeners();

    _firebaseEmployeeService.saveEmployeePillar(
      empId: effectiveEmpId,
      pillarKey: 'documents',
      data: list.map((d) => d.toMap()).toList(),
    );
  }

  String _monthName(int m) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    if (m >= 1 && m <= 12) return months[m - 1];
    return '';
  }

  void setActiveEmployee(String empId) {
    _activeEmpId = empId;
    notifyListeners();
  }

  void completeTask(String taskId, {required String proofText, String? photoUrl}) {
    final idx = _myTaskIndex(taskId);
    // A postponed to-do is locked until it is brought back to today.
    if (idx != -1 && _tasks[idx].isWaitingPostponed && _tasks[idx].misses.isNotEmpty) return;
    // A duty that needs proof is not completed without a photo.
    if (idx != -1 && _tasks[idx].needsPhotoProof && (photoUrl ?? '').isEmpty) return;
    if (idx != -1) {
      final now = DateTime.now();
      final dateStr = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final timeStr =
          '${now.hour % 12 == 0 ? 12 : now.hour % 12}:${now.minute.toString().padLeft(2, '0')} ${now.hour >= 12 ? 'PM' : 'AM'}';
      _tasks[idx].status = 'completed';
      _tasks[idx].lastCompletedDate = dateStr;
      _tasks[idx].proof = TaskProof(type: 'photo', content: proofText, photoUrl: photoUrl ?? '', timestamp: timeStr);
      OfflineSyncService.enqueueTaskCompletion(taskId: taskId, proofText: proofText, photoUrl: photoUrl);
      HapticFeedback.lightImpact(); // done: a light tap
      if (!_tasks[idx].isDefaultSop) {
        _firebaseEmployeeService.savePersonalTodo(_tasks[idx]).catchError((err) {
          debugPrint('Firestore complete personal todo note: $err');
        });
      } else {
        // Every-day to-dos keep today's tick in the tick record, so it
        // survives closing and reopening the app.
        _recordTick(_tasks[idx], 'done');
      }
      notifyListeners();
      saveDaySummaryNow();
    }
  }

  /// Category 2, Item 8: Automatic Midnight Rollover Reset for standard SOP tasks
  void checkAndResetDailySops() {
    ensureAllWorkforceStandardTasks();
    konar.syncMyDutyTodos();
    final woke = _wakePostponed();
    final now = DateTime.now();
    final todayStr = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    bool modified = woke;

    for (final task in _tasks) {
      if (task.isDefaultSop &&
          task.status == 'postponed' &&
          task.lastMiss != null &&
          task.lastMiss!['on'] != todayStr) {
        task.status = 'pending';
        task.postponeInfo = null;
        modified = true;
        continue;
      }
      if (task.isDefaultSop &&
          task.status == 'completed' &&
          task.lastCompletedDate != null &&
          task.lastCompletedDate != todayStr) {
        task.status = 'pending';
        task.proof = null;
        task.postponeInfo = null;
        modified = true;
      }
    }
    if (modified) {
      notifyListeners();
    }
  }

  void postponeTask(String taskId, {required String reason, required String postponedTo}) {
    final idx = _myTaskIndex(taskId);
    if (idx != -1) {
      final now = DateTime.now();
      final timeStr =
          '${now.hour % 12 == 0 ? 12 : now.hour % 12}:${now.minute.toString().padLeft(2, '0')} ${now.hour >= 12 ? 'PM' : 'AM'}';
      _tasks[idx].status = 'postponed';
      _tasks[idx].postponeInfo = PostponeInfo(reason: reason, postponedTo: postponedTo, postponedAt: timeStr);
      _syncTask(_tasks[idx]);
      _recordTick(_tasks[idx], 'later');
      notifyListeners();
      saveDaySummaryNow();
    }
  }

  void verifyProfileStep(String empId, {bool? photo, bool? address, bool? kyc, bool? sop}) {
    final empIdx = _employees.indexWhere((e) => e.id == empId);
    if (empIdx == -1) return;
    final emp = _employees[empIdx];
    if (photo != null) emp.profileCompletion.photoVerified = photo;
    if (address != null) emp.profileCompletion.addressVerified = address;
    if (kyc != null) emp.profileCompletion.kycVerified = kyc;
    if (sop != null) emp.profileCompletion.sopRolesAcknowledged = sop;

    emp.profileCompletion.recalculate();
    notifyListeners();
  }

  /// Collision-resistant id suffix (timestamp + random component).
  String _uniqueSuffix() =>
      '${DateTime.now().microsecondsSinceEpoch}-${math.Random().nextInt(1 << 20).toRadixString(36)}';

  /// Persist a non-SOP task to Firestore so it reaches the assignee's device
  /// and survives the personal-todo stream rebuilding `_tasks`.
  void _syncTask(TaskItem task) {
    // Catalog routines are rebuilt on every phone; everything people create
    // (including daily tasks a lead assigns) must be saved for everyone.
    if (task.isCatalogSop) return;
    _firebaseEmployeeService.savePersonalTodo(task).catchError((err) {
      debugPrint('Firestore task sync note: $err');
    });
  }

  // ---- Checkpoint 5: assigning a task ----
  static final _attendanceTaskWords = RegExp(
    r'attendance|grooming|uniform|thumb|biometric|punch|dress code',
    caseSensitive: false,
  );

  /// A task that must not be given to this person (outside support gets
  /// work tasks only, never attendance or grooming). Null when fine.
  String? taskAssignBlock({required String empId, required String title, String category = ''}) {
    final emp = _employees.firstWhereOrNull((e) => e.id == empId || e.empNo == empId);
    if (emp == null) return null; // unknown here (directory still loading): nothing to check
    if (emp.isExternalSupport && _attendanceTaskWords.hasMatch('$title $category')) {
      return '${emp.name} is outside support (not MN Jewel Park staff). '
          'Attendance and grooming tasks cannot be given to them.';
    }
    return null;
  }

  /// Turns a due value ("06:00 PM", "2026-11-30", "Today") into a time.
  static DateTime? parseTaskDue(String due, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final t = due.trim();
    final time = RegExp(r'^(\d{1,2}):(\d{2})\s*([AaPp][Mm])$').firstMatch(t);
    if (time != null) {
      var h = int.parse(time.group(1)!) % 12;
      if (time.group(3)!.toLowerCase() == 'pm') h += 12;
      return DateTime(n.year, n.month, n.day, h, int.parse(time.group(2)!));
    }
    final date = DateTime.tryParse(t);
    if (date != null) return DateTime(date.year, date.month, date.day, 23, 59);
    return null;
  }

  /// Reasons to double-check before assigning (the person is away today, or
  /// the deadline has already passed). Empty when all is fine.
  List<String> taskAssignWarnings({required String empId, required String due}) {
    final emp = _employees.firstWhereOrNull((e) => e.id == empId || e.empNo == empId);
    final out = <String>[];
    if (emp != null) {
      final state = todayAttendanceOf(emp.id);
      if (state == TodayAttendance.absent) out.add('${emp.name} is absent today.');
      if (state == TodayAttendance.weekOff) out.add('${emp.name} is on the Tuesday week off today.');
    }
    final dueAt = parseTaskDue(due);
    if (dueAt != null && dueAt.isBefore(DateTime.now())) {
      out.add('The deadline ($due) has already passed.');
    }
    return out;
  }

  /// Returns why the task was refused, or null when assigned.
  String? assignTask({
    required String empId,
    required String title,
    required String category,
    required String priority,
    required String due,
    required String assignedByRole,
    required String assignedByName,
    bool daily = false,
    DateTime? forDay,
    String? description,
    List<String> groupIds = const [],
    String? dept,
  }) {
    final block = taskAssignBlock(empId: empId, title: title, category: category);
    // After 9 PM the day's report is out: new tasks belong to tomorrow.
    final day = TaskItem.clampToPlanningDay(forDay);
    final isToday = TaskItem.dayKey(day) == TaskItem.dayKey(DateTime.now());
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final dueText = isToday ? 'Today, $due' : '${day.day} ${months[day.month - 1]} ${day.year}, $due';
    if (block != null) {
      _notificationMessage = block;
      notifyListeners();
      return block;
    }
    final newTask = TaskItem(
      id: 'TSK-${_uniqueSuffix()}',
      empId: empId,
      title: title,
      category: daily ? 'Daily: $category' : category,
      // Daily tasks reset every morning like the standard SOPs.
      isDefaultSop: daily,
      isImmutable: false,
      // Today-only tasks carry forward until they are done.
      forDate: daily ? null : TaskItem.dayKey(day),
      assignedByRole: assignedByRole,
      assignedByName: assignedByName,
      due: due,
      priority: priority,
      status: 'pending',
      description: (description ?? '').trim().isEmpty ? null : description!.trim(),
      groupIds: groupIds,
      dept: _assignDept(empId, dept),
    );
    _tasks.insert(0, newTask);
    _syncTask(newTask);

    final notif = CompanyNotification(
      // Unique even when several are made at once (group to-dos).
      id: 'NOTIF-TASK-${_uniqueSuffix()}',
      title: daily ? 'New Daily Task: $title' : 'New Task Directive: $title',
      content:
          '$assignedByName assigned: "$title" | ${daily ? 'Every day at $due' : 'Due: $dueText'} | Priority: $priority',
      type: CompanyNotificationType.broadcastNotice,
      timestamp: DateTime.now(),
      senderName: assignedByName,
      senderRole: assignedByRole,
      isRead: false,
      targetEmpIds: [empId],
    );
    _companyNotifications.insert(0, notif);
    _notifiedCompanyNotifIds.add(notif.id);
    _firebaseEmployeeService.saveCompanyNotification(notif).catchError((err) {
      debugPrint('Firestore save task notif note: $err');
    });
    notifyListeners();
    return null;
  }

  /// For people in more than one department: the department the to-do is
  /// for ([chosen], or the one shared with the person assigning).
  String? _assignDept(String empId, String? chosen) {
    final e = _employees.firstWhereOrNull((x) => x.id == empId || x.empNo == empId);
    if (e == null || e.allDepts.length < 2) return null;
    if (chosen != null && e.worksIn(chosen)) return chosen;
    return deptForAssignment(e);
  }

  /// Team lead / CEO: the same to-do for two or more people at once
  /// ("allocate as group"). Each person gets their own copy to tick, and
  /// sees who else has it. Returns an error, or null when given to everyone.
  String? assignTaskToGroup({
    required List<String> empIds,
    required String title,
    required String category,
    required String priority,
    required String due,
    required String assignedByRole,
    required String assignedByName,
    bool daily = false,
    DateTime? forDay,
    String? description,
  }) {
    final ids = empIds.toSet().toList();
    if (ids.length < 2) return 'Pick at least two people for a group to-do.';
    if (title.trim().isEmpty) return 'Write the to-do.';
    final refused = <String>[];
    for (final id in ids) {
      final err = assignTask(
        empId: id,
        title: title.trim(),
        category: category,
        priority: priority,
        due: due,
        assignedByRole: assignedByRole,
        assignedByName: assignedByName,
        daily: daily,
        forDay: forDay,
        description: description,
        groupIds: ids,
      );
      if (err != null) refused.add('${_wfName(id)}: $err');
    }
    return refused.isEmpty ? null : 'Not given to everyone. ${refused.join(' ')}';
  }

  void advanceHandover(String handoverId) {
    final ho = _handovers.firstWhereOrNull((h) => h.id == handoverId);
    if (ho == null) return;
    final inProgIdx = ho.steps.indexWhere((s) => s.status == 'in_progress');
    if (inProgIdx != -1) {
      ho.steps[inProgIdx].status = 'done';
      final nextIdx = ho.steps.indexWhere((s) => s.status == 'pending');
      if (nextIdx != -1) {
        ho.steps[nextIdx].status = 'in_progress';
        ho.stage = '${ho.steps[nextIdx].name} (${ho.steps[nextIdx].dept})';
      } else {
        ho.status = 'completed';
        ho.stage = '✓ Handover Chain Completed';
      }
      _saveHandover(ho);
      notifyListeners();
    }
  }

  /// Get only late or overdue blockers that have escalated to executive level
  List<Blocker> get lateBlockers => _blockers.where((b) => b.isOverdue).toList();

  /// Get blockers strictly involving a specific department (either raised by or blocking)
  List<Blocker> blockersForDepartment(String deptName) {
    final d = deptName.toLowerCase().trim();
    return _blockers.where((b) {
      final raised = b.raisedByDept.toLowerCase();
      final blocking = b.blockingDept.toLowerCase();
      return raised.contains(d) || blocking.contains(d) || d.contains(raised) || d.contains(blocking);
    }).toList();
  }

  /// Who must solve a blocker raised against [dept]: everyone working in it
  /// and its team lead(s) (the OTM for the online side; HR for
  /// Administration). The person raising it is left out.
  List<String> blockerRecipients(String dept) {
    final ids = <String>{};
    for (final e in _employees) {
      if (e.id.isEmpty) continue;
      final inDept = e.worksIn(dept);
      final leads = (e.isTeamLead || e.isOtm) && deptInLeadArea(e.dept, dept);
      final adminHead = e.isHr && Employee.isAdministrationDept(dept);
      if (inDept || leads || adminHead) ids.add(e.id);
    }
    ids.remove(_activeEmpId);
    ids.remove(currentEmployee.id);
    return ids.toList()..sort();
  }

  /// The people of [dept] a blocker can be raised against (not you).
  List<Employee> blockerStaff(String dept) {
    final me = {_activeEmpId, currentEmployee.id};
    return [
      for (final e in _employees)
        if (e.id.isNotEmpty && e.name.trim().isNotEmpty && !me.contains(e.id) && !e.isCeo && e.worksIn(dept)) e,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  /// The department a blocker is raised from: the CEO's own line, or the
  /// person's department (HR: Administration Department).
  String blockerFromDept({String? preferred}) {
    final me = currentEmployee;
    if (me.isCeo || _iAmCeo) return 'CEO (Executive Board)';
    if (me.isHr) return Employee.isAdministrationDept(me.dept) ? me.dept : 'Administration Department';
    final p = (preferred ?? '').trim();
    if (p.isNotEmpty && me.worksIn(p)) return p;
    if (workingDept.isNotEmpty) return workingDept;
    return me.dept.isNotEmpty ? me.dept : 'Online Department';
  }

  /// Who must answer a blocker raised against [empIds] of [dept]: those
  /// people and the department's team lead(s).
  List<String> blockerRecipientsFor(String dept, Iterable<String> empIds) {
    final ids = <String>{...empIds};
    for (final e in _employees) {
      if (e.id.isEmpty) continue;
      final leads = (e.isTeamLead || e.isOtm) && deptInLeadArea(e.dept, dept);
      final adminHead = e.isHr && Employee.isAdministrationDept(dept);
      if (leads || adminHead) ids.add(e.id);
    }
    ids.remove(_activeEmpId);
    ids.remove(currentEmployee.id);
    return ids.toList()..sort();
  }

  /// Raises a blocker against [blockingDept] (or one person in it,
  /// [againstEmpId]), to be solved by [dueAt]. Its people and team lead are
  /// told at once. Returns null, or why not.
  String? raiseBlocker({
    required String raisedByDept,
    required String raisedByName,
    required String blockingDept,
    required String issue,
    DateTime? dueAt,
    String slaDue = '04:00 PM',
    bool isLate = false,
    String againstEmpId = '',
    List<String> againstEmpIds = const [],
  }) {
    final now = DateTime.now();
    if (issue.trim().isEmpty) return 'Write the problem.';
    if (dueAt != null && !dueAt.isAfter(now)) return 'Pick a due date and time in the future.';
    final me = {_activeEmpId, currentEmployee.id};
    if (!(currentEmployee.isCeo || _iAmCeo) &&
        (blockingDept.trim().toLowerCase() == raisedByDept.trim().toLowerCase() || currentEmployee.worksIn(blockingDept))) {
      return 'You cannot raise a blocker against your own team.';
    }
    final wanted = {...againstEmpIds, if (againstEmpId.trim().isNotEmpty) againstEmpId.trim()};
    final against = <Employee>[];
    for (final id in wanted) {
      final e = _employees.firstWhereOrNull((x) => x.id == id);
      if (e == null || !e.worksIn(blockingDept)) return 'Pick people from $blockingDept.';
      if (me.contains(e.id)) return 'You cannot raise a blocker against yourself.';
      against.add(e);
    }
    final timeStr =
        '${now.hour % 12 == 0 ? 12 : now.hour % 12}:${now.minute.toString().padLeft(2, '0')} ${now.hour >= 12 ? 'PM' : 'AM'}';
    // Those who must answer (the people, or the whole department, and its
    // team lead); the CEO is told as well.
    final answer = against.isEmpty ? blockerRecipients(blockingDept) : blockerRecipientsFor(blockingDept, against.map((e) => e.id));
    final notify = {...answer, ..._ceoIds()}.difference(me).toList()..sort();
    final newBlk = Blocker(
      id: 'BLK-${_uniqueSuffix()}',
      raisedByDept: raisedByDept,
      raisedByName: raisedByName,
      blockingDept: blockingDept,
      issue: issue.trim(),
      severity: 'Critical SLA',
      status: 'active',
      time: timeStr,
      slaDue: slaDue,
      isLate: isLate,
      raisedByEmpId: _activeEmpId.isNotEmpty ? _activeEmpId : currentEmployee.id,
      createdAt: now,
      dueAt: dueAt,
      notifyEmpIds: notify,
      againstEmpIds: [for (final e in against) e.id],
      againstNames: [for (final e in against) e.name],
      answerEmpIds: answer,
    );
    if (dueAt != null) newBlk.slaDue = newBlk.dueLabel;
    _blockers.insert(0, newBlk);
    _saveBlocker(newBlk);
    if (notify.isNotEmpty) {
      postBroadcastNotification(
        title: '🚧 Blocker for ${newBlk.againstLabel} · due ${newBlk.dueLabel}',
        content: '$raisedByName ($raisedByDept): ${newBlk.issue}\n'
            'Reply or solve it before ${newBlk.dueLabel}. $raisedByName closes it once it is solved.',
        senderName: currentEmployee.name,
        senderRole: currentEmployee.role,
        targetEmpIds: notify,
        id: 'NOTIF-BLK-${newBlk.id}',
      );
    }
    _notificationMessage = 'Blocker #${newBlk.id} raised against ${newBlk.againstLabel}.';
    syncWorkflowAlarms();
    notifyListeners();
    return null;
  }

  /// The person who raised a blocker (or the CEO) may delete it, e.g. when it
  /// was raised by mistake. Returns null, or why not.
  String? deleteBlocker(String blockerId) {
    final b = _blockers.firstWhereOrNull((blk) => blk.id == blockerId);
    if (b == null) return 'Ticket not found.';
    if (!canDeleteBlocker(b)) return 'Only the person who raised it (or the CEO) can delete it.';
    _blockers.remove(b);
    _firebaseEmployeeService.deleteDoc('blockers', b.id, what: 'blocker ticket');
    _notificationMessage = 'Blocker #${b.id} deleted.';
    notifyListeners();
    return null;
  }

  bool canDeleteBlocker(Blocker b) {
    if (_iAmCeo || currentEmployee.isCeo) return true;
    final me = _activeEmpId.isNotEmpty ? _activeEmpId : currentEmployee.id;
    if (b.raisedByEmpId.isNotEmpty) return b.raisedByEmpId == me || b.raisedByEmpId == currentEmployee.id;
    // Old tickets have only the raiser's name.
    final name = currentEmployee.name.trim().toLowerCase();
    return name.isNotEmpty && b.raisedByName.toLowerCase().startsWith(name);
  }

  /// Open blockers past their due time: marked late once, and the blocking
  /// department, its lead, the CEO and the raiser are told it must be
  /// answered. (The server does the same every few minutes; the fixed notice
  /// id stops a second push.)
  void checkOverdueBlockers({DateTime? now}) {
    final t = now ?? DateTime.now();
    for (final b in _blockers) {
      if (b.lateNotified || !b.isPastDue(t)) continue;
      b.isLate = true;
      b.lateNotified = true;
      _saveBlocker(b);
      final targets = {...b.notifyEmpIds, ..._ceoIds(), if (b.raisedByEmpId.isNotEmpty) b.raisedByEmpId}.toList();
      postBroadcastNotification(
        title: '⏰ Blocker overdue: ${b.blockingDept}',
        content: 'Due ${b.dueLabel} and still not solved: ${b.issue}\n'
            '${b.blockingDept} must answer why it is late.',
        senderName: 'Blocker tickets',
        senderRole: 'System',
        targetEmpIds: targets,
        id: 'NOTIF-BLKLATE-${b.id}',
        onlyIfNew: true,
      );
    }
  }

  /// The other department answers why the task/deliverable is delayed
  String _nowLabel(DateTime now) =>
      '${now.hour % 12 == 0 ? 12 : now.hour % 12}:${now.minute.toString().padLeft(2, '0')} ${now.hour >= 12 ? 'PM' : 'AM'}';

  /// Who must answer [b]: the people it is against (or the whole department)
  /// and the department's team lead(s).
  List<String> blockerAnswerers(Blocker b) =>
      b.answerEmpIds.isNotEmpty ? b.answerEmpIds : blockerRecipients(b.blockingDept);

  /// The person it is against, their team lead (or someone in that
  /// department, for older tickets) may answer it.
  bool canAnswerBlocker(Blocker b) {
    if (b.isResolved) return false;
    final me = {_activeEmpId, currentEmployee.id};
    if (blockerAnswerers(b).any(me.contains)) return true;
    return b.answerEmpIds.isEmpty && currentEmployee.worksIn(b.blockingDept);
  }

  /// Only the side that raised it closes it: the raiser, their department's
  /// team lead, or the CEO.
  bool canResolveBlocker(Blocker b) {
    if (b.isResolved) return false;
    final me = currentEmployee;
    if (me.isCeo || _iAmCeo) return true;
    final ids = {_activeEmpId, me.id};
    if (b.raisedByEmpId.isNotEmpty && ids.contains(b.raisedByEmpId)) return true;
    if (b.raisedByEmpId.isEmpty) {
      final name = me.name.trim().toLowerCase();
      if (name.isNotEmpty && b.raisedByName.toLowerCase().startsWith(name)) return true;
    }
    final fromDept = b.raisedByDept.replaceAll(RegExp(r'\s*\(.*\)\s*$'), '').trim();
    return (me.isTeamLead || me.isOtm) && fromDept.isNotEmpty && me.worksIn(fromDept);
  }

  /// The blocking side answers (what they did / why / when). It stays open
  /// until the side that raised it is satisfied and closes it.
  String? respondToBlocker({
    required String blockerId,
    required String responseText,
    required String respondedByName,
    @Deprecated('Only the side that raised a blocker closes it') bool markResolved = false,
  }) {
    final b = _blockers.firstWhereOrNull((blk) => blk.id == blockerId);
    if (b == null) return 'Ticket not found.';
    if (b.isResolved) return 'This ticket is already closed.';
    final text = responseText.trim();
    if (text.isEmpty) return 'Write your answer.';
    final now = DateTime.now();
    b.responseText = text;
    b.respondedByName = respondedByName;
    b.respondedAt = _nowLabel(now);
    b.history.add({
      'kind': 'reply',
      'by': respondedByName,
      'byId': currentEmployee.id,
      'text': text,
      'at': now.toIso8601String(),
    });
    _saveBlocker(b);
    _tellRaiser(b, '💬 ${b.blockingDept} answered your blocker',
        '$respondedByName: $text\nIf it is solved, close the ticket. If not, mark it "Not solved yet".');
    _notificationMessage = 'Answer sent for blocker #${b.id}.';
    syncWorkflowAlarms();
    notifyListeners();
    return null;
  }

  /// The side that raised it is satisfied: the ticket is closed.
  String? resolveBlocker(String blockerId, {String note = ''}) {
    final b = _blockers.firstWhereOrNull((blk) => blk.id == blockerId);
    if (b == null) return 'Ticket not found.';
    if (!canResolveBlocker(b)) return 'Only ${b.raisedByName.isEmpty ? 'the person who raised it' : b.raisedByName} can close it.';
    final now = DateTime.now();
    b.status = 'resolved';
    b.resolvedAt = now.toIso8601String();
    b.history.add({
      'kind': 'resolved',
      'by': currentEmployee.name,
      'byId': currentEmployee.id,
      'text': note.trim(),
      'at': now.toIso8601String(),
    });
    _saveBlocker(b);
    final to = {...blockerAnswerers(b), b.raisedByEmpId}
      ..remove('')
      ..remove(_activeEmpId)
      ..remove(currentEmployee.id);
    if (to.isNotEmpty) {
      postBroadcastNotification(
        title: '✅ Blocker closed: ${b.againstLabel}',
        content: '${currentEmployee.name} closed it as solved: ${b.issue}${note.trim().isEmpty ? '' : '\n${note.trim()}'}',
        senderName: currentEmployee.name,
        senderRole: currentEmployee.role,
        targetEmpIds: to.toList()..sort(),
        id: 'NOTIF-BLKDONE-${b.id}',
      );
    }
    _notificationMessage = 'Blocker #${b.id} closed.';
    syncWorkflowAlarms();
    notifyListeners();
    return null;
  }

  /// The answer did not solve it: the ticket goes back to them, open, until
  /// it is solved.
  String? reopenBlocker(String blockerId, String note) {
    final b = _blockers.firstWhereOrNull((blk) => blk.id == blockerId);
    if (b == null) return 'Ticket not found.';
    if (!canResolveBlocker(b)) return 'Only ${b.raisedByName.isEmpty ? 'the person who raised it' : b.raisedByName} can do this.';
    final text = note.trim();
    if (text.isEmpty) return 'Say what is still not solved.';
    final now = DateTime.now();
    b.history.add({
      'kind': 'reopen',
      'by': currentEmployee.name,
      'byId': currentEmployee.id,
      'text': text,
      'at': now.toIso8601String(),
    });
    // Back to "awaiting reply" (their earlier answer stays in the history).
    b.responseText = null;
    b.respondedByName = null;
    b.respondedAt = null;
    _saveBlocker(b);
    final to = blockerAnswerers(b).toSet()
      ..remove(_activeEmpId)
      ..remove(currentEmployee.id);
    if (to.isNotEmpty) {
      postBroadcastNotification(
        title: '🔁 Blocker not solved yet: ${b.againstLabel}',
        content: '${currentEmployee.name}: $text\nIssue: ${b.issue}\nPlease answer again before ${b.dueLabel}.',
        senderName: currentEmployee.name,
        senderRole: currentEmployee.role,
        targetEmpIds: to.toList()..sort(),
        id: 'NOTIF-BLKREOPEN-${b.id}-${now.millisecondsSinceEpoch}',
      );
    }
    _notificationMessage = 'Blocker #${b.id} sent back: not solved yet.';
    syncWorkflowAlarms();
    notifyListeners();
    return null;
  }

  void _tellRaiser(Blocker b, String title, String content) {
    final to = b.raisedByEmpId;
    if (to.isEmpty || to == _activeEmpId || to == currentEmployee.id) return;
    postBroadcastNotification(
      title: title,
      content: content,
      senderName: currentEmployee.name,
      senderRole: currentEmployee.role,
      targetEmpIds: [to],
      id: 'NOTIF-BLKREPLY-${b.id}-${DateTime.now().millisecondsSinceEpoch}',
    );
  }

  void markBlockerLate(String blockerId, bool isLate) {
    final idx = _blockers.indexWhere((blk) => blk.id == blockerId);
    if (idx != -1) {
      _blockers[idx].isLate = isLate;
      _saveBlocker(_blockers[idx]);
      notifyListeners();
    }
  }

  void toggleReadinessDept(int index) {
    if (index >= 0 && index < _readinessGate.depts.length) {
      final dept = _readinessGate.depts[index];
      dept.signed = !dept.signed;
      final now = DateTime.now();
      dept.signedBy = dept.signed ? currentEmployee.name : '';
      dept.time = dept.signed
          ? '${now.hour % 12 == 0 ? 12 : now.hour % 12}:${now.minute.toString().padLeft(2, '0')} ${now.hour >= 12 ? 'PM' : 'AM'}'
          : '';
      _readinessGate.signedCount = _readinessGate.depts.where((d) => d.signed).length;
      if (_readinessGate.signedCount == _readinessGate.totalCount) {
        _readinessGate.status = '100% Ready (Green)';
      } else {
        _readinessGate.status = '${_readinessGate.signedCount}/${_readinessGate.totalCount} Depts Signed';
      }
      _saveReadiness();
      notifyListeners();
    }
  }

  void delegateEmergencyLeave({required String absentEmpId, required String coveringEmpId, required String reason}) {
    final absentEmp = _employees.firstWhere((e) => e.id == absentEmpId, orElse: () => _employees.first);
    final coveringEmp = _employees.firstWhere((e) => e.id == coveringEmpId, orElse: () => _employees.first);

    // Reassign pending tasks
    int movedCount = 0;
    for (var t in _tasks) {
      if (t.empId == absentEmpId && t.status == 'pending') {
        // delegate task
        movedCount++;
      }
    }

    _delegations.insert(
      0,
      EmergencyDelegation(
        id: 'DEL-${_uniqueSuffix()}',
        absentEmpId: absentEmpId,
        absentEmpName: '${absentEmp.name} (${absentEmp.dept})',
        coveringEmpId: coveringEmpId,
        coveringEmpName: coveringEmp.name,
        date: 'Today',
        taskCount: movedCount > 0 ? movedCount : 2,
        reason: reason,
      ),
    );

    dispatchAcceptanceNotification(
      requestType: AcceptanceRequestType.leave,
      employeeId: absentEmpId,
      employeeName: absentEmp.name,
      durationOrDays: 'Emergency Leave',
      reason: reason,
      approvedBy: 'HR (${currentEmployee.name})',
      requesterRole: absentEmp.role,
      department: absentEmp.dept,
    );
  }

  bool canManageEmployees() {
    if (!_isLoggedIn) return true;
    return _activeRole.toLowerCase() == 'hr' || _activeRole.toLowerCase() == 'ceo';
  }

  bool removeEmployee(String empId) {
    return relieveEmployee(empId);
  }

  /// What must be handed over before [empId] can be relieved: open tasks
  /// (not daily routines) and online orders still in progress.
  List<String> relieveBlockers(String empId) {
    final emp = _employees.firstWhereOrNull((e) => e.id == empId);
    final ids = {empId, if (emp != null && emp.empNo.isNotEmpty) emp.empNo};
    final openTasks = _tasks
        .where(
          (t) =>
              ids.contains(t.empId) &&
              (t.isPending || t.isPostponed) &&
              !t.isDefaultSop &&
              t.category != 'Online Order Workflow',
        )
        .length;
    final orders = _onlineOrders
        .where(
          (o) =>
              o.status != 'completed' &&
              (o.reallocatedToEmpId != null && o.reallocatedToEmpId!.isNotEmpty
                  ? ids.contains(o.reallocatedToEmpId)
                  : ids.contains(o.handledByEmpId)),
        )
        .map((o) => '#${o.orderId}')
        .toList();
    return [
      if (openTasks > 0) openTasks == 1 ? '1 open task' : '$openTasks open tasks',
      if (orders.isNotEmpty)
        '${orders.length} online order${orders.length == 1 ? '' : 's'} (${orders.take(3).join(', ')})',
    ];
  }

  /// Officially relieve an employee from the company, revoking credentials and removing from rosters
  bool relieveEmployee(String empId) {
    if (empId == 'MN-CEO01' || _employees.any((e) => e.id == empId && e.roleType.toLowerCase() == 'ceo')) {
      _notificationMessage = 'Action Denied: Executive CEO account cannot be relieved.';
      notifyListeners();
      return false;
    }
    if (_isLoggedIn && !canManageEmployees()) {
      _notificationMessage = 'Access Denied: Only HR and CEO have authorization to relieve staff.';
      notifyListeners();
      return false;
    }
    if (_isLoggedIn && !_iAmCeo) {
      final target = _employees.firstWhereOrNull((e) => e.id == empId);
      final refusal =
          _perkRefusal((p) => p.canRelieveStaff, 'relieve staff') ??
          (target != null && !canManageEmployee(target)
              ? 'This person is outside the departments the CEO has given you.'
              : null);
      if (refusal != null) {
        _notificationMessage = refusal;
        notifyListeners();
        return false;
      }
    }
    final index = _employees.indexWhere((e) => e.id == empId);
    if (index != -1) {
      // Checkpoint: hand over work first.
      final blockers = relieveBlockers(empId);
      if (blockers.isNotEmpty) {
        _notificationMessage =
            '${_employees[index].name} still has ${blockers.join(' and ')}. '
            'Reassign them to someone else first, then relieve.';
        notifyListeners();
        return false;
      }
      final removed = _employees.removeAt(index);
      final staffIdentifier = removed.empNo.isNotEmpty ? 'EMP #${removed.empNo}' : removed.id;
      _notificationMessage = 'Staff ${removed.name} ($staffIdentifier) officially relieved from MN Jewel Park.';

      // Clean up assigned tasks
      _tasks.removeWhere((t) => t.empId == empId);

      // No announcement in chat, notices or push: relieving stays quiet.

      notifyListeners();

      // Background Firestore sync
      _firebaseEmployeeService.removeEmployee(employeeId: empId, requesterRole: _activeRole).catchError((err) {
        debugPrint('Firestore remote delete note: $err');
      });
      // Switch their sign-in off right away (server side).
      if (removed.email.trim().isNotEmpty) {
        StaffAccessService.disableLogin(removed.email).catchError((Object err) {
          debugPrint('Disable login note: $err');
          return false;
        });
      }
      return true;
    }
    return false;
  }

  /// Returns why the hire was refused, or null when added.
  String? addNewEmployee({
    required String name,
    required String role,
    String roleType = 'employee',
    String dept = 'Online Department',
    required String phone,
    required String email,
    required String experienceCategory,
    required String experienceYears,
    String? trainerName,
    String password = '',
    String dob = '',
    String gender = 'Male',
    String? customEmpId,
    String? empNo,
    String? roleCode,
    List<String> secondaryDepts = const [],
  }) {
    // Firebase Auth needs >= 6 chars; never fall back to a shared default.
    final effectivePassword = password.trim().length >= 6 ? password.trim() : generateTemporaryPassword();
    if (!canManageEmployees()) {
      _notificationMessage = 'Access Denied: Only HR and CEO have authorization to add users.';
      notifyListeners();
      return _notificationMessage;
    }
    if (_isLoggedIn && !_iAmCeo) {
      final refusal =
          _perkRefusal((p) => p.canHireStaff, 'hire staff') ??
          (canManageDepartment(dept) ? null : 'You can only hire into departments the CEO has given you.') ??
          (roleType == 'hr' ? 'Only the CEO can create HR or Asst. HR accounts.' : null);
      if (refusal != null) {
        _notificationMessage = refusal;
        notifyListeners();
        return refusal;
      }
    }
    if (roleType == 'team_lead' || roleType == 'dept_head') {
      final conflict = teamLeadConflict(dept: dept);
      if (conflict != null) {
        _notificationMessage = conflict;
        notifyListeners();
        return conflict;
      }
    }
    final initials = name.split(' ').map((e) => e.isNotEmpty ? e[0] : '').take(2).join('').toUpperCase();

    final prefix = roleType == 'hr'
        ? 'MN-HR'
        : (roleType == 'team_lead' ? 'MN-TL' : (roleType == 'external_support' ? 'EXT-' : 'MN-'));
    final defaultId = '$prefix${1000 + _employees.length}';
    final idToUse = (customEmpId != null && customEmpId.trim().isNotEmpty)
        ? customEmpId.trim()
        : ((empNo != null && empNo.trim().isNotEmpty) ? empNo.trim() : defaultId);
    final empNoToUse = (empNo != null && empNo.trim().isNotEmpty)
        ? empNo.trim()
        : ((customEmpId != null && customEmpId.trim().isNotEmpty) ? customEmpId.trim() : '');

    final existing = findHiredEmployeeByIdOrEmpNo(idToUse);
    if (existing != null) {
      _notificationMessage = 'Employee ID $idToUse is already registered to ${existing.name}.';
      notifyListeners();
      return _notificationMessage;
    }

    final newEmp = Employee(
      id: idToUse,
      empNo: empNoToUse,
      name: name,
      role: role,
      roleType: roleType,
      dept: dept.isEmpty ? (roleType == 'hr' ? 'Human Resources' : 'General Operations') : dept,
      phone: phone,
      email: email,
      avatar: '',
      initials: initials.isNotEmpty ? initials : 'MN',
      doj:
          '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().day.toString().padLeft(2, '0')}',
      joinedAt: DateTime.now(),
      secondaryDepts: secondaryDepts
          .map((d) => d.trim())
          .where((d) => d.isNotEmpty && Employee.normalizeDept(d) != Employee.normalizeDept(dept))
          .toSet()
          .toList(),
      experienceYears: experienceYears,
      experienceCategory: experienceCategory,
      probationWeeks: 0,
      probationStatus: 'cleared',
      probationEndDate: 'Completed',
      trainerName: trainerName,
      trainerRole: roleType == 'team_lead' ? 'Department Lead' : 'Lead Manager',
      profileCompletion: ProfileCompletion(
        percentage: 100,
        isAuthorized: true,
        photoVerified: true,
        addressVerified: true,
        kycVerified: true,
        sopRolesAcknowledged: true,
      ),
      status: 'active',
      ragStatus: 'green',
      lastActive: 'Just registered',
      // Passwords live only in Firebase Authentication, never on the profile.
      password: '',
      dob: dob.isNotEmpty ? dob : '01-01-2000',
      gender: gender.isNotEmpty ? gender : 'Male',
      roleCode: roleCode,
    );

    _employees.add(newEmp);

    // Auto-allocate standard Konar SOP tasks for the new hire
    final code = KonarTaskCatalog.resolveRoleCode(newEmp.role, newEmp.email, newEmp.id, newEmp.dept);
    if (seedStandardTasks) {
      _tasks.addAll(
        KonarTaskCatalog.getStandardTasksForEmployee(newEmp.id, code, newEmp.name, newEmp.role, newEmp.dept),
      );
    }

    notifyListeners();

    // Background Firestore sync with password for auth
    _firebaseEmployeeService
        .addEmployee(employee: newEmp, requesterRole: _activeRole, password: effectivePassword)
        // Rejoining after being relieved: switch their sign-in back on (with
        // this password); nothing changes for a new or active login.
        .then((_) => StaffAccessService.enableLogin(newEmp.email, password: effectivePassword))
        .catchError((err) {
          debugPrint('Firestore remote add note: $err');
          return false;
        });
    // No announcement in chat, notices or push: joining stays quiet.
    return null;
  }

  // --- Universal Notifications Actions ---
  void markNotificationAsRead(String id) {
    final idx = _companyNotifications.indexWhere((n) => n.id == id);
    if (idx != -1) {
      final notif = _companyNotifications[idx];
      // If notification was personally targeted to active employee, delete upon reading per company policy
      if (notif.targetEmpId != null && notif.targetEmpId!.isNotEmpty && notif.targetEmpId == _activeEmpId) {
        _companyNotifications.removeAt(idx);
        notifyListeners();
        _firebaseEmployeeService.deleteCompanyNotification(id);
        return;
      }

      final updatedStaffIds = List<String>.from(notif.readByStaffIds);
      if (!updatedStaffIds.contains(_activeEmpId)) {
        updatedStaffIds.add(_activeEmpId);
      }
      _companyNotifications[idx] = notif.copyWith(readByStaffIds: updatedStaffIds);
      notifyListeners();
    }
    // Per-user notification read in Cloud Firestore
    _firebaseEmployeeService.markNotificationRead(id, _activeEmpId);
  }

  /// Reset all operational data (notifications, social causes) while strictly preserving
  /// employee dossiers, departments, health metrics, and document vaults safe
  Future<void> resetOperationalData() async {
    _companyNotifications.clear();
    _socialCauses.clear();
    await _firebaseEmployeeService.resetOperationalData();
    notifyListeners();
  }

  void markAllNotificationsAsRead() {
    _companyNotifications = _companyNotifications.map((n) {
      final updatedStaffIds = List<String>.from(n.readByStaffIds);
      if (!updatedStaffIds.contains(_activeEmpId)) {
        updatedStaffIds.add(_activeEmpId);
      }
      return n.copyWith(readByStaffIds: updatedStaffIds);
    }).toList();
    notifyListeners();
    for (final notif in _companyNotifications) {
      _firebaseEmployeeService.markNotificationRead(notif.id, _activeEmpId);
    }
  }

  /// Clears one notice for the signed-in person only; everyone else keeps
  /// it.
  void dismissNotification(String id) {
    final mine = _clearedNoticeIds.putIfAbsent(_activeEmpId, () => []);
    if (!mine.contains(id)) mine.add(id);
    if (mine.length > _maxClearedNotices) mine.removeRange(0, mine.length - _maxClearedNotices);
    _saveClearedNotices();
    final idx = _companyNotifications.indexWhere((n) => n.id == id);
    if (idx != -1) {
      final updatedDismissed = List<String>.from(_companyNotifications[idx].dismissedByStaffIds);
      if (!updatedDismissed.contains(_activeEmpId)) {
        updatedDismissed.add(_activeEmpId);
      }
      _companyNotifications[idx] = _companyNotifications[idx].copyWith(dismissedByStaffIds: updatedDismissed);
      notifyListeners();
      _saveDismissedNotificationsToLocal();
      _firebaseEmployeeService.markNotificationDismissed(id, _activeEmpId);
    } else {
      notifyListeners();
    }
  }

  void clearAllReadNotifications() {
    bool changed = false;
    _companyNotifications = _companyNotifications.map((n) {
      if (n.isReadBy(_activeEmpId) && !n.isDismissedBy(_activeEmpId)) {
        changed = true;
        final updatedDismissed = List<String>.from(n.dismissedByStaffIds);
        updatedDismissed.add(_activeEmpId);
        _firebaseEmployeeService.markNotificationDismissed(n.id, _activeEmpId);
        return n.copyWith(dismissedByStaffIds: updatedDismissed);
      }
      return n;
    }).toList();
    if (changed) {
      notifyListeners();
      _saveDismissedNotificationsToLocal();
    }
  }

  // --- Universal Notification Comments & Comment Likes ---
  Future<void> addNotificationComment(String notifId, String text) async {
    final cleanText = text.trim();
    if (cleanText.isEmpty) return;

    final idx = _companyNotifications.indexWhere((n) => n.id == notifId);
    if (idx == -1) return;

    final notif = _companyNotifications[idx];
    final currentEmp = currentEmployee;
    final newComment = NotificationComment(
      id: 'CMT-${DateTime.now().millisecondsSinceEpoch}',
      notificationId: notifId,
      authorId: _activeEmpId,
      authorName: currentEmp.name,
      authorRole: currentEmp.straightCutRole,
      text: cleanText,
      timestamp: DateTime.now(),
      likedStaffIds: [],
    );

    final updatedComments = [...notif.comments, newComment];
    final updatedNotif = notif.copyWith(comments: updatedComments);
    _companyNotifications[idx] = updatedNotif;
    notifyListeners();

    // Persist to Cloud Firestore
    _firebaseEmployeeService.updateCompanyNotificationComments(notifId, updatedComments).catchError((err) {
      debugPrint('Firestore updateCompanyNotificationComments note: $err');
    });
  }

  Future<void> toggleNotificationCommentLike(String notifId, String commentId) async {
    final notifIdx = _companyNotifications.indexWhere((n) => n.id == notifId);
    if (notifIdx == -1) return;

    final notif = _companyNotifications[notifIdx];
    final commentIdx = notif.comments.indexWhere((c) => c.id == commentId);
    if (commentIdx == -1) return;

    final comment = notif.comments[commentIdx];
    final updatedLikes = List<String>.from(comment.likedStaffIds);
    if (updatedLikes.any((id) => id.toLowerCase() == _activeEmpId.toLowerCase())) {
      updatedLikes.removeWhere((id) => id.toLowerCase() == _activeEmpId.toLowerCase());
    } else {
      updatedLikes.add(_activeEmpId);
    }

    final updatedComment = comment.copyWith(likedStaffIds: updatedLikes);
    final updatedComments = List<NotificationComment>.from(notif.comments);
    updatedComments[commentIdx] = updatedComment;

    final updatedNotif = notif.copyWith(comments: updatedComments);
    _companyNotifications[notifIdx] = updatedNotif;
    notifyListeners();

    // Persist to Cloud Firestore
    _firebaseEmployeeService.updateCompanyNotificationComments(notifId, updatedComments).catchError((err) {
      debugPrint('Firestore toggleCommentLike note: $err');
    });
  }

  // --- Real-time Team Chat Actions & Storage ---
  static const String _chatsStorageKey = 'mn_team_chats_storage_v1';

  // ---- Daily report group + muting chats ----
  static const String dailyReportsGroupName = 'Daily Report / To-Do Updates';

  /// Conversations (a peer's empId, ALL_HANDS or DAILY_REPORTS) whose
  /// alerts this person turned off. Messages still arrive, just silently.
  Set<String> _mutedChats = {};
  Set<String> get mutedChats => Set.unmodifiable(_mutedChats);
  bool isChatMuted(String convoId) => _mutedChats.contains(convoId);

  String get _muteKey => 'mn_muted_chats_${_activeEmpId.toLowerCase()}';

  Future<void>? _muteLoad;

  Future<void> _loadMutedChats() => _muteLoad = () async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _mutedChats = (prefs.getStringList(_muteKey) ?? const []).toSet();
      notifyListeners();
    } catch (_) {}
  }();

  // ---- 9 PM daily report: each phone publishes its own day ----
  Timer? _reportTimer;
  String? _lastReportJson;
  String? _lastAttendanceJson;

  @override
  void notifyListeners() {
    _celebKey = ''; // staff details may have changed: recheck who is celebrating
    super.notifyListeners();
    if (_isLoggedIn) _scheduleDailyReportSnapshot();
  }

  void _scheduleDailyReportSnapshot() {
    if (!FirebaseEmployeeService.isFirebaseAvailable || _activeEmpId.isEmpty) return;
    _reportTimer?.cancel();
    _reportTimer = Timer(const Duration(seconds: 6), _publishDailyReportSnapshot);
  }

  /// Today's to-do picture for [empId] (default: the signed-in person):
  /// daily tasks with today's tick, today's own/assigned to-dos, and the
  /// unfinished ones carried from earlier days.
  List<Map<String, dynamic>> dailyReportTasks({String? empId, DateTime? now}) {
    final n = now ?? DateTime.now();
    final today = TaskItem.dayKey(n);
    final todayDate = DateTime(n.year, n.month, n.day);
    final out = <Map<String, dynamic>>[];
    for (final t in getTasksForEmployee(empId ?? _activeEmpId)) {
      // Marked "Not completed" today: listed with the reason, even if it
      // was moved to a later day.
      final missed = t.missOn(today);
      if (missed != null && !t.isCompleted) {
        out.add({
          'id': t.id,
          'title': t.title,
          'due': t.due,
          'status': 'notdone',
          'daily': t.isDefaultSop,
          'reason': missed['reason'] ?? '',
          'movedTo': missed['to'] ?? '',
          if (!t.isDefaultSop && !t.assignedByName.startsWith('Self')) 'assignedBy': t.assignedByName,
        });
        continue;
      }
      String status;
      if (t.isDefaultSop) {
        status = (t.isCompleted && (t.lastCompletedDate == null || t.lastCompletedDate == today)) ? 'done' : 'pending';
      } else {
        final day = t.plannedDay;
        if (t.isCompleted) {
          final doneToday = t.lastCompletedDate == today || (t.lastCompletedDate == null && day == todayDate);
          if (!doneToday) continue; // finished on an earlier day
          status = 'done';
        } else {
          if (day != null && day.isAfter(todayDate)) continue;
          status = t.isPostponed ? 'later' : 'pending';
        }
      }
      if (t.isPostponed && t.isDefaultSop) status = 'later';
      final from = t.carriedFrom(n);
      out.add({
        'id': t.id,
        'title': t.title,
        'due': t.due,
        'status': status,
        'daily': t.isDefaultSop,
        if (from != null) 'carriedFrom': TaskItem.dayKey(from),
        if (!t.isDefaultSop && !t.assignedByName.startsWith('Self')) 'assignedBy': t.assignedByName,
      });
    }
    int mins(Map<String, dynamic> m) {
      final d = parseTaskDue('${m['due']}', now: DateTime(2000, 1, 1));
      return d == null ? 24 * 60 : d.hour * 60 + d.minute;
    }

    out.sort((a, b) => mins(a).compareTo(mins(b)));
    return out;
  }

  /// Saves today's to-do summary right away (not after the usual short
  /// wait): called on every to-do change and when the app is closed or
  /// hidden, so history and the 9 PM report always match the last tick.
  void saveDaySummaryNow() {
    _reportTimer?.cancel();
    _publishDailyReportSnapshot();
  }

  /// Test hook: the summary most recently saved (or about to be).
  @visibleForTesting
  String? get debugLastDaySummary => _lastReportJson;

  Future<void> _publishDailyReportSnapshot() async {
    if (!_isLoggedIn || _activeEmpId.isEmpty) return;
    final now = DateTime.now();
    final day = TaskItem.dayKey(now);
    final me = currentEmployee;
    try {
      final data = <String, dynamic>{
        'empId': _activeEmpId,
        'name': me.name,
        'role': me.straightCutRole,
        'dept': me.dept,
        'isOutside': me.isExternalSupport,
        'attendance': todayAttendanceOf(_activeEmpId).name,
        'tasks': dailyReportTasks(now: now),
      };
      final json = '$day|${jsonEncode(data)}';
      if (json != _lastReportJson) {
        _lastReportJson = json;
        await _firebaseEmployeeService.saveDailyReportSnapshot(day, _activeEmpId, {
          ...data,
          'date': day,
          'updatedAt': DateTime.now().toUtc().toIso8601String(),
        });
      }
      // Whoever has HR's sheet loaded shares today's attendance for everyone.
      if (hrAttendanceSheet != null) {
        final tracked = _employees.where((e) => e.hasAttendanceAndGrooming).map((e) => e.id);
        final statuses = {for (final x in todayAttendanceFor(tracked).entries) x.key: x.value.name};
        final aj = '$day|${jsonEncode(statuses)}';
        if (aj != _lastAttendanceJson && statuses.isNotEmpty) {
          _lastAttendanceJson = aj;
          await _firebaseEmployeeService.saveDailyAttendance(day, statuses);
        }
      }
    } catch (e) {
      debugPrint('Daily report snapshot note: $e');
    }
  }

  /// Turns alerts for one chat or group off (or back on), on this phone
  /// and for server pushes to every phone of this person.
  Future<void> setChatMuted(String convoId, bool muted) async {
    final id = convoId.trim();
    if (id.isEmpty) return;
    // Finish reading the saved list first so this change is not lost.
    await _muteLoad;
    if (muted) {
      _mutedChats.add(id);
    } else {
      _mutedChats.remove(id);
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_muteKey, _mutedChats.toList());
    } catch (_) {}
    _firebaseEmployeeService.setChatMuted(_activeEmpId, id, muted).catchError((e) {
      debugPrint('Mute sync note: $e');
    });
  }

  List<ChatMessage> get chatMessages => _chatMessages;

  // ---- The automatic 9 PM to-do reports ----

  /// Whose 9 PM report the signed-in person gets: the CEO (and HR)
  /// everyone's; a team lead their own and their team's (with the outside
  /// support they lead); anyone else their own and their team's (their
  /// teammates and team lead), never another team's or outside staff's.
  bool canSeeReportFor(String? empId) {
    if (_iAmCeo || isHr) return true;
    final id = (empId ?? '').trim().toLowerCase();
    if (id.isEmpty) return false;
    if (id == _activeEmpId.trim().toLowerCase()) return true;
    return reportTeamIds.contains(id);
  }

  /// The people (ids, lower case) whose reports the signed-in person gets
  /// besides their own (see [canSeeReportFor]). A team lead: the team they
  /// lead. Anyone else: the team of their team lead (the lead and the
  /// teammates), without the outside support staff.
  Set<String> get reportTeamIds {
    final key = '$_activeEmpId|$_activeRole|${identityHashCode(_employees)}|${_employees.length}';
    if (_reportTeamKey == key) return _reportTeam;
    final me = currentEmployee;
    final myId = me.id.trim().toLowerCase();
    final out = <String>{};
    if (isTeamLead) {
      out.addAll(myTeamMembers.map((e) => e.id.trim().toLowerCase()));
    } else {
      for (final lead in _employees) {
        if (lead.isCeo || lead.isHr || !lead.isTeamLead || lead.id == me.id) continue;
        final team = teamMembersOf(lead);
        if (!team.any((e) => e.id.trim().toLowerCase() == myId)) continue;
        out.add(lead.id.trim().toLowerCase());
        for (final e in team) {
          if (!e.isExternalSupport || me.isExternalSupport) out.add(e.id.trim().toLowerCase());
        }
      }
    }
    out.remove(myId);
    _reportTeamKey = key;
    _reportTeam = out;
    return out;
  }

  String? _reportTeamKey;
  Set<String> _reportTeam = const {};

  /// A message is shown unless it is a report this person may not see or
  /// removed from their list.
  bool _reportShown(ChatMessage m) =>
      !m.isDailyReport ||
      (iAmInDailyReports &&
          isInDailyReports(m.reportFor ?? '') &&
          canSeeReportFor(m.reportFor) &&
          !_hiddenReports.contains(m.id));

  // ---- Who is in the Daily Reports group ----

  /// Not in the group until the CEO or HR adds them (the first choice made
  /// in the app replaces this list).
  static const defaultReportsRemoved = {'EXT-CC', 'EXT-DVP', 'EXT-OSS'};
  Set<String> _reportsRemoved = {...defaultReportsRemoved};

  /// In the group: a report about them is posted at 9 PM, and they get their
  /// team's reports. The CEO always is; new staff are until taken out.
  bool isInDailyReports(String empId) {
    final id = empId.trim().toLowerCase();
    if (id.isEmpty) return true;
    return !_reportsRemoved.any((x) => x.trim().toLowerCase() == id);
  }

  bool get iAmInDailyReports => _iAmCeo || isInDailyReports(_activeEmpId);

  /// The CEO and HR choose who is in the group.
  bool get canChooseReportPeople => _iAmCeo || isHr;

  /// Everyone who can be in the Daily Reports group.
  List<Employee> get reportPeople => _employees.where((e) => !e.isCeo).toList();

  /// Makes [inGroup] (staff ids) the people of the Daily Reports group.
  /// Returns null, or why it was not changed.
  String? setDailyReportPeople(Set<String> inGroup) {
    if (!canChooseReportPeople) return 'Only the CEO or HR can change who is in this group.';
    final keep = inGroup.map((x) => x.trim().toLowerCase()).toSet();
    _reportsRemoved = {
      for (final e in reportPeople)
        if (!keep.contains(e.id.trim().toLowerCase())) e.id,
    };
    notifyListeners();
    _firebaseEmployeeService.saveDoc(
        'app_settings',
        'daily_report_people',
        {
          'removed': _reportsRemoved.toList()..sort(),
          'updatedBy': _activeEmpId,
          'updatedAt': DateTime.now().toUtc().toIso8601String(),
        },
        what: 'Daily Reports people');
    return null;
  }

  // ---- Groups the CEO makes ----
  // Only the CEO makes one and invites people; each person joins by accepting
  // from their own account (the server's rules allow nothing else).

  List<ChatGroup> _chatGroups = [];
  bool _groupsLoaded = false;
  StreamSubscription? _groupsSub;
  StreamSubscription? _reportPeopleSub;
  final Map<String, StreamSubscription> _groupMsgSubs = {};
  final Map<String, List<ChatMessage>> _groupMsgs = {};
  List<ChatMessage>? _mainChats;

  void _cancelGroupStreams() {
    _groupsSub?.cancel();
    _groupsSub = null;
    _reportPeopleSub?.cancel();
    _reportPeopleSub = null;
    for (final s in _groupMsgSubs.values) {
      s.cancel();
    }
    _groupMsgSubs.clear();
    _groupMsgs.clear();
    _groupsLoaded = false;
    if (FirebaseEmployeeService.isFirebaseAvailable) _chatGroups = [];
  }

  void _subscribeGroups() {
    final me = _activeEmpId;
    _groupsSub = _firebaseEmployeeService.streamChatGroups(me).listen((groups) {
      if (_activeEmpId != me) return;
      _chatGroups = groups;
      _groupsLoaded = true;
      _chatMessages = _chatMessages.where((m) => !m.isInMadeGroup || isInChatGroup(m.receiverId)).toList();
      _followGroupMessages();
      notifyListeners();
    }, onError: (Object e) => debugPrint('Groups note: $e'));
    _reportPeopleSub = _firebaseEmployeeService.streamDoc('app_settings', 'daily_report_people').listen((d) {
      final removed = d?['removed'];
      _reportsRemoved = removed is List ? {for (final x in removed) '$x'} : {...defaultReportsRemoved};
      notifyListeners();
    }, onError: (Object e) => debugPrint('Report people note: $e'));
  }

  /// Listens to the messages of each group this person is in, and stops for
  /// the others.
  void _followGroupMessages() {
    final mine = {
      for (final g in _chatGroups)
        if (g.isMember(_activeEmpId)) g.id: g,
    };
    var dropped = false;
    for (final id in _groupMsgSubs.keys.toList()) {
      if (mine.containsKey(id)) continue;
      _groupMsgSubs.remove(id)?.cancel();
      _groupMsgs.remove(id);
      dropped = true;
    }
    for (final g in mine.values) {
      // Not before the server has the group (or the acceptance): it would
      // refuse the messages.
      if (g.pending || _groupMsgSubs.containsKey(g.id)) continue;
      final me = _activeEmpId;
      _groupMsgSubs[g.id] = _firebaseEmployeeService.streamGroupMessages(g.id).listen((msgs) {
        if (_activeEmpId != me) return;
        // What was there before is not announced again.
        if (!_groupMsgs.containsKey(g.id)) _notifiedChatMessageIds.addAll(msgs.map((m) => m.id));
        _groupMsgs[g.id] = msgs;
        _mergeRemoteChats();
      }, onError: (Object e) {
        debugPrint('Group messages note: $e');
        _groupMsgSubs.remove(g.id)?.cancel();
        Future<void>.delayed(const Duration(seconds: 15), () {
          if (_activeEmpId == me && _groupsSub != null) _followGroupMessages();
        });
      });
    }
    if (dropped) _mergeRemoteChats();
  }

  void _mergeRemoteChats() {
    final main = _mainChats;
    if (main == null) return;
    _onRemoteChats([...main, for (final list in _groupMsgs.values) ...list]);
  }

  bool get canMakeChatGroups => _iAmCeo;

  ChatGroup? chatGroup(String id) => _chatGroups.where((g) => g.id == id).firstOrNull;

  bool isInChatGroup(String id) => chatGroup(id)?.isMember(_activeEmpId) ?? false;

  /// The groups this person is in, the latest talked in first.
  List<ChatGroup> get myChatGroups {
    final out = _chatGroups.where((g) => g.isMember(_activeEmpId)).toList();
    final at = {for (final g in out) g.id: getLastMessageWith(g.id)?.timestamp ?? g.createdAt};
    out.sort((a, b) => at[b.id]!.compareTo(at[a.id]!));
    return out;
  }

  /// Groups waiting for this person's answer.
  List<ChatGroup> get chatInvites => _chatGroups.where((g) => g.isInvited(_activeEmpId)).toList();

  /// Everyone the CEO can invite.
  List<Employee> get invitablePeople => _employees.where((e) => !e.isCeo && e.id != _activeEmpId).toList();

  void _setGroup(ChatGroup g) {
    final i = _chatGroups.indexWhere((x) => x.id == g.id);
    _chatGroups = [..._chatGroups];
    i == -1 ? _chatGroups.add(g) : _chatGroups[i] = g;
    notifyListeners();
  }

  List<String> _realPeople(Iterable<String> ids) {
    final want = ids.toSet();
    return [
      for (final e in invitablePeople)
        if (want.contains(e.id)) e.id,
    ];
  }

  void _sendGroupInviteNotice(ChatGroup g, List<String> ids) {
    if (ids.isEmpty) return;
    final notice = CompanyNotification(
      id: 'NOTIF-GRP-${DateTime.now().microsecondsSinceEpoch}',
      title: '👥 Group invitation: ${g.name}',
      content: '${currentEmployee.name} invited you to the chat group "${g.name}". Open Team Chat to accept or decline.',
      type: CompanyNotificationType.broadcastNotice,
      timestamp: DateTime.now(),
      senderName: currentEmployee.name,
      senderRole: currentEmployee.straightCutRole,
      isRead: false,
      targetEmpIds: ids,
    );
    _companyNotifications.insert(0, notice);
    _notifiedCompanyNotifIds.add(notice.id);
    _firebaseEmployeeService
        .saveCompanyNotification(notice)
        .catchError((Object e) => debugPrint('Group invitation notice note: $e'));
  }

  /// Makes a group with the CEO in it and invites [invite]. Returns the new
  /// group, or why it was not made.
  ({ChatGroup? group, String? error}) createChatGroup(String name, Iterable<String> invite) {
    if (!canMakeChatGroups) return (group: null, error: 'Only the CEO can make a group.');
    final clean = name.trim().replaceAll(RegExp(r'\s+'), ' ').replaceAll('|', '/');
    if (clean.isEmpty) return (group: null, error: 'Give the group a name.');
    final people = _realPeople(invite);
    if (people.isEmpty) return (group: null, error: 'Choose at least one person to invite.');
    final now = DateTime.now();
    final g = ChatGroup(
      id: '${ChatGroup.idPrefix}${now.microsecondsSinceEpoch}',
      name: clean,
      createdBy: _activeEmpId,
      createdByName: currentEmployee.name,
      createdAt: now,
      members: [_activeEmpId],
      invited: people,
      joinedAt: {_activeEmpId: now},
    );
    _setGroup(g);
    _firebaseEmployeeService.createChatGroup(g);
    _sendGroupInviteNotice(g, people);
    return (group: g, error: null);
  }

  /// Invites more people (also ones who said no or left before). Returns how
  /// many were invited.
  int inviteToChatGroup(String groupId, Iterable<String> ids) {
    final g = chatGroup(groupId);
    if (g == null || !canMakeChatGroups) return 0;
    final people = [
      for (final id in _realPeople(ids))
        if (!g.isMember(id) && !g.isInvited(id)) id,
    ];
    if (people.isEmpty) return 0;
    _setGroup(g.copyWith(
      invited: [...g.invited, ...people],
      declined: g.declined.where((x) => !people.contains(x)).toList(),
    ));
    _firebaseEmployeeService.changeChatGroup(groupId, add: {'invited': people}, remove: {'declined': people});
    _sendGroupInviteNotice(g, people);
    return people.length;
  }

  /// The CEO takes someone out of a group, or takes back an invitation.
  void removeFromChatGroup(String groupId, String empId) {
    final g = chatGroup(groupId);
    if (g == null || !canMakeChatGroups || empId == g.createdBy) return;
    List<String> without(List<String> l) => l.where((x) => x != empId).toList();
    _setGroup(g.copyWith(members: without(g.members), invited: without(g.invited), declined: without(g.declined)));
    _firebaseEmployeeService.changeChatGroup(groupId, remove: {
      'members': [empId],
      'invited': [empId],
      'declined': [empId],
    });
  }

  String? renameChatGroup(String groupId, String name) {
    final g = chatGroup(groupId);
    if (g == null || !canMakeChatGroups) return 'Only the CEO can rename a group.';
    final clean = name.trim().replaceAll(RegExp(r'\s+'), ' ').replaceAll('|', '/');
    if (clean.isEmpty) return 'Give the group a name.';
    if (clean == g.name) return null;
    _setGroup(g.copyWith(name: clean));
    _firebaseEmployeeService.changeChatGroup(groupId, name: clean);
    return null;
  }

  /// Deletes a group and everything said in it, for everyone.
  void deleteChatGroup(String groupId) {
    if (!canMakeChatGroups || chatGroup(groupId) == null) return;
    _dropGroup(groupId);
    _firebaseEmployeeService.deleteChatGroup(groupId);
  }

  void _dropGroup(String groupId) {
    _chatGroups = _chatGroups.where((g) => g.id != groupId).toList();
    _groupMsgSubs.remove(groupId)?.cancel();
    _groupMsgs.remove(groupId);
    _chatMessages = _chatMessages.where((m) => m.receiverId != groupId).toList();
    _saveChatsToLocal();
    notifyListeners();
  }

  /// The signed-in person's own answer to an invitation.
  void answerChatInvite(String groupId, {required bool accept}) {
    final g = chatGroup(groupId);
    final me = _activeEmpId;
    if (g == null || !g.isInvited(me)) return;
    _setGroup(g.copyWith(
      invited: g.invited.where((x) => x != me).toList(),
      members: accept ? [...g.members, me] : null,
      declined: accept ? null : [...g.declined, me],
      joinedAt: accept ? {...g.joinedAt, me: DateTime.now()} : null,
    ));
    _firebaseEmployeeService.changeChatGroup(
      groupId,
      add: {
        accept ? 'members' : 'declined': [me],
      },
      remove: {
        'invited': [me],
      },
      joined: accept ? me : null,
    );
  }

  /// Leaves a group (the CEO deletes it instead).
  void leaveChatGroup(String groupId) {
    final g = chatGroup(groupId);
    final me = _activeEmpId;
    if (g == null || !g.isMember(me) || g.createdBy == me) return;
    _setGroup(g.copyWith(members: g.members.where((x) => x != me).toList(), declined: [...g.declined, me]));
    _groupMsgSubs.remove(groupId)?.cancel();
    _groupMsgs.remove(groupId);
    _chatMessages = _chatMessages.where((m) => m.receiverId != groupId).toList();
    _saveChatsToLocal();
    _firebaseEmployeeService.changeChatGroup(
      groupId,
      add: {
        'declined': [me],
      },
      remove: {
        'members': [me],
      },
    );
  }

  /// The CEO and team leads can remove reports they do not need.
  bool get canDeleteReports => _iAmCeo || isTeamLead;

  /// The CEO's delete removes a report for everyone; a team lead's only from
  /// their own list.
  bool get deletesReportsForEveryone => _iAmCeo;

  /// Reports a team lead removed from their own list (kept on this phone).
  final Set<String> _hiddenReports = {};
  String? _hiddenReportsFor;
  String get _hiddenReportsKey => 'hidden_reports_${_activeEmpId.trim().toLowerCase()}';

  Future<void> _loadHiddenReports() async {
    final who = _activeEmpId;
    if (_hiddenReportsFor == who) return;
    _hiddenReportsFor = who;
    _hiddenReports.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_activeEmpId != who) return;
      _hiddenReports.addAll(prefs.getStringList(_hiddenReportsKey) ?? const []);
      if (_hiddenReports.isNotEmpty) notifyListeners();
    } catch (e) {
      debugPrint('Hidden reports note: $e');
    }
  }

  /// The 9 PM reports this person gets, newest day first (people in
  /// alphabetical order inside a day).
  List<ChatMessage> get dailyReports {
    _loadHiddenReports();
    final out = _chatMessages.where((m) => m.isDailyReport && _reportShown(m)).toList();
    out.sort((a, b) {
      final d = (b.reportDate ?? '').compareTo(a.reportDate ?? '');
      return d != 0 ? d : a.timestamp.compareTo(b.timestamp);
    });
    return out;
  }

  /// Removes the chosen reports: for everyone when the CEO does it, from
  /// their own list when a team lead does. Returns how many were removed.
  int deleteDailyReports(Iterable<String> ids) {
    if (!canDeleteReports) return 0;
    _loadHiddenReports();
    final chosen = ids.toSet();
    final mine = _chatMessages.where((m) => m.isDailyReport && chosen.contains(m.id) && _reportShown(m)).toList();
    if (mine.isEmpty) return 0;
    if (deletesReportsForEveryone) {
      final gone = mine.map((m) => m.id).toSet();
      _chatMessages = _chatMessages.where((m) => !gone.contains(m.id)).toList();
      for (final id in gone) {
        _firebaseEmployeeService.deleteDoc('mn_team_chats', id, what: 'report');
      }
    } else {
      _hiddenReports.addAll(mine.map((m) => m.id));
      // Only the latest few thousand are kept.
      final key = _hiddenReportsKey;
      final add = mine.map((m) => m.id).toList();
      SharedPreferences.getInstance().then((p) {
        // Merged with what is stored (the stored list may still be loading).
        final keep = {...?p.getStringList(key), ...add}.toList()..sort();
        return p.setStringList(key, keep.length > 3000 ? keep.sublist(keep.length - 3000) : keep);
      }).catchError((Object e) {
        debugPrint('Hidden reports save note: $e');
        return false;
      });
    }
    notifyListeners();
    return mine.length;
  }

  /// Returns messages for a specific conversation thread (either 'ALL_HANDS' or a peer empId)
  List<ChatMessage> getConversation(String peerId) {
    if (ChatGroup.isId(peerId) && !isInChatGroup(peerId)) return const [];
    if (ChatMessage.isGroupId(peerId)) {
      final msgs = _chatMessages.where((m) => m.receiverId == peerId && _reportShown(m)).toList();
      msgs.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      return msgs;
    }
    final cleanPeer = peerId.trim().toLowerCase();
    final cleanActive = _activeEmpId.trim().toLowerCase();
    final msgs = _chatMessages.where((m) {
      final s = m.senderId.trim().toLowerCase();
      final r = m.receiverId.trim().toLowerCase();
      return (s == cleanActive && r == cleanPeer) || (s == cleanPeer && r == cleanActive);
    }).toList();
    msgs.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return msgs;
  }

  /// Get the last message exchanged with a peer or in All-Hands
  ChatMessage? getLastMessageWith(String peerId) {
    final conv = getConversation(peerId);
    if (conv.isEmpty) return null;
    return conv.last;
  }

  /// Unread messages count for a specific thread
  int getUnreadChatCountFor(String peerId) {
    final cleanPeer = peerId.trim().toLowerCase();
    final cleanActive = _activeEmpId.trim().toLowerCase();
    if (ChatMessage.isGroupId(peerId)) {
      final joined = ChatGroup.isId(peerId) ? chatGroup(peerId)?.joinedAt[_activeEmpId] : null;
      return _chatMessages
          .where(
            (m) =>
                m.receiverId == peerId &&
                _reportShown(m) &&
                m.senderId.toLowerCase() != cleanActive &&
                !m.isReadBy(_activeEmpId) &&
                (joined == null || m.timestamp.isAfter(joined)) &&
                !_isBeforeMyJoin(m.timestamp),
          )
          .length;
    }
    return _chatMessages
        .where(
          (m) =>
              m.senderId.toLowerCase() == cleanPeer &&
              m.receiverId.toLowerCase() == cleanActive &&
              !m.isReadBy(_activeEmpId),
        )
        .length;
  }

  /// Total unread chat count across all conversations
  int get unreadTotalChatCount {
    int total = 0;
    // Check All Hands
    total += getUnreadChatCountFor('ALL_HANDS');
    if (!isChatMuted(ChatMessage.dailyReportsId)) {
      total += getUnreadChatCountFor(ChatMessage.dailyReportsId);
    }
    total += chatInvites.length;
    for (final g in _chatGroups) {
      if (g.isMember(_activeEmpId) && !isChatMuted(g.id)) total += getUnreadChatCountFor(g.id);
    }
    // Check individual peers
    final Set<String> checkedPeers = {};
    for (final emp in _employees) {
      if (emp.id == _activeEmpId) continue;
      if (checkedPeers.add(emp.id)) {
        total += getUnreadChatCountFor(emp.id);
      }
    }
    return total;
  }

  /// Sender id for automatic MN Family lines in the group chat.
  static const familyBotId = 'MN_FAMILY';

  /// An automatic joined / relieved line older versions posted in the group
  /// chat. These are not shown.
  static bool isStaffMovementLine(ChatMessage m) =>
      m.senderId == familyBotId || CompanyNotification.isStaffMovementText(m.text);

  Future<void> sendChatMessage({
    required String receiverId,
    required String text,
    String? attachmentType,
    String? attachmentUrl,
    String? replyToId,
    String? replyToSenderName,
    String? replyToText,
  }) async {
    var cleanText = text.trim();
    if (cleanText.isEmpty && (attachmentUrl == null || attachmentUrl.isEmpty)) {
      return;
    }
    if (cleanText.isEmpty) {
      cleanText = attachmentType == 'image' ? '📷 Photo' : (attachmentType == 'pdf' ? '📄 Document.pdf' : 'Attachment');
    }

    final currentEmp = currentEmployee;
    // Two sent in the same millisecond must not share an id.
    var stamp = DateTime.now().millisecondsSinceEpoch;
    // A group's message carries the group's id (it is kept inside the group).
    // Sender included there: two people can write in the same millisecond.
    final inGroup = ChatGroup.isId(receiverId);
    if (inGroup && !isInChatGroup(receiverId)) return;
    final me = _activeEmpId.replaceAll(RegExp('[^A-Za-z0-9-]'), '');
    String idFor(int s) => inGroup ? '$receiverId~MSG-$s-$me' : 'MSG-$s';
    while (_chatMessages.any((m) => m.id == idFor(stamp))) {
      stamp++;
    }
    final newMsg = ChatMessage(
      id: idFor(stamp),
      senderId: _activeEmpId,
      senderName: currentEmp.name,
      senderRole: currentEmp.straightCutRole,
      receiverId: receiverId,
      text: cleanText,
      timestamp: DateTime.now(),
      isRead: false,
      readBy: [_activeEmpId],
      likedBy: [],
      attachmentType: attachmentType,
      attachmentUrl: attachmentUrl,
      replyToId: replyToId,
      replyToSenderName: replyToSenderName,
      replyToText: replyToText,
    );

    _chatMessages.add(newMsg);
    _notifiedChatMessageIds.add(newMsg.id);
    notifyListeners();

    _saveChatsToLocal();
    _firebaseEmployeeService.saveChatMessage(newMsg).catchError((err) {
      debugPrint('Firestore saveChatMessage note: $err');
    });
  }

  /// Changes the words of a message the signed-in person sent; everyone sees
  /// the new text, marked "edited". Returns null, or why it was not changed.
  String? editChatMessage(String messageId, String text) {
    final idx = _chatMessages.indexWhere((m) => m.id == messageId);
    if (idx == -1) return 'This message is no longer here.';
    final msg = _chatMessages[idx];
    if (!msg.canEdit(_activeEmpId)) return 'You can edit only the messages you sent.';
    var clean = text.trim();
    if (clean.isEmpty) {
      if (msg.attachmentType != 'image') return 'Write the message.';
      clean = ChatMessage.photoText;
    }
    if (clean == msg.text) return null;
    final now = DateTime.now();
    _chatMessages[idx] = msg.copyWith(text: clean, editedAt: now);
    notifyListeners();
    _saveChatsToLocal();
    _firebaseEmployeeService.editChatMessage(messageId, clean, now);
    return null;
  }

  Future<void> markConversationAsRead(String peerId) async {
    final cleanPeer = peerId.trim().toLowerCase();
    final cleanActive = _activeEmpId.trim().toLowerCase();
    bool changed = false;

    for (int i = 0; i < _chatMessages.length; i++) {
      final m = _chatMessages[i];
      final isTarget = ChatMessage.isGroupId(peerId)
          ? (m.receiverId == peerId && m.senderId.toLowerCase() != cleanActive && _reportShown(m))
          : (m.senderId.toLowerCase() == cleanPeer && m.receiverId.toLowerCase() == cleanActive);

      if (isTarget && !m.isReadBy(_activeEmpId)) {
        final updatedReadBy = List<String>.from(m.readBy)..add(_activeEmpId);
        _chatMessages[i] = m.copyWith(isRead: true, readBy: updatedReadBy);
        changed = true;
        _firebaseEmployeeService.markChatMessageRead(m.id, _activeEmpId);
      }
    }

    if (changed) {
      _saveChatsToLocal();
      notifyListeners();
    }
  }

  /// Toggle the signed-in user's [emoji] reaction on a chat message.
  void toggleChatReaction(String messageId, String emoji) {
    final idx = _chatMessages.indexWhere((m) => m.id == messageId);
    if (idx == -1 || _activeEmpId.isEmpty) return;
    final msg = _chatMessages[idx];
    final entry = '$_activeEmpId|$emoji';
    final add = !msg.reactions.contains(entry);
    final updated = List<String>.from(msg.reactions);
    if (add) {
      updated.add(entry);
    } else {
      updated.remove(entry);
    }
    _chatMessages[idx] = msg.copyWith(reactions: updated);
    notifyListeners();
    _firebaseEmployeeService.setChatReaction(messageId, _activeEmpId, emoji, add);
  }

  Future<void> toggleChatMessageLike(String messageId) async {
    final idx = _chatMessages.indexWhere((m) => m.id == messageId);
    if (idx == -1) return;

    final msg = _chatMessages[idx];
    final updatedLikes = List<String>.from(msg.likedBy);
    if (updatedLikes.any((id) => id.toLowerCase() == _activeEmpId.toLowerCase())) {
      updatedLikes.removeWhere((id) => id.toLowerCase() == _activeEmpId.toLowerCase());
    } else {
      updatedLikes.add(_activeEmpId);
    }

    _chatMessages[idx] = msg.copyWith(likedBy: updatedLikes);
    notifyListeners();

    _saveChatsToLocal();
    _firebaseEmployeeService.toggleChatMessageLike(messageId, _activeEmpId).catchError((err) {
      debugPrint('Firestore toggleChatMessageLike note: $err');
    });
  }

  /// Pin a chat message for a specific duration ('8_hours', '1_week', '1_month', 'forever')
  Future<void> pinChatMessage(String messageId, {required String duration}) async {
    DateTime? until;
    final now = DateTime.now();
    switch (duration) {
      case '8_hours':
        until = now.add(const Duration(hours: 8));
        break;
      case '1_week':
        until = now.add(const Duration(days: 7));
        break;
      case '1_month':
        until = now.add(const Duration(days: 30));
        break;
      case 'forever':
      default:
        until = null;
        break;
    }

    final idx = _chatMessages.indexWhere((m) => m.id == messageId);
    if (idx != -1) {
      final target = _chatMessages[idx];
      // Unpin any previously pinned message in this same conversation
      for (int i = 0; i < _chatMessages.length; i++) {
        final m = _chatMessages[i];
        final isSameConvo = target.isGroupChat
            ? m.receiverId == target.receiverId
            : ((m.senderId == target.senderId && m.receiverId == target.receiverId) ||
                  (m.senderId == target.receiverId && m.receiverId == target.senderId));
        if (isSameConvo && m.isPinned && m.id != messageId) {
          _chatMessages[i] = m.copyWith(isPinned: false, pinnedUntil: null);
          _firebaseEmployeeService.unpinChatMessage(m.id);
        }
      }

      _chatMessages[idx] = target.copyWith(
        isPinned: true,
        pinnedUntil: until,
        pinnedBy: currentEmployee.name,
        pinnedAt: now,
      );
      _saveChatsToLocal();
      notifyListeners();

      _firebaseEmployeeService.pinChatMessage(messageId, until: until, pinnedBy: currentEmployee.name).catchError((
        err,
      ) {
        debugPrint('Firestore pinChatMessage error: $err');
      });
    }
  }

  /// Unpin a chat message
  Future<void> unpinChatMessage(String messageId) async {
    final idx = _chatMessages.indexWhere((m) => m.id == messageId);
    if (idx != -1) {
      _chatMessages[idx] = _chatMessages[idx].copyWith(isPinned: false, pinnedUntil: null, pinnedBy: null);
      _saveChatsToLocal();
      notifyListeners();

      _firebaseEmployeeService.unpinChatMessage(messageId).catchError((err) {
        debugPrint('Firestore unpinChatMessage error: $err');
      });
    }
  }

  /// Get currently active pinned message for a conversation
  ChatMessage? getActivePinnedMessage(String peerId) {
    final cleanPeer = peerId.trim().toLowerCase();
    final cleanActive = _activeEmpId.trim().toLowerCase();

    final matches = _chatMessages.where((m) {
      if (!m.isCurrentlyPinned) return false;
      if (ChatMessage.isGroupId(peerId)) {
        return m.receiverId == peerId;
      } else {
        return (m.senderId.toLowerCase() == cleanPeer && m.receiverId.toLowerCase() == cleanActive) ||
            (m.senderId.toLowerCase() == cleanActive && m.receiverId.toLowerCase() == cleanPeer);
      }
    }).toList();

    if (matches.isEmpty) return null;
    matches.sort((a, b) => (b.pinnedAt ?? b.timestamp).compareTo(a.pinnedAt ?? a.timestamp));
    return matches.first;
  }

  /// Check whether there are unread messages where the current user is mentioned
  int getUnreadMentionCountFor(String peerId) {
    final cleanPeer = peerId.trim().toLowerCase();
    final currentName = currentEmployee.name;

    return _chatMessages.where((m) {
      final matchesPeer = ChatMessage.isGroupId(peerId)
          ? m.receiverId == peerId
          : (m.senderId.toLowerCase() == cleanPeer && m.receiverId.toLowerCase() == _activeEmpId.toLowerCase());
      if (!matchesPeer) return false;
      if (m.isReadBy(_activeEmpId)) return false;
      return m.mentionsUser(_activeEmpId, currentName);
    }).length;
  }

  bool hasUnreadMention(String peerId) {
    return getUnreadMentionCountFor(peerId) > 0;
  }

  Future<void> _loadLocalChats() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final chatsRaw = prefs.getString(_chatsStorageKey);
      if (chatsRaw != null && chatsRaw.isNotEmpty) {
        final decoded = jsonDecode(chatsRaw) as List?;
        if (decoded != null && decoded.isNotEmpty) {
          final loaded = decoded
              .map((e) => ChatMessage.fromJson(Map<String, dynamic>.from(e as Map)))
              .where(
                (m) =>
                    !m.id.startsWith('SEED-MSG') &&
                    !m.text.contains('Online Department is active') &&
                    !isStaffMovementLine(m),
              )
              .toList();
          _chatMessages = loaded;
          notifyListeners();
        }
      }
    } catch (e) {
      debugPrint('Error loading chats: $e');
    }
  }

  Future<void> _saveChatsToLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cleanMsgs = _chatMessages
          .where((m) => !m.id.startsWith('SEED-MSG') && !m.text.contains('Online Department is active'))
          .toList();
      final encoded = jsonEncode(cleanMsgs.map((m) => m.toJson()).toList());
      await prefs.setString(_chatsStorageKey, encoded);
    } catch (e) {
      debugPrint('Error saving chats: $e');
    }
  }

  // --- Personal Notes Storage & Actions (100% private to _activeEmpId) ---
  static const String _personalNotesStorageKey = 'mn_personal_notes_storage_v1';
  static const String _dismissedNotifsStorageKey = 'mn_dismissed_notifs_storage_v1';

  static const String _clearedNoticesStorageKey = 'mn_cleared_notices_v1';

  Future<void> _saveClearedNotices() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_clearedNoticesStorageKey, jsonEncode(_clearedNoticeIds));
    } catch (e) {
      debugPrint('Error saving cleared notices: $e');
    }
  }

  Future<void> _loadLocalPersonalNotesAndDismissed() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final clearedRaw = prefs.getString(_clearedNoticesStorageKey);
      if (clearedRaw != null && clearedRaw.isNotEmpty) {
        for (final e in (jsonDecode(clearedRaw) as Map).entries) {
          final now = _clearedNoticeIds['${e.key}'] ?? const <String>[];
          _clearedNoticeIds['${e.key}'] = {for (final x in e.value as List) '$x', ...now}.toList();
        }
      }
      final notesRaw = prefs.getString(_personalNotesStorageKey);
      if (notesRaw != null && notesRaw.isNotEmpty) {
        final decoded = jsonDecode(notesRaw) as List?;
        if (decoded != null) {
          _personalNotes = decoded.map((e) => PersonalNote.fromJson(Map<String, dynamic>.from(e as Map))).toList();
        }
      }
      final dismissedRaw = prefs.getString(_dismissedNotifsStorageKey);
      if (dismissedRaw != null && dismissedRaw.isNotEmpty) {
        final decoded = jsonDecode(dismissedRaw) as Map<String, dynamic>?;
        if (decoded != null) {
          for (int i = 0; i < _companyNotifications.length; i++) {
            final n = _companyNotifications[i];
            if (decoded.containsKey(n.id)) {
              final emps = List<String>.from(decoded[n.id] as List? ?? []);
              final merged = {...n.dismissedByStaffIds, ...emps}.toList();
              _companyNotifications[i] = n.copyWith(dismissedByStaffIds: merged);
            }
          }
        }
      }
      notifyListeners();
    } catch (e) {
      debugPrint('Error loading personal notes/dismissed: $e');
    }
  }

  Future<void> _savePersonalNotesToLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(_personalNotes.map((n) => n.toJson()).toList());
      await prefs.setString(_personalNotesStorageKey, encoded);
    } catch (e) {
      debugPrint('Error saving personal notes: $e');
    }
  }

  Future<void> _saveDismissedNotificationsToLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final map = <String, List<String>>{};
      for (final n in _companyNotifications) {
        if (n.dismissedByStaffIds.isNotEmpty) {
          map[n.id] = n.dismissedByStaffIds;
        }
      }
      await prefs.setString(_dismissedNotifsStorageKey, jsonEncode(map));
    } catch (e) {
      debugPrint('Error saving dismissed notifications: $e');
    }
  }

  void addPersonalNote({required String title, required String content, int colorIndex = 0, bool isPinned = false}) {
    final now = DateTime.now();
    final note = PersonalNote(
      id: 'NOTE-${now.millisecondsSinceEpoch}',
      ownerEmpId: _activeEmpId,
      title: title.trim().isNotEmpty ? title.trim() : 'Untitled Note',
      content: content.trim(),
      createdAt: now,
      updatedAt: now,
      colorIndex: colorIndex,
      isPinned: isPinned,
    );
    _personalNotes.insert(0, note);
    notifyListeners();
    _savePersonalNotesToLocal();
    _firebaseEmployeeService.savePersonalNote(note.toJson());
  }

  void updatePersonalNote({required String noteId, String? title, String? content, int? colorIndex, bool? isPinned}) {
    final idx = _personalNotes.indexWhere((n) => n.id == noteId && n.ownerEmpId == _activeEmpId);
    if (idx != -1) {
      final curr = _personalNotes[idx];
      _personalNotes[idx] = curr.copyWith(
        title: title != null && title.trim().isNotEmpty ? title.trim() : curr.title,
        content: content != null ? content.trim() : curr.content,
        colorIndex: colorIndex ?? curr.colorIndex,
        isPinned: isPinned ?? curr.isPinned,
        updatedAt: DateTime.now(),
      );
      notifyListeners();
      _savePersonalNotesToLocal();
      _firebaseEmployeeService.savePersonalNote(_personalNotes[idx].toJson());
    }
  }

  /// Removes the note; returns it so "Undo" can put it back (null: not found).
  PersonalNote? deletePersonalNote(String noteId) {
    final idx = _personalNotes.indexWhere((n) => n.id == noteId && n.ownerEmpId == _activeEmpId);
    if (idx == -1) return null;
    final removed = _personalNotes.removeAt(idx);
    notifyListeners();
    _savePersonalNotesToLocal();
    _firebaseEmployeeService.deletePersonalNote(noteId);
    return removed;
  }

  /// "Undo" after deleting a note: the same note again, same ID, saved on the
  /// phone and on the server.
  void restorePersonalNote(PersonalNote note) {
    if (note.ownerEmpId != _activeEmpId || _personalNotes.any((n) => n.id == note.id)) return;
    _personalNotes.insert(0, note);
    notifyListeners();
    _savePersonalNotesToLocal();
    _firebaseEmployeeService.savePersonalNote(note.toJson());
  }

  /// Merge this user's notes from Firestore with the on-device copy (newest
  /// edit wins) and upload any notes that only existed on this device.
  Future<void> syncPersonalNotes() async {
    final me = _activeEmpId;
    if (me.isEmpty) return;
    final remote = await _firebaseEmployeeService.loadPersonalNotes(me);
    if (remote == null || me != _activeEmpId) return;
    final remoteById = <String, PersonalNote>{};
    for (final m in remote) {
      try {
        final n = PersonalNote.fromJson(m);
        remoteById[n.id] = n;
      } catch (_) {}
    }
    // Ids this device has already seen in the cloud. A previously synced note
    // that is now missing remotely was deleted on another device: drop it
    // instead of re-uploading it.
    final syncedKey = 'mn_notes_synced_ids_$me';
    Set<String> previouslySynced = {};
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      previouslySynced = (prefs.getStringList(syncedKey) ?? const []).toSet();
    } catch (_) {}
    final localMine = _personalNotes.where((n) => n.ownerEmpId == me).toList();
    for (final local in localMine) {
      final r = remoteById[local.id];
      if (r == null && previouslySynced.contains(local.id)) continue;
      if (r == null || local.updatedAt.isAfter(r.updatedAt)) {
        _firebaseEmployeeService.savePersonalNote(local.toJson());
        remoteById[local.id] = local;
      }
    }
    try {
      await prefs?.setStringList(syncedKey, remoteById.keys.toList());
    } catch (_) {}
    _personalNotes = [..._personalNotes.where((n) => n.ownerEmpId != me), ...remoteById.values];
    notifyListeners();
    _savePersonalNotesToLocal();
  }

  void togglePinPersonalNote(String noteId) {
    final idx = _personalNotes.indexWhere((n) => n.id == noteId && n.ownerEmpId == _activeEmpId);
    if (idx != -1) {
      final curr = _personalNotes[idx];
      _personalNotes[idx] = curr.copyWith(isPinned: !curr.isPinned, updatedAt: DateTime.now());
      notifyListeners();
      _savePersonalNotesToLocal();
      _firebaseEmployeeService.savePersonalNote(_personalNotes[idx].toJson());
    }
  }

  // ---- Who a notice is for ----
  /// Team leads of the online team (the OTM) plus any lead of [dept].
  Set<String> _teamLeadIdsFor(String dept) {
    final d = dept.trim().toLowerCase();
    final online = isOnlineDept(dept);
    return {
      if (online) 'MN-TL1002',
      ..._employees
          .where(
            (e) => e.isTeamLead && (e.dept.trim().toLowerCase() == d || (online && (e.isOtm || isOnlineDept(e.dept)))),
          )
          .map((e) => e.id),
    };
  }

  /// Everyone working on an online order: its handler, the person it was
  /// moved to, the online team lead and the CEO.
  Set<String> _orderAudience(OnlineOrderModel order) => {
    if (order.handledByEmpId.isNotEmpty) order.handledByEmpId,
    order.primaryResponsibleEmpId,
    if ((order.reallocatedToEmpId ?? '').isNotEmpty) order.reallocatedToEmpId!,
    ..._teamLeadIdsFor('Online Department'),
    ..._ceoIds(),
  };

  /// Team lead's nudge: goes ONLY to the lead's own team members.
  /// Returns how many people it was sent to.
  int nudgeMyTeam(String message) {
    final team = myTeamMembers.map((e) => e.id).where((id) => id != _activeEmpId).toList();
    if (team.isEmpty || message.trim().isEmpty) return 0;
    postBroadcastNotification(
      title: 'Nudge from ${currentEmployee.name}',
      content: message.trim(),
      senderName: currentEmployee.name,
      senderRole: currentEmployee.role,
      targetEmpIds: team,
    );
    return team.length;
  }

  /// Team lead announcement: a titled notice and push to the lead's own
  /// team only. Returns how many people it reached.
  int announceToMyTeam(String title, String message) {
    final team = myTeamMembers.map((e) => e.id).where((id) => id != _activeEmpId).toList();
    if (team.isEmpty || title.trim().isEmpty || message.trim().isEmpty) return 0;
    postBroadcastNotification(
      title: '📣 ${title.trim()}',
      content: message.trim(),
      senderName: currentEmployee.name,
      senderRole: currentEmployee.role,
      targetEmpIds: team,
    );
    return team.length;
  }

  /// Posts a notice. With [targetEmpIds] it reaches only those people;
  /// without, every staff member. The sender never gets their own push.
  void postBroadcastNotification({
    required String title,
    String? content,
    required String senderName,
    required String senderRole,
    List<String>? targetEmpIds,
    String? id,
    bool onlyIfNew = false,
  }) {
    String cleanSender = senderName;
    String cleanRole = senderRole;
    if (cleanSender.toLowerCase().contains('senthil') || cleanSender.toLowerCase().contains('executive ceo')) {
      cleanSender = 'M N Naveenraaj';
      cleanRole = 'Managing Director & CEO';
    }
    final targets = targetEmpIds?.where((t) => t.trim().isNotEmpty).toSet().toList();
    // A notice meant for particular people that ends up with nobody (no one
    // holds that role yet, say) is not sent: an empty list would otherwise
    // reach the whole company. Only a notice sent with no list at all is
    // company-wide.
    if (targets != null && targets.isEmpty) return;
    final notif = CompanyNotification(
      id: id ?? 'NOTIF-${DateTime.now().microsecondsSinceEpoch}-${++_notifSequence}',
      title: title.trim(),
      content: content != null && content.trim().isNotEmpty
          ? content.trim()
          : 'Official announcement from $cleanSender ($cleanRole).',
      type: CompanyNotificationType.broadcastNotice,
      timestamp: DateTime.now(),
      senderName: cleanSender,
      senderRole: cleanRole,
      isRead: false,
      targetEmpIds: targets ?? const [],
    );
    _companyNotifications.removeWhere((n) => n.id == notif.id);
    _companyNotifications.insert(0, notif);
    _notifiedCompanyNotifIds.add(notif.id);
    _notificationMessage = targets == null
        ? 'Notice sent to all staff: "$title"'
        : 'Notice sent to ${targets.length} ${targets.length == 1 ? 'person' : 'people'}: "$title"';
    notifyListeners();
    _firebaseEmployeeService.saveCompanyNotification(notif, onlyIfNew: onlyIfNew).catchError((err) {
      debugPrint('Firestore save notification note: $err');
    });
  }

  /// Asks the online team lead(s) and the CEO to move an order.
  void requestOrderReassignment(OnlineOrderModel order) {
    postBroadcastNotification(
      title: 'Reassignment Request: Order #${order.orderId}',
      content:
          '${currentEmployee.name} asked to reassign ${order.brand} Order #${order.orderId} because the handler is absent.',
      senderName: currentEmployee.name,
      senderRole: currentEmployee.role,
      targetEmpIds: {..._teamLeadIdsFor('Online Department'), ..._ceoIds()}.toList(),
    );
  }

  /// Monthly scorecard saved: tell the CEO and the online team.
  void notifyScorecardUpdated(String monthLabel) {
    postBroadcastNotification(
      title: '📊 Monthly Scorecard Updated',
      content: '${currentEmployee.name} updated the online team scorecard for $monthLabel.',
      senderName: currentEmployee.name,
      senderRole: currentEmployee.role,
      targetEmpIds: {
        ..._ceoIds(),
        ..._employees.where((e) => isOnlineDept(e.dept) && !e.isCeo && !e.isHr).map((e) => e.id),
      }.toList(),
    );
  }

  /// Published daily scorecard: tell the CEO and the online team.
  void notifyDailyScorecardPublished(String dayLabel, int score) {
    postBroadcastNotification(
      title: '📊 Daily Scorecard: $score/100',
      content: '${currentEmployee.name} published the online team scorecard for $dayLabel. Total score $score/100.',
      senderName: currentEmployee.name,
      senderRole: currentEmployee.role,
      targetEmpIds: {
        ..._ceoIds(),
        ..._employees
            .where((e) => (isOnlineDept(e.dept) || e.isExternalSupport) && !e.isCeo && !e.isHr)
            .map((e) => e.id),
      }.toList(),
    );
  }

  /// Who may fill in the daily scorecard: the online team lead (OTM).
  bool get canEditDailyScorecard {
    final me = currentEmployee;
    return me.isTeamLead && (me.isOtm || isOnlineDept(me.dept));
  }

  void notifyAllPendingToDosReminder({required String senderName, required String senderRole}) {
    final notif = CompanyNotification(
      id: 'NOTIF-TD-${DateTime.now().millisecondsSinceEpoch}',
      title: 'Action Required: Complete Today\'s To-Do List! ⏰',
      content:
          '$senderName ($senderRole) has sent a reminder: Please complete all pending To-Do checklist items and SOP proofs before shift close today.',
      type: CompanyNotificationType.todoReminder,
      timestamp: DateTime.now(),
      senderName: senderName,
      senderRole: senderRole,
      isRead: false,
    );
    _companyNotifications.insert(0, notif);
    _notifiedCompanyNotifIds.add(notif.id);
    _firebaseEmployeeService.saveCompanyNotification(notif).catchError((err) {
      debugPrint('Firestore save task notif note: $err');
    });
    PushNotificationService().showNotification(
      id: notif.id,
      title: notif.title,
      body: notif.content,
      payload: notif.id,
    );
    _notificationMessage =
        '🚨 Broadcast dispatched: "Notify All to Complete Today\'s To-Do Lists Pending Works" sent to all phones!';
    notifyListeners();

    _firebaseEmployeeService.saveCompanyNotification(notif).catchError((err) {
      debugPrint('Firestore save todo reminder note: $err');
    });
  }

  // --- Social Cause Actions (5th Pillar) ---
  // ---- Checkpoint 7: social causes ----
  /// Amounts above this need a receipt photo.
  static const double socialCauseReceiptLimit = 1000;

  /// Same person, same title, same day: probably posted twice.
  bool isPossibleDuplicateSocialCause({required String empId, required String title, DateTime? date}) {
    final d = _dayOnly(date ?? DateTime.now());
    final t = title.trim().toLowerCase();
    return _socialCauses.any(
      (c) => c.empId == empId && c.title.trim().toLowerCase() == t && _dayOnly(c.date) == d && !_isRejected(c.status),
    );
  }

  /// Why a social cause cannot be submitted, or null.
  String? socialCauseProblem({required double amountSpent, String? imageUrl}) {
    if (amountSpent > socialCauseReceiptLimit && (imageUrl == null || imageUrl.trim().isEmpty)) {
      return 'Amounts above ₹${socialCauseReceiptLimit.toStringAsFixed(0)} need a receipt photo. Add a photo of the bill or receipt.';
    }
    return null;
  }

  /// Returns why it was refused, or null when submitted.
  String? submitSocialCause({
    required String empId,
    required String employeeName,
    required String employeeRole,
    required String causeType,
    required String title,
    required String description,
    required double amountSpent,
    String? imageUrl,
  }) {
    final problem = socialCauseProblem(amountSpent: amountSpent, imageUrl: imageUrl);
    if (problem != null) {
      _notificationMessage = problem;
      notifyListeners();
      return problem;
    }
    final possibleDuplicate = isPossibleDuplicateSocialCause(empId: empId, title: title);
    final newCause = SocialCauseItem(
      id: 'CAUSE-${DateTime.now().millisecondsSinceEpoch}',
      empId: empId,
      employeeName: employeeName,
      employeeRole: employeeRole,
      causeType: causeType,
      title: title.trim(),
      description: description.trim(),
      amountSpent: amountSpent,
      imageUrl: imageUrl,
      date: DateTime.now(),
      status: 'pending',
      heartsCount: 0,
      isHeartedByCurrentUser: false,
      likedEmpIds: [],
    );
    _socialCauses.insert(0, newCause);
    _notificationMessage = 'Social deed submitted for HR & CEO review!';

    // Executive Acceptance Notification: Dispatch pop-up to CEO and HR
    final ceoHrTargets = <String>{
      'MN-CEO01',
      'MN-HR1001',
      ..._employees.where((e) => e.roleType == 'ceo' || e.roleType == 'hr').map((e) => e.id),
    };
    _acceptancePopups.insert(
      0,
      AcceptancePopupNotification(
        id: 'POP-SC-PEND-${newCause.id}',
        title: '💛 New Social Service: CEO & HR Approval Required',
        message:
            '${possibleDuplicate ? '⚠️ Possible duplicate — same title posted today. ' : ''}'
            '${newCause.employeeName} (${newCause.employeeRole}) posted a social service: "${newCause.title}" (${newCause.causeType}, ₹${newCause.amountSpent.toStringAsFixed(0)}). Awaiting CEO & HR verification.',
        requestType: AcceptanceRequestType.socialCausePending,
        employeeId: newCause.empId,
        employeeName: newCause.employeeName,
        employeeRole: newCause.employeeRole,
        employeeDept: 'Showroom & Online',
        durationOrDays: '₹${newCause.amountSpent.toStringAsFixed(0)}',
        reason: newCause.description,
        approvedBy: 'Pending Review',
        timestamp: DateTime.now(),
        targetRoles: const ['hr', 'ceo'],
        targetEmpIds: ceoHrTargets.toList(),
      ),
    );
    if (isCeo || activeRole.toLowerCase() == 'ceo' || activeRole.toLowerCase() == 'hr') {
      PushNotificationService().showNotification(
        id: 'SC-PEND-${newCause.id}',
        title: '💛 New Social Service: Approval Required',
        body: '${newCause.employeeName} posted "${newCause.title}". Requires CEO & HR verification.',
        payload: 'social_cause_pending',
      );
    }
    notifyListeners();

    _firebaseEmployeeService.saveSocialCause(newCause).catchError((err) {
      debugPrint('Firestore saveSocialCause note: $err');
    });
    return null;
  }

  /// Delete a social cause entry (accessible to author, HR, and CEO)
  Future<void> deleteSocialCause(String causeId) async {
    _socialCauses.removeWhere((c) => c.id == causeId);
    _acceptancePopups.removeWhere((p) => p.id.contains(causeId));
    _companyNotifications.removeWhere((n) => n.actionTag == causeId || n.id.contains(causeId));
    notifyListeners();

    await _firebaseEmployeeService.deleteSocialCause(causeId);
  }

  final Set<String> _approvingCauseIds = {};

  Future<void> approveSocialCause(
    String causeId, {
    required String approvedByName,
    required String approverRole,
  }) async {
    if (_isLoggedIn && !hasPerk((p) => p.canApproveSocialCauses)) {
      _notificationMessage = _perkRefusal((p) => p.canApproveSocialCauses, 'approve social services');
      notifyListeners();
      return;
    }
    if (_approvingCauseIds.contains(causeId)) return;
    final idx = _socialCauses.indexWhere((c) => c.id == causeId);
    if (idx != -1) {
      final old = _socialCauses[idx];
      // Concurrency guard: if already approved, suppress duplicate push notification
      if (old.status == 'approved') {
        debugPrint('Social cause $causeId is already approved. Duplicate notification prevented.');
        return;
      }
      _approvingCauseIds.add(causeId);
      final approvedAt = DateTime.now();
      final approverLabel = '$approvedByName ($approverRole)';

      // Category 4, Item 15: Cross-device Firestore atomic transaction check
      final success = await _firebaseEmployeeService.approveSocialCauseAtomic(
        causeId: causeId,
        approvedByName: approverLabel,
        approverRole: approverRole,
        approvedAt: approvedAt,
      );

      if (success == null) {
        // Not saved (offline / refused / removed): say so instead of
        // showing an approval that the server does not have.
        _approvingCauseIds.remove(causeId);
        _notificationMessage = 'Could not approve this good deed. Check your connection and try again.';
        notifyListeners();
        return;
      }
      if (!success) {
        debugPrint('Another administrator already approved cause $causeId. Aborting duplicate broadcast.');
        _approvingCauseIds.remove(causeId);
        return;
      }

      _socialCauses[idx] = old.copyWith(status: 'approved', approvedByName: approverLabel, approvedAt: approvedAt);

      // Notification is broadcast ONLY upon HR / CEO approval
      final notif = CompanyNotification(
        id: 'NOTIF-SC-${old.id}',
        title: '❤️ Social Service: ${old.employeeName} (${old.employeeRole})',
        content:
            '${old.employeeName} contributed to ${old.causeType} - "${old.title}" (₹${old.amountSpent.toStringAsFixed(0)}). Approved by $approverLabel. Tap to view and send your reaction!',
        type: CompanyNotificationType.socialCause,
        timestamp: approvedAt,
        senderName: approvedByName,
        senderRole: approverRole,
        isRead: false,
        actionTag: old.id,
        likedStaffIds: old.likedEmpIds,
      );

      final existingNotifIdx = _companyNotifications.indexWhere(
        (n) => n.actionTag == causeId || n.id == 'NOTIF-SC-$causeId',
      );
      if (existingNotifIdx != -1) {
        _companyNotifications[existingNotifIdx] = notif;
      } else {
        _companyNotifications.insert(0, notif);
      }
      _notifiedCompanyNotifIds.add(notif.id);

      PushNotificationService().showNotification(
        id: notif.id,
        title: notif.title,
        body: notif.content,
        payload: notif.id,
      );

      // When accepted, the social cause alone MUST be notified as a pop-up notification for ALL existing users!
      _acceptancePopups.insert(
        0,
        AcceptancePopupNotification(
          id: 'POP-SC-APP-${old.id}',
          title: '🌟 Certified Good Deed: ${old.title}',
          message:
              '${old.employeeName} (${old.employeeRole}) completed an inspiring social deed: "${old.title}" (${old.causeType}, ₹${old.amountSpent.toStringAsFixed(0)}). Certified by $approverLabel.',
          requestType: AcceptanceRequestType.socialCauseApproved,
          employeeId: old.empId,
          employeeName: old.employeeName,
          employeeRole: old.employeeRole,
          employeeDept: 'MN Jewel Park',
          durationOrDays: '₹${old.amountSpent.toStringAsFixed(0)}',
          reason: old.description,
          approvedBy: approverLabel,
          timestamp: approvedAt,
          targetRoles: const ['all', 'hr', 'ceo', 'team_lead', 'employee'],
          targetEmpIds: _employees.map((e) => e.id).toList(),
        ),
      );

      _firebaseEmployeeService.saveCompanyNotification(notif).catchError((err) {
        debugPrint('Firestore save notif note: $err');
      });

      _notificationMessage = 'Social deed approved! Notification broadcasted to all mobiles.';
      notifyListeners();
    }
  }

  void rejectSocialCause(String causeId, {required String rejectedByName, required String reviewerRole}) {
    final idx = _socialCauses.indexWhere((c) => c.id == causeId);
    if (idx != -1) {
      final reviewerLabel = '$rejectedByName ($reviewerRole)';
      final reviewedAt = DateTime.now();
      _socialCauses[idx] = _socialCauses[idx].copyWith(
        status: 'rejected',
        approvedByName: reviewerLabel,
        approvedAt: reviewedAt,
      );
      _notificationMessage = 'Social cause record marked as rejected.';
      notifyListeners();

      _firebaseEmployeeService
          .updateSocialCauseStatus(
            causeId: causeId,
            status: 'rejected',
            approvedByName: reviewerLabel,
            approvedAt: reviewedAt,
          )
          .catchError((err) {
            debugPrint('Firestore rejectSocialCause note: $err');
          });
    }
  }

  void toggleSocialCauseReaction(String causeId, {String? reactingEmpId}) {
    final userId = reactingEmpId ?? _activeEmpId;
    if (userId.isEmpty) return;

    // 1. Update in _socialCauses
    final causeIdx = _socialCauses.indexWhere((c) => c.id == causeId);
    if (causeIdx != -1) {
      final item = _socialCauses[causeIdx];
      final updatedLikes = List<String>.from(item.likedEmpIds);
      if (updatedLikes.contains(userId)) {
        updatedLikes.remove(userId);
      } else {
        updatedLikes.add(userId);
      }
      _socialCauses[causeIdx] = item.copyWith(
        likedEmpIds: updatedLikes,
        heartsCount: updatedLikes.length,
        isHeartedByCurrentUser: updatedLikes.contains(_activeEmpId),
      );
      _firebaseEmployeeService.updateSocialCauseLikes(causeId, updatedLikes).catchError((e) {
        debugPrint('Firestore updateSocialCauseLikes note: $e');
      });
    }

    // 2. Synchronize in _companyNotifications where actionTag == causeId or id == causeId
    for (int i = 0; i < _companyNotifications.length; i++) {
      final notif = _companyNotifications[i];
      if (notif.actionTag == causeId || notif.id == causeId || notif.id == 'NOTIF-SC-$causeId') {
        final notifLikes = List<String>.from(notif.likedStaffIds);
        if (notifLikes.contains(userId)) {
          notifLikes.remove(userId);
        } else {
          notifLikes.add(userId);
        }
        _companyNotifications[i] = notif.copyWith(likedStaffIds: notifLikes);
        _firebaseEmployeeService.updateCompanyNotificationLikes(notif.id, notifLikes).catchError((e) {
          debugPrint('Firestore updateCompanyNotificationLikes note: $e');
        });
      }
    }

    notifyListeners();
  }

  void toggleSocialCauseHeart(String causeId) {
    toggleSocialCauseReaction(causeId);
  }

  // --- Employee To-Do Management Actions ---
  void addEmployeePersonalTodo({
    required String empId,
    required String title,
    String category = '',
    required String dueTime,
    String priority = 'Normal',
    DateTime? forDay,
    bool daily = false,
    String? description,
  }) {
    final desc = description?.trim();
    final newTask = TaskItem(
      id: 'TODO-${DateTime.now().millisecondsSinceEpoch}',
      empId: empId,
      title: title.trim(),
      category: category.trim().isEmpty ? (daily ? 'Daily: Personal' : 'Personal') : category.trim(),
      // Daily to-dos come back every day (reset each morning).
      isDefaultSop: daily,
      description: (desc == null || desc.isEmpty) ? null : desc,
      due: dueTime.trim().isEmpty ? '05:00 PM' : dueTime.trim(),
      priority: priority,
      status: 'pending',
      assignedByName: 'Self (Employee Added)',
      assignedByRole: 'employee',
      isImmutable: false,
      // After 9 PM the day's report is out: new to-dos belong to tomorrow.
      forDate: daily ? null : TaskItem.dayKey(TaskItem.clampToPlanningDay(forDay)),
      // Someone in more than one department: the one they are working in.
      dept: empId == currentEmployee.id && worksInManyDepts ? workingDept : null,
    );
    _tasks.insert(0, newTask);
    _notificationMessage = 'Personal to-do added to your daily tasks list!';
    notifyListeners();
    saveDaySummaryNow();

    // Category 1, Item 5: Save personal to-do to Cloud Firestore for cross-device sync
    _firebaseEmployeeService.savePersonalTodo(newTask).catchError((err) {
      debugPrint('Firestore save personal todo note: $err');
    });
  }

  /// Toggle completion state for any task or personal to-do
  void toggleTaskCompletion(String taskId) {
    final idx = _myTaskIndex(taskId);
    // Duties that need a photo are completed from the complete box only.
    if (idx != -1 && _tasks[idx].needsPhotoProof && !_tasks[idx].isCompleted) return;
    // A postponed to-do is locked until it is brought back to today.
    if (idx != -1 && _tasks[idx].isWaitingPostponed && _tasks[idx].misses.isNotEmpty) return;
    if (idx != -1) {
      final isComp = _tasks[idx].status == 'completed';
      if (isComp) {
        _tasks[idx].status = 'pending';
        _tasks[idx].proof = null;
      } else {
        final now = DateTime.now();
        final dateStr = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
        final timeStr =
            '${now.hour % 12 == 0 ? 12 : now.hour % 12}:${now.minute.toString().padLeft(2, '0')} ${now.hour >= 12 ? 'PM' : 'AM'}';
        _tasks[idx].status = 'completed';
        _tasks[idx].lastCompletedDate = dateStr;
        _tasks[idx].proof = TaskProof(
          type: 'text',
          content: noNoteText,
          photoUrl: '',
          timestamp: timeStr,
        );
      }
      if (_tasks[idx].isCompleted) HapticFeedback.lightImpact(); // ticked: a light tap
      if (!_tasks[idx].isDefaultSop) {
        _firebaseEmployeeService.savePersonalTodo(_tasks[idx]).catchError((err) {
          debugPrint('Firestore toggle personal todo note: $err');
        });
      } else {
        _recordTick(_tasks[idx], _tasks[idx].isCompleted ? 'done' : null);
      }
      notifyListeners();
      saveDaySummaryNow();
    }
  }

  /// "Not completed": the person says why, and the to-do moves to [moveTo]
  /// (default tomorrow). A daily to-do is marked missed for today and comes
  /// back tomorrow as usual. The reason stays on the to-do, so the team lead
  /// and the CEO see it (Team To-Dos, history and the 9 PM report).
  /// Returns an error message, or null when done.
  String? markTaskNotCompleted(String taskId, {required String reason, DateTime? moveTo}) {
    final why = reason.trim();
    if (why.length < 3) return 'Please write why it was not completed.';
    if (moveTo == null) return 'Pick the day to move it to.';
    final idx = _myTaskIndex(taskId);
    if (idx == -1) return 'To-do not found.';
    final t = _tasks[idx];
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(moveTo.year, moveTo.month, moveTo.day);
    if (!target.isAfter(today)) return 'Pick a day after today.';
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final toLabel = '${target.day} ${m[target.month - 1]}';
    final at =
        '${now.hour % 12 == 0 ? 12 : now.hour % 12}:${now.minute.toString().padLeft(2, '0')} ${now.hour >= 12 ? 'PM' : 'AM'}';
    final miss = <String, String>{
      'on': TaskItem.dayKey(today),
      'to': TaskItem.dayKey(target),
      'reason': why,
      'by': currentEmployee.name,
      'at': at,
    };
    // Postponed = locked until its day (or until brought back to today).
    final updated = t.copyWith(
      status: 'postponed',
      forDate: t.isDefaultSop ? t.forDate : TaskItem.dayKey(target),
      misses: [...t.misses.where((x) => x['on'] != miss['on']), miss],
      postponeInfo: PostponeInfo(reason: why, postponedTo: toLabel, postponedAt: at),
    );
    updated.proof = null;
    _tasks[idx] = updated;
    _syncTask(updated);
    if (updated.isDefaultSop) {
      _recordTick(updated, 'later');
      // An every-day to-do still comes back as usual tomorrow; today's
      // undone one goes to the chosen day as "yesterday's pending".
      final copy = TaskItem(
        id: 'TODO-${DateTime.now().millisecondsSinceEpoch}-p',
        empId: t.empId,
        title: t.title,
        description: t.description,
        dept: t.dept,
        category: 'Pending from ${today.day} ${m[today.month - 1]}',
        isDefaultSop: false,
        assignedByRole: t.assignedByRole,
        assignedByName: t.assignedByName,
        due: t.due,
        priority: t.priority,
        status: 'postponed',
        isImmutable: false,
        forDate: TaskItem.dayKey(target),
        misses: [miss],
        copyOf: t.id,
        postponeInfo: PostponeInfo(reason: why, postponedTo: toLabel, postponedAt: at),
      );
      _tasks.insert(0, copy);
      _syncTask(copy);
    }
    _notificationMessage = 'Postponed to $toLabel. Your reason is saved.';
    notifyListeners();
    saveDaySummaryNow();
    return null;
  }

  /// Brings a postponed to-do back to today so it can be completed now.
  String? preponeTask(String taskId) {
    final idx = _myTaskIndex(taskId);
    if (idx == -1) return 'To-do not found.';
    final t = _tasks[idx];
    if (!t.isWaitingPostponed) return 'This to-do is not postponed.';
    final today = TaskItem.dayKey(DateTime.now());
    final misses = [
      for (var i = 0; i < t.misses.length; i++)
        i == t.misses.length - 1 ? {...t.misses[i], 'preponed': today} : t.misses[i],
    ];
    final updated = t.copyWith(status: 'pending', forDate: t.isDefaultSop ? t.forDate : today, misses: misses);
    updated.postponeInfo = null;
    _tasks[idx] = updated;
    _syncTask(updated);
    if (t.isDefaultSop) {
      _recordTick(updated, null);
      // Done today after all: drop the "yesterday's pending" copy.
      final copies = _tasks.where((x) => x.copyOf == t.id && x.isWaitingPostponed).toList();
      for (final c in copies) {
        _tasks.remove(c);
        _firebaseEmployeeService.deletePersonalTodo(c.id).catchError((e) => debugPrint('Copy delete note: $e'));
      }
    }
    _notificationMessage = 'Brought back to today. You can complete it now.';
    notifyListeners();
    saveDaySummaryNow();
    return null;
  }

  /// One-day to-dos postponed to a day that has now come: they become normal
  /// to-dos again (the "Postponed from ..." note stays).
  bool _wakePostponed() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final me = {_activeEmpId, currentEmployee.id};
    var changed = false;
    for (var i = 0; i < _tasks.length; i++) {
      final t = _tasks[i];
      if (t.isDefaultSop || !t.isWaitingPostponed) continue;
      final day = t.plannedDay;
      if (day == null || day.isAfter(today)) continue;
      final woke = t.copyWith(status: 'pending');
      woke.postponeInfo = null;
      _tasks[i] = woke;
      if (me.contains(t.empId)) _syncTask(woke);
      changed = true;
    }
    return changed;
  }

  /// Saves how many of a scorecard duty were done today ([count]: push
  /// notifications sent, stories posted ...), and for a campaign today's
  /// [spend] and [leads]. It is done once [count] reaches the day's target
  /// and can go past it. The first count needs a photo when the duty asks
  /// for one. Returns null, or why not.
  String? recordScoreDuty(
    String taskId, {
    required int count,
    String note = '',
    String? photoUrl,
    num? spend,
    int? leads,
  }) {
    final idx = _myTaskIndex(taskId);
    final duty = KonarStore.scoreDutyOf(taskId);
    if (idx == -1 || duty == null) return 'To-do not found.';
    final t = _tasks[idx];
    if (count < 0) return 'The count cannot be below 0.';
    if (count > 99) return 'That count looks too high.';
    if (duty.campaign && count > 0 && (spend == null || leads == null)) {
      return "Write today's spend and the leads it brought.";
    }
    if (spend != null && spend < 0) return 'Spend cannot be below 0.';
    if (leads != null && leads < 0) return 'Leads cannot be below 0.';
    final hasPhoto = (photoUrl ?? '').isNotEmpty || (t.proof?.photoUrl ?? '').isNotEmpty;
    if (count > 0 && t.needsPhotoProof && !hasPhoto) return 'Add a photo as proof.';
    final now = DateTime.now();
    final timeStr =
        '${now.hour % 12 == 0 ? 12 : now.hour % 12}:${now.minute.toString().padLeft(2, '0')} ${now.hour >= 12 ? 'PM' : 'AM'}';
    t.doneCount = count;
    t.spend = duty.campaign ? spend : null;
    t.leads = duty.campaign ? leads : null;
    if (count <= 0) {
      t.status = 'pending';
      t.proof = null;
      t.lastCompletedDate = null;
    } else {
      final text = note.trim().isNotEmpty ? note.trim() : '$count done';
      t.proof = TaskProof(
        type: 'photo',
        content: text,
        photoUrl: (photoUrl ?? '').isNotEmpty ? photoUrl! : (t.proof?.photoUrl ?? ''),
        timestamp: timeStr,
      );
      if (count >= duty.target) {
        t.status = 'completed';
        t.lastCompletedDate = TaskItem.dayKey(now);
      } else {
        t.status = 'pending';
        t.lastCompletedDate = null;
      }
    }
    HapticFeedback.lightImpact();
    _firebaseEmployeeService.savePersonalTodo(t).catchError((err) {
      debugPrint('Firestore score duty note: $err');
    });
    notifyListeners();
    saveDaySummaryNow();
    return null;
  }

  void revertTask(String taskId) {
    final idx = _myTaskIndex(taskId);
    if (idx != -1) {
      _tasks[idx].doneCount = 0;
      _tasks[idx].spend = null;
      _tasks[idx].leads = null;
      _tasks[idx].status = 'pending';
      _tasks[idx].proof = null;
      _tasks[idx].lastCompletedDate = null;
      _tasks[idx].postponeInfo = null;
      if (!_tasks[idx].isDefaultSop) {
        _firebaseEmployeeService.savePersonalTodo(_tasks[idx]).catchError((err) {
          debugPrint('Firestore revert personal todo note: $err');
        });
      } else {
        _recordTick(_tasks[idx], null);
      }
      notifyListeners();
      saveDaySummaryNow();
    }
  }

  /// Delete personal to-do for active user (synced with Firestore)
  /// The last to-do removed with [deletePersonalTodo] (for "Undo").
  TaskItem? _lastDeletedTodo;
  int _lastDeletedTodoIndex = 0;

  /// "Undo" after deleting a personal to-do: the same to-do back in its place,
  /// saved again on the server.
  bool restoreLastDeletedTodo() {
    final task = _lastDeletedTodo;
    if (task == null || _tasks.any((t) => t.id == task.id)) return false;
    _tasks.insert(_lastDeletedTodoIndex.clamp(0, _tasks.length), task);
    _lastDeletedTodo = null;
    notifyListeners();
    saveDaySummaryNow();
    _firebaseEmployeeService.savePersonalTodo(task).catchError((err) {
      debugPrint('Firestore restore personal todo note: $err');
    });
    return true;
  }

  /// The day a to-do was made (an order's to-do: the day of the order).
  DateTime? todoCreatedOn(TaskItem t) {
    final order = _orderOfTodo(t);
    return order == null ? t.createdOn : DateTime.tryParse(order.createdAt);
  }

  OnlineOrderModel? _orderOfTodo(TaskItem t) => t.id.startsWith('task_order_')
      ? _onlineOrders.firstWhereOrNull((o) => 'task_order_${o.orderId}' == t.id)
      : null;

  /// Why [t] cannot be deleted, or null when it can.
  String? todoDeleteBlock(TaskItem t) {
    if (KonarStore.dutyScoreKeyOf(t.id) != null) {
      return 'This to-do is connected to the scorecard, so it cannot be deleted.';
    }
    if (t.isDuty) return 'This is a daily Konar duty, so it cannot be deleted.';
    return todoEditBlock(t);
  }

  /// Why [t] cannot be edited, or null when it can.
  String? todoEditBlock(TaskItem t) {
    if (t.isCatalogSop) return 'This is a standard routine of the role. It comes back every day.';
    if (_orderOfTodo(t) != null) return 'This to-do belongs to an online order. Change it on the order page.';
    if (!_canWriteTodoFor(t.empId)) return 'Only the person it belongs to, or a team lead, can change this to-do.';
    return null;
  }

  /// A duty's name and day decide what it counts for, so they stay.
  bool todoNameLocked(TaskItem t) => t.isDuty;

  /// The day can be changed only on an open one-day to-do.
  bool todoDayLocked(TaskItem t) => t.isDuty || t.isDefaultSop || !t.isPending;

  /// Saves changes to a to-do. [forDay] is null when the day was not changed.
  /// Returns null, or why it was not saved.
  String? editTodo(
    TaskItem task, {
    required String title,
    required String description,
    required String due,
    required String priority,
    DateTime? forDay,
  }) {
    final idx = _tasks.indexWhere((t) => t.id == task.id && t.empId == task.empId);
    if (idx == -1) return 'To-do not found.';
    final t = _tasks[idx];
    final block = todoEditBlock(t);
    if (block != null) return block;
    if (title.trim().isEmpty) return 'Please enter what needs to be done';
    final updated = t.copyWith(
      title: todoNameLocked(t) ? null : title.trim(),
      description: description.trim(),
      due: due,
      priority: priority,
      forDate: forDay == null || todoDayLocked(t) ? null : TaskItem.dayKey(TaskItem.clampToPlanningDay(forDay)),
    );
    _tasks[idx] = updated;
    if (updated.isDefaultSop) {
      // An every-day to-do is saved as "to do": today's tick has its own record.
      _syncTask(updated.copyWith(status: 'pending')
        ..proof = null
        ..postponeInfo = null
        ..lastCompletedDate = null);
    } else {
      _syncTask(updated);
    }
    notifyListeners();
    saveDaySummaryNow();
    return null;
  }

  bool deletePersonalTodo(String taskId) {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx != -1) {
      // Scorecard duties (push notification, LinkedIn, X ...) stay.
      if (todoDeleteBlock(_tasks[idx]) != null) return false;
      final task = _tasks.removeAt(idx);
      _lastDeletedTodo = task;
      _lastDeletedTodoIndex = idx;
      _notificationMessage = 'Personal to-do "${task.title}" deleted';
      notifyListeners();
      saveDaySummaryNow();
      _firebaseEmployeeService.deletePersonalTodo(taskId).catchError((err) {
        debugPrint('Firestore delete personal todo note: $err');
      });
      return true;
    }
    return false;
  }

  bool deleteEmployeeTodo({required String taskId, required String authorizedByName, required String authorizedRole}) {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx != -1) {
      if (todoDeleteBlock(_tasks[idx]) != null) return false;
      _tasks.removeAt(idx);
      _notificationMessage = 'To-Do removed by $authorizedByName ($authorizedRole)';
      notifyListeners();

      // Category 1, Item 5: Delete personal to-do from Cloud Firestore
      _firebaseEmployeeService.deletePersonalTodo(taskId).catchError((err) {
        debugPrint('Firestore delete personal todo note: $err');
      });
      return true;
    }
    return false;
  }

  void clearNotification() {
    _notificationMessage = null;
    notifyListeners();
  }

  String exportAuditCsv() {
    final buffer = StringBuffer();
    buffer.writeln('Task ID,Employee Name,Department,Task Title,Category,Priority,Status,Due Time,Assigned By');
    for (var t in _tasks) {
      final emp = _employees.firstWhere((e) => e.id == t.empId, orElse: () => _employees.first);
      buffer.writeln(
        '"${t.id}","${emp.name}","${emp.dept}","${t.title}","${t.category}","${t.priority}","${t.status}","${t.due}","${t.assignedByName}"',
      );
    }
    return buffer.toString();
  }

  // --- ONLINE ORDERS WORKFLOW ACTIONS (OS1 & OS2 HANDLER) ---

  final Set<String> _notifiedOverdueStageKeys = {};

  /// Check all orders for overdue stages and notify TL, OS1, OS2, and CEO
  void checkAndEscalateOverdueOrders() {
    for (final order in _onlineOrders) {
      if (order.status == 'completed') continue;
      for (final entry in order.stages.entries) {
        final stageId = entry.key;
        final stage = entry.value;
        if (order.isStageOverdue(stageId)) {
          final notifyKey = '${order.orderId}_$stageId';
          if (!_notifiedOverdueStageKeys.contains(notifyKey)) {
            _notifiedOverdueStageKeys.add(notifyKey);
            final notifTitle = 'OVERDUE: Online Order #${order.orderId}';
            final notifContent =
                'SLA Overdue: Stage "${stage.stageName}" for ${order.brand} (Customer: ${order.customerName}) was due on ${stage.dueDate} and remains incomplete. Immediate action required by ${order.handledByName} (${order.primaryResponsibleRole}), the online team lead and the CEO.';
            postBroadcastNotification(
              title: notifTitle,
              content: notifContent,
              senderName: 'SLA Escalation Engine',
              senderRole: 'Quality & Delivery Gate',
              targetEmpIds: _orderAudience(order).toList(),
              id: 'NOTIF-OVERDUE-${order.orderId}-$stageId',
              // Every phone with the order sees it overdue; the first one saves it.
              onlyIfNew: true,
            );
          }
        }
      }
    }
  }

  bool _todosLoadedFromServer = false;

  /// Whether this person may save a to-do for [empId] (the database's rule:
  /// their own, or anyone's for the CEO, HR and team leads).
  bool _canWriteTodoFor(String empId) {
    final me = currentEmployee;
    return empId == me.id || empId == _activeEmpId || me.isCeo || me.isHr || me.isTeamLead || me.isOtm;
  }

  TaskItem _orderTodo(OnlineOrderModel order, String empId) => TaskItem(
        id: 'task_order_${order.orderId}',
        empId: empId,
        title: '📦 Process Online Order #${order.orderId} (${order.brand} - ${order.customerName})',
        category: 'Online Order Workflow',
        isDefaultSop: false,
        assignedByRole: _activeRole,
        assignedByName: currentEmployee.name,
        due: order.expectedDeliveryDate.isNotEmpty ? order.expectedDeliveryDate : 'Today',
        priority: 'High',
        status: 'pending',
        isImmutable: false,
      );

  /// Every open order this person handles has its to-do. Orders made or
  /// reassigned by someone who could not save the to-do for them get it here,
  /// on their own phone, once their to-dos have loaded (so nothing already
  /// done is reset).
  void _ensureMyOrderTodos() {
    if (!_todosLoadedFromServer || !_isLoggedIn) return;
    final me = _activeEmpId;
    if (me.isEmpty) return;
    for (final o in _onlineOrders) {
      if (o.status == 'completed' || o.currentHandlerEmpId != me) continue;
      final id = 'task_order_${o.orderId}';
      if (_tasks.any((t) => t.id == id)) continue;
      final t = _orderTodo(o, me);
      _tasks.insert(0, t);
      _syncTask(t);
    }
  }

  /// Create a new online order workflow
  /// Returns false (and does nothing) when the order number already exists.
  bool createOnlineOrder(OnlineOrderModel order) {
    if (_onlineOrders.any((o) => o.orderId.trim().toLowerCase() == order.orderId.trim().toLowerCase())) {
      _notificationMessage = 'Order #${order.orderId} already exists. Use a different order number.';
      notifyListeners();
      return false;
    }
    _onlineOrders.insert(0, order);
    _notificationMessage =
        'Online Order #${order.orderId} created for ${order.brand} (${order.primaryResponsibleRole})!';

    // Automatically add as a new task in assigned staff's today's To-Do list
    final targetEmpId = order.handledByEmpId.isNotEmpty ? order.handledByEmpId : order.primaryResponsibleEmpId;
    final staffEmp = _employees.firstWhereOrNull((e) => e.id == targetEmpId || e.empNo == targetEmpId);
    final orderTaskId = 'task_order_${order.orderId}';
    _tasks.removeWhere((t) => t.id == orderTaskId);
    _tasks.insert(0, _orderTodo(order, staffEmp?.id ?? targetEmpId));
    // The database lets staff write only their own to-dos; otherwise the
    // handler's phone adds it when the order arrives (_ensureMyOrderTodos).
    if (_canWriteTodoFor(_tasks.first.empId)) _syncTask(_tasks.first);

    // Tell the handler at once (a push), so a new order never waits unseen.
    final handlerId = staffEmp?.id ?? targetEmpId;
    if (handlerId.isNotEmpty && handlerId != _activeEmpId) {
      postBroadcastNotification(
        title: '📦 New online order #${order.orderId} for you',
        content: '${order.customerName} · ${order.brand}. Open Online Orders and start with '
            '"${order.nextItem?.title ?? 'Customer Verification'}".',
        senderName: currentEmployee.name,
        senderRole: currentEmployee.role,
        targetEmpIds: [handlerId],
        id: 'NOTIF-NEWORDER-${order.orderId}',
      );
    }

    notifyListeners();

    _firebaseEmployeeService.saveOnlineOrder(order).catchError((err) {
      debugPrint('Firestore saveOnlineOrder error: $err');
    });

    checkAndEscalateOverdueOrders();
    return true;
  }

  /// Toggle an individual checklist item with absenteeism check
  Future<String?> toggleOrderItemCompletion({
    required String orderId,
    required String itemId,
    required String actingEmpId,
  }) async {
    final idx = _onlineOrders.indexWhere((o) => o.orderId == orderId);
    if (idx == -1) return 'Order not found.';

    final order = _onlineOrders[idx];
    final isVadivam = order.brand == 'Vadivam';
    // The order's own handler (not a fixed person per brand).
    final primaryHandlerId =
        order.handledByEmpId.trim().isNotEmpty ? order.handledByEmpId.trim() : (isVadivam ? '67' : '65');
    final handler = findHiredEmployeeByIdOrEmpNo(primaryHandlerId);
    final primaryHandlerName = (handler?.name.trim().isNotEmpty ?? false)
        ? handler!.name.trim()
        : (order.handledByName.trim().isNotEmpty ? order.handledByName.trim() : 'The order handler');

    final isPrimaryAbsent = isEmployeeAbsent(primaryHandlerId);
    final isReallocatedToMe = order.reallocatedToEmpId == actingEmpId;
    final actor = findHiredEmployeeByIdOrEmpNo(actingEmpId);
    final isManager = (actor != null && (actor.isCeo || actor.isOtm || actor.isTeamLead)) ||
        _activeRole == 'dept_head' ||
        _activeRole == 'ceo';

    // Requirement: If OS1 tries to update Vadivam when OS2 is absent (or vice versa), show crisp red message
    if (isPrimaryAbsent && actingEmpId != primaryHandlerId && !isReallocatedToMe && !isManager) {
      return '$primaryHandlerName is absent today. Please ask the online team lead to reassign this work to someone else.';
    }

    final itemIdx = order.checklist.indexWhere((c) => c.id == itemId);
    if (itemIdx == -1) return 'Checklist item not found.';
    final orderProblem = orderStepProblem(order, itemId);
    if (orderProblem != null) return orderProblem;

    final currentCompleted = order.checklist[itemIdx].isCompleted;
    order.checklist[itemIdx].isCompleted = !currentCompleted;
    if (order.checklist[itemIdx].isCompleted) {
      order.checklist[itemIdx].completedAt = DateTime.now().toIso8601String();
      order.checklist[itemIdx].completedByEmpId = actingEmpId;
    } else {
      order.checklist[itemIdx].completedAt = null;
      order.checklist[itemIdx].completedByEmpId = null;
    }

    if (order.completedCount == order.totalCount) {
      if (order.status != 'completed') _addOrderReviewTodo(order);
      order.status = 'completed';
      _notificationMessage = '🎉 Order #${order.orderId} marked COMPLETED in system!';
    } else {
      order.status = 'active';
    }
    // The order's to-do follows the order: done when every item is ticked.
    final todoIdx = _tasks.indexWhere((t) => t.id == 'task_order_${order.orderId}');
    if (todoIdx != -1) {
      final want = order.status == 'completed' ? 'completed' : 'pending';
      if (_tasks[todoIdx].status != want) {
        _tasks[todoIdx].status = want;
        if (want == 'completed') {
          final d = DateTime.now();
          _tasks[todoIdx].lastCompletedDate =
              '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
        }
        if (_canWriteTodoFor(_tasks[todoIdx].empId)) _syncTask(_tasks[todoIdx]);
      }
    }

    _onlineOrders[idx] = order;
    notifyListeners();

    _firebaseEmployeeService.saveOnlineOrder(order).catchError((err) {
      debugPrint('Firestore saveOnlineOrder note: $err');
    });

    checkAndEscalateOverdueOrders();
    return null;
  }

  // ---- Checkpoint 6: order stages go in order ----
  /// Why ticking (or unticking) [itemId] is not allowed yet, or null.
  String? orderStepProblem(OnlineOrderModel order, String itemId) {
    final item = order.checklist.firstWhereOrNull((c) => c.id == itemId);
    if (item == null) return null;
    int stageNo(String stageId) =>
        order.stages[stageId]?.index ?? (int.tryParse(stageId.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0);
    String stageName(String stageId) => order.stages[stageId]?.stageName ?? stageId;
    final k = stageNo(item.stageId);
    if (!item.isCompleted) {
      // Ticking: payment must be confirmed before anything in dispatch/delivery.
      if (k >= 4) {
        final paid = order.checklist.firstWhereOrNull((c) => c.id == 'PB-2');
        if (paid != null && !paid.isCompleted) {
          return 'Payment must be confirmed ("${paid.title}") before dispatch.';
        }
      }
      final earlier = order.checklist.where((c) => stageNo(c.stageId) < k && !c.isCompleted).toList();
      if (earlier.isNotEmpty) {
        final first = earlier.first;
        final left = earlier.where((c) => c.stageId == first.stageId).length;
        return 'Finish "${stageName(first.stageId)}" first ($left ${left == 1 ? 'item' : 'items'} left). Stages go in order.';
      }
    } else {
      // Unticking: later stages must be unticked first.
      final later = order.checklist.where((c) => stageNo(c.stageId) > k && c.isCompleted).toList();
      if (later.isNotEmpty) {
        return 'Untick "${stageName(later.first.stageId)}" first — later stages depend on this one.';
      }
    }
    return null;
  }

  /// Team Lead or CEO reassigns an order to another team member
  /// The OTM or the CEO removes an online order (running or finished): the
  /// order, its to-do and its link from the lead go; the handler is told.
  /// Returns null when done, else why not.
  String? deleteOnlineOrder(String orderId) {
    if (!canStartWorkflows) return 'Only the OTM or the CEO can delete an order.';
    final idx = _onlineOrders.indexWhere((o) => o.orderId == orderId);
    if (idx == -1) return 'Order not found.';
    final order = _onlineOrders.removeAt(idx);
    final taskId = 'task_order_${order.orderId}';
    _tasks.removeWhere((t) => t.id == taskId);
    _firebaseEmployeeService.deletePersonalTodo(taskId).catchError((e) => debugPrint('Order to-do delete note: $e'));
    _firebaseEmployeeService.deleteOnlineOrder(order.orderId);
    konar.unlinkDeletedOrder(order.orderId);
    final handlerId = order.currentHandlerEmpId;
    if (handlerId.isNotEmpty && handlerId != _activeEmpId) {
      postBroadcastNotification(
        title: '🗑️ Online order #${order.orderId} deleted',
        content: '${order.customerName} · ${order.brand}. ${currentEmployee.name} deleted this order; '
            'nothing more to do on it.',
        senderName: currentEmployee.name,
        senderRole: currentEmployee.role,
        targetEmpIds: [handlerId],
        id: 'NOTIF-DELORDER-${order.orderId}',
      );
    }
    _notificationMessage = 'Online order #${order.orderId} deleted';
    notifyListeners();
    saveDaySummaryNow();
    return null;
  }

  void reassignOnlineOrder({
    required String orderId,
    required String newEmpId,
    required String newEmpName,
    required String authorizedBy,
  }) {
    final idx = _onlineOrders.indexWhere((o) => o.orderId == orderId);
    if (idx != -1) {
      final order = _onlineOrders[idx];
      order.reallocatedToEmpId = newEmpId;
      order.reallocatedToName = newEmpName;
      order.reallocatedByEmpId = authorizedBy;
      order.status = 'reallocated';
      _onlineOrders[idx] = order;

      final taskIdx = _tasks.indexWhere((t) => t.id == 'task_order_${order.orderId}');
      // Move (or make) the order's to-do for the new person, and save it so
      // it is on their phone (and off the old one).
      final moved = taskIdx != -1 ? _tasks[taskIdx].copyWith(empId: newEmpId) : _orderTodo(order, newEmpId);
      if (taskIdx != -1) {
        _tasks[taskIdx] = moved;
      } else {
        _tasks.insert(0, moved);
      }
      if (_canWriteTodoFor(newEmpId)) _syncTask(moved);

      _notificationMessage = 'Order #${order.orderId} reallocated to $newEmpName by $authorizedBy.';
      notifyListeners();

      _firebaseEmployeeService.saveOnlineOrder(order).catchError((err) {
        debugPrint('Firestore reassignOnlineOrder error: $err');
      });

      postBroadcastNotification(
        targetEmpIds: {..._orderAudience(order), newEmpId}.toList(),
        title: 'Order Reassignment Notice',
        content:
            '$authorizedBy (Team Lead) reallocated ${order.brand} Order #${order.orderId} (Customer: ${order.customerName}) to $newEmpName for SLA continuity.',
        senderName: authorizedBy,
        senderRole: 'Team Lead',
      );
    }
  }

  /// Update stage due date
  void updateOrderStageDueDate(String orderId, String stageId, String newDueDate) {
    final idx = _onlineOrders.indexWhere((o) => o.orderId == orderId);
    if (idx != -1) {
      final order = _onlineOrders[idx];
      if (order.stages.containsKey(stageId)) {
        order.stages[stageId]!.dueDate = newDueDate;
        _onlineOrders[idx] = order;
        notifyListeners();

        _firebaseEmployeeService.saveOnlineOrder(order).catchError((err) {
          debugPrint('Firestore updateOrderStageDueDate error: $err');
        });

        checkAndEscalateOverdueOrders();
      }
    }
  }

  /// Reset all items in an order checklist
  void resetOrderChecklist(String orderId) {
    final idx = _onlineOrders.indexWhere((o) => o.orderId == orderId);
    if (idx != -1) {
      final order = _onlineOrders[idx];
      for (final item in order.checklist) {
        item.isCompleted = false;
        item.completedAt = null;
        item.completedByEmpId = null;
      }
      order.status = 'active';
      _onlineOrders[idx] = order;
      _notificationMessage = 'Checklist reset for Order #${order.orderId}.';
      notifyListeners();

      _firebaseEmployeeService.saveOnlineOrder(order).catchError((err) {
        debugPrint('Firestore resetOrderChecklist error: $err');
      });
    }
  }

  /// Update KONAR Book and dispatch targeted notifications strictly to Online Team + CEO + HR
  Future<Uint8List?> fetchKonarBookPdfBytes(String bookId) async {
    return _firebaseEmployeeService.loadKonarBookPdfBytes(bookId);
  }

  Future<void> updateKonarBook(
    KonarBookModel updatedBook, {
    required String updaterName,
    required String updaterRole,
    String? updaterEmpId,
    void Function(double progress)? onProgress,
  }) async {
    final idx = _konarBooks.indexWhere((b) => b.id == updatedBook.id);
    if (idx != -1) {
      _konarBooks[idx] = updatedBook;
    } else {
      _konarBooks.add(updatedBook);
    }
    notifyListeners();

    // 1. Save directly into Cloud Firestore with automatic chunking for PDFs
    await _firebaseEmployeeService.saveKonarBook(updatedBook, onProgress: onProgress);

    // 2. Targeted Push Notification Routing:
    // Dynamic rule for Online Team or ANY future department added:
    // - CEO always receives push notification (unless CEO was the updater)
    // - HR always receives push notification (unless HR was the updater)
    // - Department TL always receives push notification (unless TL was the updater)
    // - All employees of that specific department receive push notification (unless that employee was the updater)
    // - Never send push notification to other unrelated departments
    // - Never send push notification to the updater / sender themselves
    final String activeId = (updaterEmpId != null && updaterEmpId.isNotEmpty) ? updaterEmpId : _activeEmpId;
    final String deptName = updatedBook.department.trim().toLowerCase();

    final targetIds = <String>{};

    // CEO
    for (final e in _employees) {
      if (e.isCeo || e.roleType.toLowerCase() == 'ceo' || e.id == 'MN-CEO01') {
        targetIds.add(e.id);
      }
    }

    // HR
    for (final e in _employees) {
      if (e.isHr || e.roleType.toLowerCase() == 'hr' || e.id == 'MN-HR001' || e.id == 'MN-HR1001') {
        targetIds.add(e.id);
        targetIds.add('MN-HR001');
      }
    }

    // Department Team Leader(s) & Department Employees
    for (final e in _employees) {
      final empDept = e.dept.trim().toLowerCase();
      final isMatchingDept =
          empDept == deptName ||
          (empDept.isNotEmpty && deptName.contains(empDept)) ||
          (deptName.isNotEmpty && empDept.contains(deptName)) ||
          (deptName.contains('online') && (e.id == 'MN-TL1002' || e.isOtm || empDept.contains('online')));

      if (isMatchingDept) {
        targetIds.add(e.id);
      }
    }

    if (deptName.contains('online')) {
      targetIds.addAll([
        'MN-TL1002',
        'MN-EMP1003',
        'MN-EMP1004',
        'MN-EMP1005',
        'MN-EMP1006',
        'MN-EMP1007',
        'MN-EMP1008',
        'MN-EMP1009',
        'MN-EMP1010',
        'MN-EMP1011',
      ]);
    }

    // Exclude the updater / sender themselves (never send notification to self)
    targetIds.remove(activeId);
    targetIds.remove(_activeEmpId);
    if (activeId == 'MN-CEO01' || _activeEmpId == 'MN-CEO01') {
      targetIds.remove('MN-CEO01');
    }
    if (activeId == 'MN-HR001' ||
        activeId == 'MN-HR1001' ||
        _activeEmpId == 'MN-HR001' ||
        _activeEmpId == 'MN-HR1001' ||
        currentEmployee.isHr) {
      targetIds.removeAll({'MN-HR001', 'MN-HR1001'});
    }
    if (activeId == 'MN-TL1002' || _activeEmpId == 'MN-TL1002') {
      targetIds.remove('MN-TL1002');
    }

    final notifId = 'NOTIF-KONAR-${DateTime.now().millisecondsSinceEpoch}';
    final notifTitle = '📘 ${updatedBook.department} KONAR Book Updated';
    final notifContent =
        '$updaterName ($updaterRole) updated the official ${updatedBook.department} KONAR Book (${updatedBook.version}). Tap to view and download latest standard operating procedures.';

    final newNotif = CompanyNotification(
      id: notifId,
      title: notifTitle,
      content: notifContent,
      timestamp: DateTime.now(),
      type: CompanyNotificationType.broadcastNotice,
      senderName: updaterName,
      senderRole: updaterRole,
      actionTag: 'konar_book',
      targetEmpIds: targetIds.toList(),
    );

    _companyNotifications.insert(0, newNotif);
    _firebaseEmployeeService.saveCompanyNotification(newNotif).catchError((err) {
      debugPrint('Firestore save konar notification note: $err');
    });

    // If active employee is one of the target recipients, dispatch instant native push notification
    if (targetIds.contains(_activeEmpId) && _activeEmpId != activeId) {
      PushNotificationService()
          .showNotification(
            id: notifId,
            title: notifTitle,
            body: notifContent,
            payload: 'konar_book:${updatedBook.department}',
          )
          .catchError((_) {});
    }
  }

  // --- 4 Pillars Attention & Corner Badge Status ---
  bool get isHealthLoggedToday {
    final now = DateTime.now();
    return getFoodLogsForDate(now).isNotEmpty ||
        getWorkoutLogsForDate(now).isNotEmpty ||
        getStepsForDate(now) > 0 ||
        totalWorkoutMinutes > 0;
  }

  bool get isFamilyLoggedToday {
    final now = DateTime.now();
    return getFamilyActivitiesForDate(now).isNotEmpty || totalFamilyHoursToday > 0;
  }

  /// To-dos still open for today: not done, not planned for a later day,
  /// and not postponed to another day.
  int get todayPendingTodosCount {
    return currentEmployeeTasksToday.where((t) => !t.isCompleted && !t.isWaitingPostponed).length;
  }

  int get pendingSocialCausesCount => pendingSocialCauses.length;

  int get healthPillarBadgeCount => isHealthLoggedToday ? 0 : 1;
  int get familyPillarBadgeCount => isFamilyLoggedToday ? 0 : 1;
  int get workPillarBadgeCount => todayPendingTodosCount;
  int get socialCausePillarBadgeCount => (isCeo || isHr) ? pendingSocialCausesCount : 0;

  @override
  void dispose() {
    _reportTimer?.cancel();
    _authRecoveryTimer?.cancel();
    _firebaseSyncActive = false;
    _authStateSubscription?.cancel();
    _midnightCelebrationTimer?.cancel();
    _employeeSubscription?.cancel();
    _departmentsSubscription?.cancel();
    _deletedDepartmentsSubscription?.cancel();
    _socialCausesSubscription?.cancel();
    _notificationsSubscription?.cancel();
    _personalTodosSubscription?.cancel();
    _onlineOrdersSubscription?.cancel();
    _chatMessagesSubscription?.cancel();
    _cancelGroupStreams();
    _konarBooksSubscription?.cancel();
    super.dispose();
  }
}

enum NewHireCheckResult { ok, missingNumber, alreadyHired, sheetUnavailable, notInSheet, nameMismatch }

/// Outcome of the New Hire checkpoint ([EcosystemProvider.checkNewHire]).
class NewHireCheck {
  final NewHireCheckResult result;
  final String message;
  final Employee? existing;
  final GoogleSheetEmployeeEntry? sheetEntry;
  const NewHireCheck(this.result, this.message, {this.existing, this.sheetEntry});
  bool get ok => result == NewHireCheckResult.ok;
}

/// What is wrong with the attendance sheet before HR tells everyone it is
/// updated ([EcosystemProvider.checkAttendanceBeforePublish]).
class AttendancePublishReport {
  final bool sheetMissing;
  final String dateLabel;
  final String? futureDate;
  final List<String> staffMissing;
  final Map<String, List<int>> blankDays;
  final List<String> unknownNumbers;
  const AttendancePublishReport({
    this.sheetMissing = false,
    this.dateLabel = '',
    this.futureDate,
    this.staffMissing = const [],
    this.blankDays = const {},
    this.unknownNumbers = const [],
  });

  int get problemCount =>
      (sheetMissing ? 1 : 0) +
      (futureDate != null ? 1 : 0) +
      staffMissing.length +
      blankDays.length +
      unknownNumbers.length;

  /// One plain line per problem, for the review dialog.
  List<String> get lines => [
    if (sheetMissing) 'The attendance sheet is not loaded. Sync it first.',
    if (futureDate != null) '$futureDate is in the future.',
    for (final n in staffMissing) '$n is not in the sheet.',
    for (final e in blankDays.entries)
      '${e.key}: ${e.value.length == 1 ? 'day' : 'days'} ${e.value.join(', ')} left blank (shows "Yet to update").',
    for (final u in unknownNumbers) 'Employee $u is in the sheet but not in the app.',
  ];
}
