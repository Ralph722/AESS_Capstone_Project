// Seeds a small set of DRAFT surveys, events, and jobs on the LIVE project.
// See plan: live draft sample content seed.
//
//   dart run tool/live_sample_content/seed_live_sample_drafts.dart --dry-run
//   dart run tool/live_sample_content/seed_live_sample_drafts.dart --confirm-live
//
// Reads supabase/.env only. Never publishes, never assigns surveys, never
// sets covers. Re-runs skip titles/themes that already exist.

import 'dart:io';

import 'package:alumni_system/core/utils/local_id.dart';
import 'package:alumni_system/features/events/models/event_model.dart';
import 'package:alumni_system/features/jobs/models/job_posting_model.dart';
import 'package:alumni_system/features/surveys/models/survey_model.dart';
import 'package:supabase/supabase.dart';

import '../demo_data/demo_guards.dart';
import '../demo_data/demo_scenarios.dart';
import 'sample_content.dart';

const _envPath = 'supabase/.env';

Future<void> main(List<String> args) async {
  try {
    await _run(args);
  } on DemoGuardException catch (e) {
    _fail(e.message);
  } on PostgrestException catch (e) {
    _fail('Stopped on a database error: ${e.message}');
  }
}

Future<void> _run(List<String> args) async {
  final dryRun = args.contains('--dry-run');
  final confirmLive = args.contains('--confirm-live');
  if (dryRun && confirmLive) {
    _fail('Use either --dry-run or --confirm-live, not both.');
  }
  if (!dryRun && !confirmLive) {
    _fail(
      'Add --dry-run (print plan only) or --confirm-live (write drafts to live).',
    );
  }

  _printPlan();

  final envFile = File(_envPath);
  if (!envFile.existsSync()) {
    _fail('Missing $_envPath.');
  }
  final env = parseEnvFile(envFile.readAsStringSync());
  final url = (env['SUPABASE_URL'] ?? '').trim();
  final key = (env['SUPABASE_SERVICE_ROLE_KEY'] ?? '').trim();
  if (url.isEmpty || key.isEmpty) {
    _fail('$_envPath needs SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY.');
  }

  final claims = jwtClaims(key);
  final ref = (claims['ref'] as String?)?.trim() ?? '';
  if (ref != liveProjectRef || !url.contains(liveProjectRef)) {
    throw const DemoGuardException(
      'Refusing to run: supabase/.env does not point at the live project.',
    );
  }
  if (claims['role'] != 'service_role') {
    throw const DemoGuardException(
      'SUPABASE_SERVICE_ROLE_KEY must be the legacy service_role JWT.',
    );
  }

  stdout.writeln('Target LIVE project: $liveProjectRef ($url)');
  if (dryRun) {
    stdout.writeln('Dry run: nothing was written.');
    return;
  }

  final client = SupabaseClient(
    url,
    key,
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );

  try {
    final adminId = await _resolveAdminUid(client);
    stdout.writeln('Using created_by / adminId: $adminId');

    final created = <String>[];
    final skipped = <String>[];

    for (final survey in sampleSurveys) {
      final existing = await client
          .from('surveys')
          .select('id')
          .eq('title', survey.title)
          .maybeSingle();
      if (existing != null) {
        skipped.add('survey: ${survey.title}');
        continue;
      }
      final id = await _insertSurvey(client, survey, adminId);
      created.add('survey $id — ${survey.title}');
    }

    for (final event in sampleEvents) {
      final existing = await client
          .from('events')
          .select('id')
          .eq('theme', event.theme)
          .maybeSingle();
      if (existing != null) {
        skipped.add('event: ${event.theme}');
        continue;
      }
      final id = await _insertEvent(client, event);
      created.add('event $id — ${event.theme}');
    }

    for (final job in sampleJobs) {
      final existing = await client
          .from('jobs')
          .select('id')
          .eq('title', job.jobTitle)
          .maybeSingle();
      if (existing != null) {
        skipped.add('job: ${job.jobTitle}');
        continue;
      }
      final id = await _insertJob(client, job, adminId);
      created.add('job $id — ${job.jobTitle}');
    }

    stdout.writeln('');
    stdout.writeln('Created (${created.length}):');
    for (final line in created) {
      stdout.writeln('  + $line');
    }
    if (skipped.isNotEmpty) {
      stdout.writeln('Skipped existing (${skipped.length}):');
      for (final line in skipped) {
        stdout.writeln('  = $line');
      }
    }
    stdout.writeln('');
    stdout.writeln('Checklist:');
    stdout.writeln('  [ ] Admin Surveys — 3 drafts, S1 has all 6 types');
    stdout.writeln('  [ ] Admin Events — 3 Draft; one Batch 2024');
    stdout.writeln('  [ ] Admin Jobs — 3 drafts; two BSIT-targeted');
    stdout.writeln('  [ ] Alumni app — none visible until you publish');
    stdout.writeln('  [ ] Add covers later, then publish when ready');
  } finally {
    client.dispose();
  }
}

void _printPlan() {
  stdout.writeln('Live draft sample content');
  stdout.writeln('  Surveys: ${allSampleSurveyTitles.join(' | ')}');
  stdout.writeln('  Events:  ${allSampleEventThemes.join(' | ')}');
  stdout.writeln('  Jobs:    ${allSampleJobTitles.join(' | ')}');
  stdout.writeln(
    '  All drafts only. No publish, no assignments, no covers.',
  );
  stdout.writeln('');
}

Future<String> _resolveAdminUid(SupabaseClient client) async {
  final row = await client
      .from('users')
      .select('id')
      .eq('role', 'admin')
      .limit(1)
      .maybeSingle();
  final id = row?['id']?.toString();
  if (id == null || id.isEmpty) {
    throw const DemoGuardException(
      'No admin user found in public.users — cannot set created_by.',
    );
  }
  return id;
}

Future<String> _insertSurvey(
  SupabaseClient client,
  SampleSurveySpec spec,
  String adminId,
) async {
  final surveyId = LocalId.generate();
  final now = DateTime.now();
  final survey = Survey(
    id: surveyId,
    title: spec.title,
    description: spec.description,
    status: SurveyStatus.draft,
    createdBy: adminId,
    createdAt: now,
    autoAssignNewAlumni: false,
    aiHelpEnabled: true,
  );
  await client.from('surveys').upsert(
        survey.toSupabaseRow(createdBySupabaseId: adminId),
        onConflict: 'id',
      );

  var order = 0;
  for (final q in spec.questions) {
    final question = SurveyQuestion(
      id: LocalId.generate(),
      surveyId: surveyId,
      order: order++,
      type: q.type,
      prompt: q.prompt,
      required: q.required,
      options: q.options,
      scaleMin: q.scaleMin,
      scaleMax: q.scaleMax,
    );
    await client.from('survey_questions').upsert(
          question.toSupabaseRow(surveySupabaseId: surveyId),
          onConflict: 'id',
        );
  }
  return surveyId;
}

Future<String> _insertEvent(
  SupabaseClient client,
  SampleEventSpec spec,
) async {
  final id = LocalId.generate();
  final now = DateTime.now();
  final date = DateTime(now.year, now.month, now.day)
      .add(Duration(days: spec.daysFromNow));
  final event = AlumniEvent(
    id: id,
    theme: spec.theme,
    batchYear: '',
    targetBatchYears: spec.targetBatchYears,
    date: date,
    venue: spec.venue,
    status: 'Draft',
    comments: 0,
    startTime: spec.startTime,
    endTime: spec.endTime,
    description: spec.description,
    createdAt: now,
    coverImageUrl: '',
    category: spec.category,
  );
  await client.from('events').upsert(event.toSupabaseRow(), onConflict: 'id');
  return id;
}

Future<String> _insertJob(
  SupabaseClient client,
  SampleJobSpec spec,
  String adminId,
) async {
  final id = LocalId.generate();
  final now = DateTime.now();
  final deadline = now.add(const Duration(days: 90));
  final job = JobPosting(
    id: id,
    companyName: spec.companyName,
    companyLogo: '',
    coverImage: '',
    jobTitle: spec.jobTitle,
    jobType: spec.jobType,
    location: spec.location,
    salaryRange: spec.salaryRange,
    description: spec.description,
    requirements: spec.requirements,
    benefits: spec.benefits,
    postedDate: now,
    applicationDeadline: deadline,
    contactEmail: 'alumni.office@ustp.edu.ph',
    applicationMethod: 'email',
    isActive: false,
    views: 0,
    applications: 0,
    adminId: adminId,
    isRemote: spec.isRemote,
    experienceLevel: spec.experienceLevel,
    status: 'draft',
    category: 'Others',
    targetPrograms: spec.targetPrograms,
  );
  await client.from('jobs').upsert(job.toSupabaseRow(), onConflict: 'id');
  return id;
}

Never _fail(String message) {
  stderr.writeln(message);
  exit(1);
}
