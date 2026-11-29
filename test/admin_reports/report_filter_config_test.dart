import 'package:flutter_test/flutter_test.dart';

import 'package:alumni_system/features/admin/reports/models/report_catalog.dart';
import 'package:alumni_system/features/admin/reports/models/report_filter_config.dart';

void main() {
  group('ReportFilterSchemas', () {
    test('every available Downloads catalog entry has a filter schema', () {
      final downloads = AessReportCatalog.available.where(
        (e) => e.surface == ReportCatalogSurface.downloadsLibrary,
      );
      for (final entry in downloads) {
        final schema = ReportFilterSchemas.byCatalogId(entry.id);
        expect(schema, isNotNull, reason: entry.id);
        expect(schema!.catalogId, entry.id);
      }
    });

    test('wave comparison requires multi-wave selection', () {
      final schema = ReportFilterSchemas.forDownloadsPreset('ched_wave_compare');
      expect(schema, isNotNull);
      expect(schema!.requiredKeys, contains(ReportFilterKey.surveyWaves));
      expect(schema.supports(ReportFilterKey.batchYear), isTrue);
    });

    test('selection constrainedTo drops unsupported keys', () {
      final schema = ReportFilterSchemas.byCatalogId(
        'downloads.alumni_employment_records',
      )!;
      const selection = ReportFilterSelection(
        batchYear: '2024',
        course: 'BSIT',
        surveyType: 'Official CHED GTS',
        employmentStatus: 'employedOnly',
      );
      final constrained = selection.constrainedTo(schema);
      expect(constrained.batchYear, '2024');
      expect(constrained.course, 'BSIT');
      expect(constrained.surveyType, isNull);
      expect(constrained.employmentStatus, 'employedOnly');
    });

    test('employment employability requires a single Official CHED wave', () {
      final schema = ReportFilterSchemas.byCatalogId(
        'downloads.employment_employability',
      )!;
      expect(schema.supports(ReportFilterKey.batchYear), isTrue);
      expect(schema.supports(ReportFilterKey.course), isTrue);
      expect(schema.supports(ReportFilterKey.surveyWave), isTrue);
      expect(schema.supports(ReportFilterKey.surveyWaves), isFalse);
      expect(schema.requiredKeys, contains(ReportFilterKey.surveyWave));
    });

    test('career mobility and compliance master share single-wave filters', () {
      for (final id in [
        'career_mobility',
        'ched_compliance_master',
      ]) {
        final schema = ReportFilterSchemas.forDownloadsPreset(id)!;
        expect(schema.supports(ReportFilterKey.surveyWave), isTrue, reason: id);
        expect(schema.supports(ReportFilterKey.surveyWaves), isFalse, reason: id);
        expect(schema.supports(ReportFilterKey.course), isTrue, reason: id);
      }
    });

    test('compliance master supports compare-by via surveyType', () {
      final schema = ReportFilterSchemas.forDownloadsPreset(
        'ched_compliance_master',
      )!;
      expect(schema.supports(ReportFilterKey.surveyType), isTrue);
    });
  });
}
