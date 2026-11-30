import 'package:alumni_system/features/surveys/ched_gts/ched_gts_first_job_history.dart';
import 'package:alumni_system/features/surveys/ched_gts/ched_gts_schema.dart';
import 'package:alumni_system/features/surveys/ched_gts/ched_gts_visibility.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _priorFirstJob({
  String q22 = ChedGtsBuiltin.yes,
  bool includeChangeReasons = false,
}) {
  return {
    'ched_16': ChedGtsBuiltin.yes,
    'ched_22': q22,
    'ched_23': ['Salaries and benefits'],
    'ched_24a': ChedGtsBuiltin.yes,
    'ched_24b': ['Career challenge'],
    if (includeChangeReasons) 'ched_25': ['Proximity to residence'],
    'ched_27': '1 to 6 months',
    'ched_28': 'As walk-in applicant',
    'ched_29': '1 to 6 months',
    'ched_30': {
      'Professional, Technical or Supervisory': {
        ChedGtsFirstJobHistory.firstJobCol: true,
        ChedGtsFirstJobHistory.currentJobCol: true,
      },
    },
    'ched_31': 'P15,000.00 to less than P20,000.00',
    'ched_32': ChedGtsBuiltin.yes,
    'ched_33': ['Communication skills'],
  };
}

void main() {
  group('ChedGtsFirstJobHistory', () {
    test('isUsable requires ched_22 plus a first-job marker', () {
      expect(
        ChedGtsFirstJobHistory.fromPriorAnswers({
          'ched_22': ChedGtsBuiltin.yes,
        }).isUsable,
        isFalse,
      );
      expect(
        ChedGtsFirstJobHistory.fromPriorAnswers(_priorFirstJob()).isUsable,
        isTrue,
      );
    });

    test('Q22=Yes locks stable first-job fields; Q23/Q27 stay editable', () {
      final history = ChedGtsFirstJobHistory.fromPriorAnswers(
        _priorFirstJob(),
        sourceTitle: 'CHED GTS 2025',
      );
      final result = history.apply(
        currentQ22: ChedGtsBuiltin.yes,
        currentAnswers: {
          'ched_16': ChedGtsBuiltin.yes,
          'ched_22': ChedGtsBuiltin.yes,
        },
      );
      expect(result, isNotNull);
      expect(result!.lockedItemIds, contains('ched_24a'));
      expect(result.lockedItemIds, contains('ched_28'));
      expect(result.lockedItemIds, contains('ched_29'));
      expect(result.lockedItemIds, contains('ched_31'));
      expect(result.lockedItemIds, contains('ched_32'));
      expect(result.lockedItemIds, isNot(contains('ched_23')));
      expect(result.lockedItemIds, isNot(contains('ched_27')));
      expect(result.answers['ched_23'], ['Salaries and benefits']);
      expect(result.answers['ched_27'], '1 to 6 months');
      expect(
        result.lockedMatrixColumns['ched_30'],
        contains(ChedGtsFirstJobHistory.firstJobCol),
      );
      final matrix = result.answers['ched_30'] as Map;
      final row = matrix['Professional, Technical or Supervisory'] as Map;
      expect(row[ChedGtsFirstJobHistory.firstJobCol], isTrue);
      expect(row[ChedGtsFirstJobHistory.currentJobCol], isFalse);
    });

    test('Q22=No locks Q27 and prior Q26; hides Yes-path locks from apply', () {
      final history = ChedGtsFirstJobHistory.fromPriorAnswers(
        _priorFirstJob(
          q22: ChedGtsBuiltin.no,
          includeChangeReasons: true,
        ),
      );
      final result = history.apply(
        currentQ22: ChedGtsBuiltin.no,
        currentAnswers: {
          'ched_16': ChedGtsBuiltin.yes,
          'ched_22': ChedGtsBuiltin.no,
        },
      );
      expect(result, isNotNull);
      expect(result!.lockedItemIds, contains('ched_25'));
      expect(result.lockedItemIds, contains('ched_27'));
      expect(result.lockedItemIds, contains('ched_28'));
      expect(result.lockedItemIds, isNot(contains('ched_24a')));
      expect(result.answers['ched_25'], ['Proximity to residence']);
    });

    test('Yes→No asks Q26 fresh when prior had no change reasons', () {
      final history = ChedGtsFirstJobHistory.fromPriorAnswers(
        _priorFirstJob(q22: ChedGtsBuiltin.yes),
      );
      final result = history.apply(
        currentQ22: ChedGtsBuiltin.no,
        currentAnswers: {
          'ched_16': ChedGtsBuiltin.yes,
          'ched_22': ChedGtsBuiltin.no,
        },
      );
      expect(result, isNotNull);
      expect(result!.lockedItemIds, isNot(contains('ched_25')));
      expect(result.answers.containsKey('ched_25'), isFalse);
      expect(result.lockedItemIds, contains('ched_27'));
    });

    test('prior No → current Yes does not auto-lock', () {
      final history = ChedGtsFirstJobHistory.fromPriorAnswers(
        _priorFirstJob(q22: ChedGtsBuiltin.no, includeChangeReasons: true),
      );
      final result = history.apply(
        currentQ22: ChedGtsBuiltin.yes,
        currentAnswers: {
          'ched_16': ChedGtsBuiltin.yes,
          'ched_22': ChedGtsBuiltin.yes,
        },
      );
      expect(result, isNull);
    });

    test('Q30.1 merge keeps existing Q30.2', () {
      final history = ChedGtsFirstJobHistory.fromPriorAnswers(_priorFirstJob());
      final result = history.apply(
        currentQ22: ChedGtsBuiltin.yes,
        currentAnswers: {
          'ched_16': ChedGtsBuiltin.yes,
          'ched_22': ChedGtsBuiltin.yes,
          'ched_30': {
            'Managerial or Executive': {
              ChedGtsFirstJobHistory.currentJobCol: true,
            },
          },
        },
      );
      expect(result, isNotNull);
      final matrix = result!.answers['ched_30'] as Map;
      expect(
        (matrix['Professional, Technical or Supervisory']
            as Map)[ChedGtsFirstJobHistory.firstJobCol],
        isTrue,
      );
      expect(
        (matrix['Managerial or Executive']
            as Map)[ChedGtsFirstJobHistory.currentJobCol],
        isTrue,
      );
    });

    test('sourceLabel prefers survey title', () {
      final history = ChedGtsFirstJobHistory.fromPriorAnswers(
        _priorFirstJob(),
        sourceTitle: 'Wave A',
        sourceSubmittedAt: DateTime.utc(2025, 6, 1),
      );
      expect(history.sourceLabel, 'Wave A');
    });
  });

  group('Q30 both columns required', () {
    final item = ChedGtsBuiltin.byId('ched_30')!;

    test('30.1 only is missing', () {
      final answers = {
        'ched_16': ChedGtsBuiltin.yes,
        'ched_30': {
          item.matrixRows.first: {item.matrixColumns.first: true},
        },
      };
      expect(
        ChedGtsVisibility.missingRequired(answers),
        contains('ched_30'),
      );
    });

    test('30.2 only is missing', () {
      final answers = {
        'ched_16': ChedGtsBuiltin.yes,
        'ched_30': {
          item.matrixRows.first: {item.matrixColumns.last: true},
        },
      };
      expect(
        ChedGtsVisibility.missingRequired(answers),
        contains('ched_30'),
      );
    });

    test('both columns satisfy ched_30', () {
      final answers = {
        'ched_16': ChedGtsBuiltin.yes,
        'ched_30': {
          item.matrixRows.first: {
            for (final c in item.matrixColumns) c: true,
          },
        },
      };
      expect(
        ChedGtsVisibility.missingRequired(answers),
        isNot(contains('ched_30')),
      );
    });
  });
}
