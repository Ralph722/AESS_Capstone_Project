import 'package:alumni_system/core/constants/course_constants.dart';
import 'package:alumni_system/features/admin/roster/data/program_catalog.dart';
import 'package:alumni_system/features/admin/roster/models/program_record.dart';
import 'package:alumni_system/features/admin/roster/widgets/admin_manage_programs_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() {
    CourseConstants.clearCatalog();
  });

  group('CourseConstants with live catalog', () {
    test('active codes drive courses and isValid', () {
      CourseConstants.bindCatalog(const [
        ProgramRecord(
          code: 'BSIT',
          name: 'Bachelor of Science in Information Technology',
          active: true,
          sortOrder: 1,
        ),
        ProgramRecord(
          code: 'BSME',
          name: 'Bachelor of Science in Mechanical Engineering',
          active: false,
          sortOrder: 2,
        ),
      ]);

      expect(CourseConstants.courses, ['BSIT']);
      expect(CourseConstants.isValid('BSIT'), isTrue);
      expect(CourseConstants.isValid('BSME'), isFalse);
      expect(CourseConstants.normalize('BSME'), 'BSME');
      expect(
        CourseConstants.normalize(
          'Bachelor of Science in Mechanical Engineering',
        ),
        'BSME',
      );
      expect(
        CourseConstants.normalize(
          'Bachelor of Science in Information Technology',
        ),
        'BSIT',
      );
    });

    test('newly added active code is accepted', () {
      CourseConstants.bindCatalog(const [
        ProgramRecord(
          code: 'BSIT',
          name: 'Bachelor of Science in Information Technology',
          active: true,
          sortOrder: 1,
        ),
        ProgramRecord(
          code: 'BSCE',
          name: 'Bachelor of Science in Civil Engineering',
          active: true,
          sortOrder: 2,
        ),
      ]);

      expect(CourseConstants.isValid('BSCE'), isTrue);
      expect(
        CourseConstants.normalize('Bachelor of Science in Civil Engineering'),
        'BSCE',
      );
    });

    test('seed fallback when catalog unbound', () {
      CourseConstants.clearCatalog();
      expect(CourseConstants.courses, contains('BSIT'));
      expect(CourseConstants.isValid('BSIT'), isTrue);
      expect(
        CourseConstants.normalize(
          'Bachelor of Science in Information Technology',
        ),
        'BSIT',
      );
    });
  });

  group('Manage programs dialog chrome', () {
    testWidgets('shows header and add section', (tester) async {
      addTearDown(ProgramCatalog.instance.resetForTest);
      ProgramCatalog.instance.replaceForTest(const [
        ProgramRecord(
          code: 'BSIT',
          name: 'Bachelor of Science in Information Technology',
          active: true,
          sortOrder: 1,
        ),
      ]);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 800,
              height: 700,
              child: _ManageProgramsHarness(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Manage programs'), findsOneWidget);
      expect(find.text('Add program'), findsOneWidget);
      expect(find.text('Active programs'), findsOneWidget);
      expect(find.text('BSIT'), findsWidgets);
      expect(find.text('Deactivate'), findsOneWidget);
    });
  });
}

/// Pumps the manage-programs dialog surface without a network catalog load.
class _ManageProgramsHarness extends StatelessWidget {
  const _ManageProgramsHarness();

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (context) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          showManageProgramsDialog(context);
        });
        return const SizedBox.shrink();
      },
    );
  }
}
