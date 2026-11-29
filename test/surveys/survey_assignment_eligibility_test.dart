import 'package:flutter_test/flutter_test.dart';

import 'package:alumni_system/features/admin/surveys/widgets/admin_survey_ui.dart';
import 'package:alumni_system/features/surveys/data/survey_service.dart';
import 'package:alumni_system/features/surveys/models/survey_model.dart';

Survey _survey({
  String? kind,
  String? templateId,
  String? templateKey,
}) {
  return Survey(
    id: 's1',
    title: 'Wave',
    description: '',
    status: SurveyStatus.published,
    createdBy: 'admin',
    createdAt: DateTime(2026, 1, 1),
    kind: kind,
    templateId: templateId,
    templateKey: templateKey,
  );
}

SurveyAssignment _assignment({
  String userId = 'u1',
  SurveyAssignmentStatus status = SurveyAssignmentStatus.notStarted,
}) {
  return SurveyAssignment(
    id: 'a-$userId',
    surveyId: 's1',
    userId: userId,
    surveyTitle: 'Wave',
    status: status,
    assignedAt: DateTime(2026, 1, 1),
  );
}

SurveyParticipant _participant({
  bool removed = false,
  bool activeRoster = true,
  SurveyAssignmentStatus status = SurveyAssignmentStatus.notStarted,
  String userId = 'u1',
}) {
  return SurveyParticipant(
    assignment: _assignment(userId: userId, status: status),
    displayName: removed ? 'Deleted alumni' : 'Ada Lovelace',
    email: removed ? '' : 'ada@example.com',
    program: 'BSIT',
    batchYear: '2024',
    isRemovedAccount: removed,
    hasActiveRosterLink: activeRoster,
  );
}

void main() {
  group('SurveyListKindFilter', () {
    test('offers All / Official CHED / Custom only (no CHED preset)', () {
      expect(
        SurveyListKindFilter.values,
        [
          SurveyListKindFilter.all,
          SurveyListKindFilter.officialChed,
          SurveyListKindFilter.custom,
        ],
      );
      expect(
        SurveyListKindFilter.values.map((e) => e.name),
        isNot(contains('chedPreset')),
      );
    });

    test('matches official CHED vs custom including legacy presets', () {
      final official = _survey(kind: 'ched_gts_builtin');
      final custom = _survey();
      final legacyPreset = _survey(templateId: 'tpl-1');

      expect(
        surveyMatchesListKindFilter(official, SurveyListKindFilter.all),
        isTrue,
      );
      expect(
        surveyMatchesListKindFilter(
          official,
          SurveyListKindFilter.officialChed,
        ),
        isTrue,
      );
      expect(
        surveyMatchesListKindFilter(official, SurveyListKindFilter.custom),
        isFalse,
      );

      expect(
        surveyMatchesListKindFilter(custom, SurveyListKindFilter.custom),
        isTrue,
      );
      expect(
        surveyMatchesListKindFilter(
          legacyPreset,
          SurveyListKindFilter.custom,
        ),
        isTrue,
      );
      expect(
        surveyMatchesListKindFilter(
          legacyPreset,
          SurveyListKindFilter.officialChed,
        ),
        isFalse,
      );
    });

    test('SurveyKindChip still labels legacy templates as CHED preset', () {
      expect(
        surveyKindLabelFor(_survey(templateId: 'tpl-1')),
        SurveyKindLabel.chedPreset,
      );
      expect(
        surveyKindLabelFor(_survey(kind: 'ched_gts_builtin')),
        SurveyKindLabel.officialChed,
      );
    });
  });

  group('assignment eligibility gates', () {
    test('excludes admins, anonymized, and deactivated users', () {
      expect(
        SurveyService.userRowPassesEligibilityGatesForTest({
          'id': 'u1',
          'role': 'user',
        }),
        isTrue,
      );
      expect(
        SurveyService.userRowPassesEligibilityGatesForTest({
          'id': 'a1',
          'role': 'admin',
        }),
        isFalse,
      );
      expect(
        SurveyService.userRowPassesEligibilityGatesForTest({
          'id': 'u2',
          'role': 'user',
          'anonymized_at': '2026-01-01T00:00:00Z',
        }),
        isFalse,
      );
      expect(
        SurveyService.userRowPassesEligibilityGatesForTest({
          'id': 'u3',
          'role': 'user',
          'deactivated_at': '2026-01-01T00:00:00Z',
        }),
        isFalse,
      );
      expect(
        SurveyService.userRowPassesEligibilityGatesForTest({
          'id': '',
          'role': 'user',
        }),
        isFalse,
      );
    });

    test('userRowIsRemoved detects anonymized and deactivated rows', () {
      expect(SurveyService.userRowIsRemovedForTest(null), isTrue);
      expect(
        SurveyService.userRowIsRemovedForTest({'anonymized_at': '2026-01-01'}),
        isTrue,
      );
      expect(
        SurveyService.userRowIsRemovedForTest({'deactivated_at': '2026-01-01'}),
        isTrue,
      );
      expect(
        SurveyService.userRowIsRemovedForTest({'id': 'u1', 'role': 'user'}),
        isFalse,
      );
    });
  });

  group('publish cleanup of ineligible pending', () {
    test('drops pending for removed users but keeps completed', () {
      final existing = [
        _assignment(userId: 'active', status: SurveyAssignmentStatus.notStarted),
        _assignment(userId: 'gone', status: SurveyAssignmentStatus.inProgress),
        _assignment(userId: 'done-gone', status: SurveyAssignmentStatus.completed),
      ];
      final dropped = SurveyService.pendingAssignmentsToDropForTest(
        existing: existing,
        eligibleAccountIds: {'active'},
      );
      expect(dropped.map((a) => a.userId), ['gone']);
      expect(
        dropped.any((a) => a.userId == 'done-gone'),
        isFalse,
      );
    });
  });

  group('SurveyParticipant pending visibility', () {
    test('removed and unlinked accounts are hidden from pending helpers', () {
      final all = [
        _participant(userId: 'ok'),
        _participant(userId: 'removed', removed: true),
        _participant(userId: 'orphan', activeRoster: false),
        _participant(
          userId: 'done',
          status: SurveyAssignmentStatus.completed,
        ),
      ];
      // Mirrors SurveyService.pendingParticipants without needing Supabase.
      final pending = all.where((p) => p.showInPending).toList();
      expect(pending, hasLength(1));
      expect(pending.single.assignment.userId, 'ok');
      expect(all[1].showInPending, isFalse);
      expect(all[2].showInPending, isFalse);
      expect(all[3].showInPending, isFalse);
    });

    test('completed removed alumni stay non-pending', () {
      final p = _participant(
        removed: true,
        status: SurveyAssignmentStatus.completed,
      );
      expect(p.isPending, isFalse);
      expect(p.showInPending, isFalse);
    });
  });
}
