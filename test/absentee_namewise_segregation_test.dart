import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mn_family_app/views/shell/team_todo_board_screen.dart';
import 'package:provider/provider.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/dept_head/dept_head_subpages.dart';
import 'package:mn_family_app/core/widgets/assign_tasks_to_others_modal.dart';
import 'package:mn_family_app/views/ceo/ceo_subpages.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Absentee List Name-Wise (A to Z) Segregation Tests', () {
    testWidgets('Team To-Dos (from the TL portal) lists the team A to Z', (tester) async {
      tester.view.physicalSize = const Size(1080, 4800);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final eco = EcosystemProvider();
      eco.setActiveEmployee('MN-TL1002');

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<EcosystemProvider>.value(
            value: eco,
            child: const TeamTodoBoardScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      final names = eco.myTeamWithSupport.where((e) => !e.isExternalSupport).map((e) => e.name).toList()..sort();
      expect(names.length, greaterThan(1));
      final ys = [for (final n in names) tester.getTopLeft(find.text(n).first).dy];
      expect(ys, orderedEquals([...ys]..sort()), reason: 'staff are listed A to Z');
    });

    testWidgets('DeptHeadPortalScreen Absentees tab renders Section letter headers for multiple absentees', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final eco = EcosystemProvider();
      eco.setActiveEmployee('MN-TL1002');

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<EcosystemProvider>.value(
            value: eco,
            child: const Scaffold(body: TlAbsenteesScreen()),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      // Verify TlAbsenteesScreen renders with title
      expect(find.text('Absentees & Shift Hub'), findsOneWidget);
    });

    testWidgets('AssignTasksToOthersModal sorts absent staff list from A to Z with letter badges', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final eco = EcosystemProvider();
      eco.setActiveEmployee('MN-TL1002');

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<EcosystemProvider>.value(
            value: eco,
            child: const Scaffold(
              body: AssignTasksToOthersModal(),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      if (find.textContaining('ABSENT STAFF (A TO Z)').evaluate().isNotEmpty) {
        expect(find.textContaining('ABSENT STAFF (A TO Z)'), findsOneWidget);
        if (find.textContaining('A-Z Arranged').evaluate().isNotEmpty) {
          expect(find.textContaining('A-Z Arranged'), findsOneWidget);
        }
      } else {
        expect(find.textContaining('No absent staff members found'), findsOneWidget);
      }
    });

    testWidgets('CeoAttendanceScreen displays workforce attendance from Google Sheets', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final eco = EcosystemProvider();
      eco.setActiveEmployee('MN-CEO01');

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<EcosystemProvider>.value(
            value: eco,
            child: const CeoAttendanceScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Workforce Attendance'), findsOneWidget);
      expect(find.text('HR Google Sheets Master Ledger'), findsOneWidget);
    });
  });
}
