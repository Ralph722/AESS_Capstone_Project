// Read-only verification for live draft samples.
//   dart run tool/live_sample_content/verify_live_sample_drafts.dart

import 'dart:io';

import 'package:supabase/supabase.dart';

import '../demo_data/demo_guards.dart';
import '../demo_data/demo_scenarios.dart';
import 'sample_content.dart';

Future<void> main() async {
  final env = parseEnvFile(File('supabase/.env').readAsStringSync());
  final url = env['SUPABASE_URL']!;
  final key = env['SUPABASE_SERVICE_ROLE_KEY']!;
  final claims = jwtClaims(key);
  if (claims['ref'] != liveProjectRef) {
    stderr.writeln('Not live; abort.');
    exit(1);
  }
  final client = SupabaseClient(
    url,
    key,
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );
  try {
    for (final title in allSampleSurveyTitles) {
      final s = await client
          .from('surveys')
          .select('id, status, data')
          .eq('title', title)
          .maybeSingle();
      if (s == null) {
        stdout.writeln('MISSING survey: $title');
        continue;
      }
      final qs = await client
          .from('survey_questions')
          .select('type')
          .eq('survey_id', s['id']);
      final types = {for (final q in qs) q['type']};
      final data = Map<String, dynamic>.from(s['data'] as Map? ?? {});
      stdout.writeln(
        'OK survey status=${s['status']} autoAssign=${data['autoAssignNewAlumni']} '
        'qTypes=${types.length}: $title',
      );
      if (title == surveyTitleAllTypes && types.length != 6) {
        stdout.writeln('  WARN expected 6 types, got $types');
      }
    }

    for (final theme in allSampleEventThemes) {
      final e = await client
          .from('events')
          .select('id, status, target_batch_years, cover_image_url')
          .eq('theme', theme)
          .maybeSingle();
      if (e == null) {
        stdout.writeln('MISSING event: $theme');
        continue;
      }
      stdout.writeln(
        'OK event status=${e['status']} batches=${e['target_batch_years']} '
        'coverEmpty=${(e['cover_image_url'] as String? ?? '').isEmpty}: $theme',
      );
    }

    for (final title in allSampleJobTitles) {
      final j = await client
          .from('jobs')
          .select('id, status, data')
          .eq('title', title)
          .maybeSingle();
      if (j == null) {
        stdout.writeln('MISSING job: $title');
        continue;
      }
      final data = Map<String, dynamic>.from(j['data'] as Map? ?? {});
      final programs = data['targetPrograms'];
      final cover = data['coverImage'] as String? ?? '';
      stdout.writeln(
        'OK job status=${j['status']} programs=$programs '
        'coverEmpty=${cover.isEmpty}: $title',
      );
    }
  } finally {
    client.dispose();
  }
}
