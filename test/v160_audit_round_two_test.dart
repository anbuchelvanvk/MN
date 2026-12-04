import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/models/hr_attendance_sheet_models.dart';
import 'package:mn_family_app/models/online_order_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/services/google_sheets_attendance_service.dart';

HrEmployeeAttendanceRow row(String no, String name, [Map<int, String> marks = const {}]) => HrEmployeeAttendanceRow(
      sNo: 1,
      empNo: no,
      name: name,
      days: {for (final e in marks.entries) e.key: HrAttendanceDayRecord.parse(e.key, e.value)},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Attendance sheet tabs', () {
    test('every month has its tab, and a tab for another month is never used', () {
      for (var m = 1; m <= 12; m++) {
        expect(GoogleSheetsAttendanceService.monthGids[m], isNotNull, reason: 'month $m');
      }
      expect(GoogleSheetsAttendanceService.csvIsForMonth('"JANUARY",""\n"","","Name"', 1), isTrue);
      expect(GoogleSheetsAttendanceService.csvIsForMonth('﻿"DECEMBER",""', 12), isTrue);
      expect(GoogleSheetsAttendanceService.csvIsForMonth('"JANUARY",""', 2), isFalse,
          reason: 'Google gives the first tab for an unknown one');
    });
  });

  group('Attendance calendar', () {
    test('a month has its real number of days', () {
      HrMonthlyAttendanceSheet s(String t) => HrMonthlyAttendanceSheet(monthTitle: t, lastUpdated: DateTime.now(), rows: []);
      expect(s('NOVEMBER').daysInMonth, 30);
      expect(s('DECEMBER').daysInMonth, 31);
      expect(s('FEBRUARY').daysInMonth, anyOf(28, 29));
      expect(s('DECEMBER').monthShort, 'Dec');
    });

    test('an empty sheet is "not updated", not "updated up to 14th"', () {
      final s = HrMonthlyAttendanceSheet(monthTitle: 'DECEMBER', lastUpdated: DateTime.now(), rows: [row('6', 'Gokul')]);
      expect(s.latestRecordedDay, 0);
      final filled = HrMonthlyAttendanceSheet(
          monthTitle: 'DECEMBER', lastUpdated: DateTime.now(), rows: [row('6', 'Gokul', {1: 'nil', 2: 'l-1'})]);
      expect(filled.latestRecordedDay, 2);
    });

    test('someone is never given another person\'s row by part of a name', () {
      final s = HrMonthlyAttendanceSheet(
        monthTitle: 'DECEMBER',
        lastUpdated: DateTime.now(),
        rows: [row('17', 'Lakshmi Priya'), row('6', 'Gokulakrishnan'), row('73', 'Bernet asha')],
      );
      expect(s.findForEmployee(name: 'Priya', empNo: '90'), isNull);
      expect(s.findForEmployee(name: 'Asha', empNo: ''), isNull);
      expect(s.findForEmployee(name: 'Gokulakrishnan K', empNo: '')!.empNo, '6', reason: 'initials are ignored');
      expect(s.findForEmployee(name: 'Bernet Asha', empNo: '73')!.empNo, '73');
      expect(s.findForEmployee(name: 'Lakshmi Priya', empNo: '99'), isNull, reason: 'that row is number 17');
      expect(s.getActiveRowsFor(const [], const ['Priya']), isEmpty);
    });
  });

  group('Online orders', () {
    test('the absence check is about the order\'s own handler', () async {
      final eco = EcosystemProvider();
      await eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x');
      final order = OnlineOrderModel(
        orderId: 'T-300',
        customerName: 'Test',
        salesChannel: 'WhatsApp',
        handledByEmpId: '73',
        handledByName: 'Bernet Asha',
        brand: 'MN Jewel Park',
        expectedDeliveryDate: '',
        createdAt: '2026-12-04',
        stages: OnlineOrderModel.createDefaultStages(),
        checklist: OnlineOrderModel.createDefaultChecklist(),
      );
      expect(eco.createOnlineOrder(order), isTrue);
      eco.setActiveRole('employee');

      // Kaaviya is absent: Bernet Asha can still work on her own order.
      eco.toggleEmployeeAbsentStatus('65', isAbsent: true);
      expect(await eco.toggleOrderItemCompletion(orderId: 'T-300', itemId: 'CV-1', actingEmpId: '73'), isNull);

      // Bernet Asha is absent: someone else must be reassigned first.
      eco.toggleEmployeeAbsentStatus('65', isAbsent: false);
      eco.toggleEmployeeAbsentStatus('73', isAbsent: true);
      final msg = await eco.toggleOrderItemCompletion(orderId: 'T-300', itemId: 'CV-2', actingEmpId: '65');
      expect(msg, contains('absent today'));
      expect(msg, contains('Asha'));
    });
  });
}
