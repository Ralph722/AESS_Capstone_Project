import 'package:alumni_system/features/surveys/ched_gts/ched_gts_form.dart';
import 'package:alumni_system/features/surveys/ched_gts/ched_gts_schema.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _harness({
  required Map<String, dynamic> answers,
  required ChedGtsAnswersChanged onChanged,
  bool readOnly = false,
}) {
  return MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: ChedGtsForm(
          answers: answers,
          onChanged: onChanged,
          readOnly: readOnly,
          showIntro: false,
          showSectionHeaders: false,
          onlyItemIds: const {'ched_20', 'ched_20_other'},
        ),
      ),
    ),
  );
}

void main() {
  group('CHED GTS Q20 searchable dropdown', () {
    testWidgets('renders compact dropdown instead of stacked ChoiceChips', (
      tester,
    ) async {
      await tester.pumpWidget(
        _harness(answers: const {'ched_16': 'Yes'}, onChanged: (_) {}),
      );

      expect(find.text('Select line of business'), findsOneWidget);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('Agriculture, Hunting and Forestry'), findsNothing);
    });

    testWidgets('filters options in sheet and updates ched_20 on selection', (
      tester,
    ) async {
      Map<String, dynamic> latest = {'ched_16': 'Yes'};

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) => _harness(
            answers: latest,
            onChanged: (next) => setState(() => latest = next),
          ),
        ),
      );

      await tester.tap(find.text('Select line of business'));
      await tester.pumpAndSettle();

      // Sheet opens with search bar and full option list.
      expect(find.text('Search line of business'), findsOneWidget);
      expect(find.text('Agriculture, Hunting and Forestry'), findsOneWidget);

      // Filter down to Education.
      await tester.enterText(find.byType(TextField), 'educ');
      await tester.pumpAndSettle();

      expect(find.text('Education'), findsOneWidget);
      expect(find.text('Agriculture, Hunting and Forestry'), findsNothing);

      // Pick Education.
      await tester.tap(find.text('Education'));
      await tester.pumpAndSettle();

      expect(latest['ched_20'], 'Education');
      expect(find.text('Education'), findsOneWidget);
      expect(find.text('Select line of business'), findsNothing);
    });

    testWidgets(
      'shows ched_20_other when Others is selected via empty-search fallback and prunes when changed',
      (tester) async {
        Map<String, dynamic> latest = {'ched_16': 'Yes'};

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) => _harness(
              answers: latest,
              onChanged: (next) => setState(() => latest = next),
            ),
          ),
        );

        await tester.tap(find.text('Select line of business'));
        await tester.pumpAndSettle();

        // Enter a query with no match to verify the fallback shortcut.
        await tester.enterText(find.byType(TextField), 'Quantum Aerospace');
        await tester.pumpAndSettle();

        expect(find.text('No matching line of business'), findsOneWidget);
        await tester.tap(find.text('Select "Others, please specify"'));
        await tester.pumpAndSettle();

        expect(latest['ched_20'], ChedGtsBuiltin.othersSpecify);
        expect(
          find.text('20. Others, please specify (line of business)'),
          findsOneWidget,
        );

        // Type into ched_20_other.
        await tester.enterText(find.byType(TextField), 'Aerospace');
        await tester.pumpAndSettle();
        expect(latest['ched_20_other'], 'Aerospace');

        // Switch Q20 to Manufacturing -> ched_20_other should be hidden & pruned.
        await tester.tap(find.text(ChedGtsBuiltin.othersSpecify));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Manufacturing'));
        await tester.pumpAndSettle();

        expect(latest['ched_20'], 'Manufacturing');
        expect(latest.containsKey('ched_20_other'), isFalse);
        expect(
          find.text('20. Others, please specify (line of business)'),
          findsNothing,
        );
      },
    );

    testWidgets('readOnly displays recorded answer and does not open sheet', (
      tester,
    ) async {
      await tester.pumpWidget(
        _harness(
          answers: const {'ched_16': 'Yes', 'ched_20': 'Health and Social Work'},
          onChanged: (_) {},
          readOnly: true,
        ),
      );

      expect(find.text('Health and Social Work'), findsOneWidget);

      await tester.tap(find.text('Health and Social Work'));
      await tester.pumpAndSettle();

      expect(find.text('Search line of business'), findsNothing);
    });
  });
}
