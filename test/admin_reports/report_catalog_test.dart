import 'package:flutter_test/flutter_test.dart';

import 'package:alumni_system/features/admin/reports/models/report_catalog.dart';
import 'package:alumni_system/features/admin/reports/models/report_filter_config.dart';

void main() {
  group('AessReportCatalog', () {
    test('available survey modal entries keep stable kind wiring', () {
      final ched = AessReportCatalog.surveyModalEntries(isChedGts: true);
      expect(ched.map((e) => e.surveyExportKindName).toList(), [
        'responses',
        'management',
        'chedOutcomes',
        'ched',
        'chedFillable',
        'pending',
      ]);

      final custom = AessReportCatalog.surveyModalEntries(isChedGts: false);
      expect(custom.map((e) => e.surveyExportKindName).toList(), [
        'responses',
        'management',
        'pending',
      ]);
    });

    test('downloads presets map one-to-one to available catalog entries', () {
      const presetIds = [
        'employment_employability',
        'curriculum_competency',
        'industry_placement',
        'career_mobility',
        'professional_exams',
        'ched_compliance_master',
        'portal_gts_participation',
        'ched_wave_compare',
        'tracer',
        'roster',
      ];
      for (final id in presetIds) {
        final entry = AessReportCatalog.byDownloadsPresetId(id);
        expect(entry, isNotNull, reason: id);
        expect(entry!.isAvailable, isTrue, reason: id);
        expect(entry.surface, ReportCatalogSurface.downloadsLibrary);
        expect(entry.scope, ReportScopeKind.institutional);
        expect(entry.title, isNotEmpty);
        expect(entry.subtitle, isNotEmpty);
      }
    });

    test('merged packs supersede the four overlapping downloads', () {
      for (final id in [
        'executive',
        'ched',
        'survey',
        'gts_participation_quality',
      ]) {
        final entry = AessReportCatalog.byDownloadsPresetId(id);
        expect(entry, isNotNull, reason: id);
        expect(entry!.status, ReportCatalogStatus.planned, reason: id);
      }
      expect(
        AessReportCatalog.byDownloadsPresetId('portal_gts_participation')!
            .title,
        'GTS participation & portal overview',
      );
      expect(AessReportCatalog.planned, isNotEmpty);
    });

    test('survey and institutional scopes stay separated', () {
      for (final entry in AessReportCatalog.available) {
        if (entry.surface == ReportCatalogSurface.surveyExportModal) {
          expect(entry.scope, ReportScopeKind.surveySpecific);
        }
        if (entry.surface == ReportCatalogSurface.downloadsLibrary) {
          expect(entry.scope, ReportScopeKind.institutional);
        }
      }
    });

    test('phase-1 renames are in place for confusing titles', () {
      expect(
        AessReportCatalog.bySurveyExportKindName('management')!.title,
        'Survey management summary',
      );
      expect(
        AessReportCatalog.bySurveyExportKindName('pending')!.title,
        'Pending assignments',
      );
      expect(
        AessReportCatalog.byDownloadsPresetId('executive')!.title,
        'Portal executive snapshot',
      );
      expect(
        AessReportCatalog.byDownloadsPresetId('tracer')!.title,
        'Alumni employment records extract',
      );
      expect(
        AessReportCatalog.byDownloadsPresetId('ched')!.title,
        'CHED GTS portfolio pack',
      );
      expect(
        AessReportCatalog.byDownloadsPresetId('roster')!.title,
        'Active alumni list extract',
      );
    });

    test('audience institutional GTS template set is available in Downloads', () {
      for (final id in [
        'employment_employability',
        'curriculum_competency',
        'industry_placement',
        'career_mobility',
        'professional_exams',
        'ched_compliance_master',
      ]) {
        expect(
          AessReportCatalog.byDownloadsPresetId(id)?.isAvailable,
          isTrue,
          reason: id,
        );
      }
      expect(
        AessReportCatalog.byDownloadsPresetId('institutional_gts'),
        isNull,
      );
      expect(
        AessReportCatalog.byDownloadsPresetId('program_cohort_comparison'),
        isNull,
      );
    });

    test('institutional GTS schemas require a single Official CHED wave', () {
      for (final id in [
        'downloads.employment_employability',
        'downloads.curriculum_competency',
        'downloads.industry_placement',
        'downloads.career_mobility',
        'downloads.professional_exams',
        'downloads.ched_compliance_master',
        'downloads.portal_gts_participation',
      ]) {
        final schema = ReportFilterSchemas.byCatalogId(id);
        expect(schema, isNotNull, reason: id);
        expect(schema!.supports(ReportFilterKey.surveyWave), isTrue);
        expect(schema.supports(ReportFilterKey.surveyWaves), isFalse);
        expect(schema.requiredKeys, contains(ReportFilterKey.surveyWave));
      }
    });

    test('every available entry has a file name stem and privacy class', () {
      for (final entry in AessReportCatalog.available) {
        expect(entry.fileNameStem, isNotNull, reason: entry.id);
        expect(entry.fileNameStem, isNotEmpty, reason: entry.id);
      }
    });

    test('scopeLabel does not double-count a single wave', () {
      const selection = ReportFilterSelection(
        surveyId: 'w1',
        surveyIds: ['w1'],
      );
      expect(selection.resolvedSurveyIds, ['w1']);
      expect(selection.scopeLabel(), contains('1 wave'));
      expect(selection.scopeLabel(), isNot(contains('1 waves')));
    });
  });
}
