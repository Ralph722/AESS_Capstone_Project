import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:alumni_system/core/pdf/aess_pdf_components.dart';
import 'package:alumni_system/core/utils/csv_safe.dart';
import 'package:alumni_system/core/utils/local_id.dart';
import 'package:alumni_system/core/utils/pdf_safe_text.dart';
import 'package:alumni_system/core/utils/supabase_paging.dart';
import 'package:alumni_system/features/admin/roster/data/alumni_member_service.dart';
import 'package:alumni_system/features/surveys/models/survey_model.dart';
import 'package:alumni_system/core/constants/audience_targeting.dart';
import 'package:alumni_system/features/alumni/tracer/models/tracer_profile_model.dart';
import 'package:alumni_system/core/config/email_delivery_config.dart';
import 'package:alumni_system/core/config/sms_delivery_config.dart';
import 'package:alumni_system/core/services/app_session.dart';
import 'package:alumni_system/core/services/audit_events.dart';
import 'package:alumni_system/core/services/audit_service.dart';
import 'package:alumni_system/core/services/email_service.dart';
import 'package:alumni_system/features/surveys/data/survey_template_service.dart';
import 'package:alumni_system/features/surveys/models/survey_template_model.dart';
import 'package:alumni_system/features/alumni/tracer/data/id_tracer_service.dart';
import 'package:alumni_system/features/alumni/tracer/data/profile_survey_sync.dart';
import 'package:alumni_system/features/alumni/tracer/data/survey_prefill_helper.dart';
import 'package:alumni_system/features/alumni/profile/data/user_profile_service.dart';
import 'package:alumni_system/core/services/supabase_user_bridge.dart';
import 'package:alumni_system/features/surveys/application/survey_catalog_refresh.dart';
import 'package:alumni_system/features/surveys/ched_gts/ched_gts_schema.dart';
import 'package:alumni_system/features/surveys/ched_gts/ched_gts_visibility.dart';
import 'package:alumni_system/features/surveys/ched_gts/ched_gts_prefill.dart';
import 'package:alumni_system/features/surveys/data/classic_survey_visibility.dart';
import 'package:alumni_system/features/surveys/data/survey_submitted_responses_export.dart';
import 'package:alumni_system/features/share/shareable_content.dart';
import 'package:intl/intl.dart';
import 'package:alumni_system/features/alumni/profile/data/user_profile_events.dart';
import 'package:alumni_system/core/utils/client_context.dart';

enum SurveyAccessKind {
  take,
  viewCompleted,
  notYetOpen,
  closed,
  notAssigned,
  unavailable,
}

/// Result of [SurveyService.getSurveyAccess].
class SurveyAccess {
  const SurveyAccess(this.kind, {this.survey, this.assignment});

  final SurveyAccessKind kind;
  final Survey? survey;
  final SurveyAssignment? assignment;

  bool get canOpen =>
      kind == SurveyAccessKind.take || kind == SurveyAccessKind.viewCompleted;

  /// Alumni-facing explanation when [canOpen] is false.
  String get userMessage => switch (kind) {
    SurveyAccessKind.take || SurveyAccessKind.viewCompleted => '',
    SurveyAccessKind.notYetOpen => 'This survey is not open yet.',
    SurveyAccessKind.closed => 'This survey is closed.',
    SurveyAccessKind.notAssigned =>
      'This survey was not assigned to your account. '
          'If you believe this is a mistake, please contact the alumni office.',
    SurveyAccessKind.unavailable => 'This survey is no longer available.',
  };
}

/// Surveys data access — Supabase only.
class SurveyService {
  SurveyService({
    SupabaseClient? supabase,
    SupabaseUserBridge? bridge,
    SurveyTemplateService? templateService,
    IdTracerService? idTracerService,
    UserProfileService? userProfileService,
    AuditService? auditService,
  }) : _supabase = supabase ?? Supabase.instance.client,
       _bridge = bridge ?? SupabaseUserBridge(client: supabase),
       _templateService = templateService ?? SurveyTemplateService(),
       _idTracerService = idTracerService ?? IdTracerService(),
       _audit = auditService ?? AuditService(supabase: supabase),
       _userProfileService = userProfileService ?? UserProfileService();

  final SupabaseClient _supabase;
  final SupabaseUserBridge _bridge;
  final SurveyTemplateService _templateService;
  final IdTracerService _idTracerService;
  final UserProfileService _userProfileService;
  final AuditService _audit;

  Future<Set<String>> _activeRegisteredUserIds() async {
    return AlumniMemberService(
      supabase: _supabase,
    ).getActiveRegisteredAuthUids();
  }

  Future<List<Survey>> getAllSurveys() async {
    final surveys = await _fetchAllSurveysFromSupabase();
    surveys.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return surveys;
  }

  /// Live submitted counts from `survey_responses` (source of truth).
  Future<Map<String, int>> countSubmittedResponsesBySurvey({
    bool activeRegisteredOnly = false,
  }) async {
    final counts = <String, int>{};

    try {
      Set<String>? activeIds;
      if (activeRegisteredOnly) {
        activeIds = await _activeRegisteredUserIds();
        if (activeIds.isEmpty) return counts;
      }

      var query = _supabase
          .from('survey_responses')
          .select('survey_id')
          .eq('status', SurveyResponseStatus.submitted.name);
      if (activeIds != null) {
        query = query.inFilter('user_id', activeIds.toList());
      }
      final rows = await query;
      for (final row in rows) {
        final surveyId = row['survey_id']?.toString() ?? '';
        if (surveyId.isEmpty) continue;
        counts[surveyId] = (counts[surveyId] ?? 0) + 1;
      }
    } catch (_) {}

    return counts;
  }

  /// Admin list — merges live submission counts into survey models.
  Future<List<Survey>> getAllSurveysForAdmin() async {
    final surveys = await getAllSurveys();
    final liveCounts = await countSubmittedResponsesBySurvey();
    return surveys
        .map(
          (s) => s.copyWith(responseCount: liveCounts[s.id] ?? s.responseCount),
        )
        .toList();
  }

  /// Columns needed to hydrate [Survey.fromSupabaseRow].
  static const surveySelectColumns =
      'id, title, description, status, target_programs, target_batch_years, '
      'open_at, close_at, created_by, created_at, updated_at, '
      'assignment_count, response_count, template_id, template_version, data';

  Future<Survey?> getSurvey(String surveyId) async {
    try {
      final row = await _supabase
          .from('surveys')
          .select(surveySelectColumns)
          .eq('id', surveyId)
          .maybeSingle();
      if (row != null) {
        var survey = Survey.fromSupabaseRow(row);
        final creatorLabel = await _resolveUserDisplayLabel(survey.createdBy);
        if (creatorLabel != null) {
          survey = survey.copyWith(createdByDisplayName: creatorLabel);
        }
        return survey;
      }
    } catch (_) {}
    return null;
  }

  /// Whether [userId] may open [surveyId] from a shared link or
  /// notification. A link is only a locator: the alumnus must have an
  /// assignment, and the survey must be published and in its window.
  Future<SurveyAccess> getSurveyAccess(String surveyId, String userId) async {
    final survey = await getSurvey(surveyId);
    if (survey == null ||
        survey.archived ||
        survey.status == SurveyStatus.draft) {
      return const SurveyAccess(SurveyAccessKind.unavailable);
    }
    final assignments = await getUserAssignments(userId);
    SurveyAssignment? assignment;
    for (final a in assignments) {
      if (a.surveyId == surveyId) {
        assignment = a;
        break;
      }
    }
    if (assignment == null) {
      return SurveyAccess(SurveyAccessKind.notAssigned, survey: survey);
    }
    if (assignment.status == SurveyAssignmentStatus.completed) {
      return SurveyAccess(
        SurveyAccessKind.viewCompleted,
        survey: survey,
        assignment: assignment,
      );
    }
    if (survey.isOpen) {
      return SurveyAccess(
        SurveyAccessKind.take,
        survey: survey,
        assignment: assignment,
      );
    }
    if (survey.isNotYetOpen) {
      return SurveyAccess(
        SurveyAccessKind.notYetOpen,
        survey: survey,
        assignment: assignment,
      );
    }
    return SurveyAccess(
      SurveyAccessKind.closed,
      survey: survey,
      assignment: assignment,
    );
  }

  /// Batch-load surveys by id (avoids N+1 on Home / assignment lists).
  ///
  /// Creator display names are skipped unless [resolveCreators] is true —
  /// attention badges only need schedule / kind fields.
  Future<Map<String, Survey>> getSurveysByIds(
    Iterable<String> surveyIds, {
    bool resolveCreators = false,
  }) async {
    final ids = surveyIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (ids.isEmpty) return {};
    try {
      final rows = await _supabase
          .from('surveys')
          .select(surveySelectColumns)
          .inFilter('id', ids);
      final out = <String, Survey>{};
      for (final row in rows) {
        var survey = Survey.fromSupabaseRow(row);
        if (resolveCreators) {
          final creatorLabel = await _resolveUserDisplayLabel(survey.createdBy);
          if (creatorLabel != null) {
            survey = survey.copyWith(createdByDisplayName: creatorLabel);
          }
        }
        if (survey.id.isNotEmpty) out[survey.id] = survey;
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  Future<String?> _resolveUserDisplayLabel(String userId) async {
    if (userId.trim().isEmpty) return null;
    try {
      final row = await _supabase
          .from('users')
          .select('display_name, email')
          .eq('id', userId)
          .maybeSingle();
      if (row == null) return null;
      final display = (row['display_name'] as String?)?.trim();
      if (display != null && display.isNotEmpty) return display;
      final email = (row['email'] as String?)?.trim();
      if (email != null && email.isNotEmpty) return email;
    } catch (_) {}
    return null;
  }

  /// Prefill survey items from live profile, employment record, and prior answers.
  Future<Map<String, dynamic>> buildPrefillAnswersByQuestionId({
    required List<SurveyQuestion> questions,
    required String userId,
    Map<String, dynamic> existingAnswers = const {},
  }) async {
    final values = <String, dynamic>{};

    final profile = await _userProfileService.getTracerProfile(userId);
    if (profile != null) {
      values.addAll(SurveyPrefillHelper.valuesFromProfile(profile));
    }

    final record = await _idTracerService.getEmploymentRecordByUserId(userId);
    if (record != null) {
      values.addAll(SurveyPrefillHelper.valuesFromEmployment(record));
    }

    // Merge most recent submitted answers for unanswered keys.
    final history = await getUserSubmittedResponses(userId);
    for (final response in history) {
      for (final q in questions) {
        if (existingAnswers[q.id] != null &&
            existingAnswers[q.id].toString().trim().isNotEmpty) {
          continue;
        }
        final prior = response.response.answers[q.id];
        if (prior != null && prior.toString().trim().isNotEmpty) {
          values['prior.${q.id}'] = prior;
        }
      }
    }

    final prefill = SurveyPrefillHelper.applyToQuestions(
      questions: questions,
      valuesByPrefillKey: values,
      existing: existingAnswers,
    );

    // Apply prior submission values for still-empty questions.
    for (final q in questions) {
      if (prefill.containsKey(q.id) || existingAnswers.containsKey(q.id)) {
        continue;
      }
      for (final response in history) {
        final prior = response.response.answers[q.id];
        if (prior != null && prior.toString().trim().isNotEmpty) {
          prefill[q.id] = prior;
          break;
        }
      }
    }

    return prefill;
  }

  /// Submitted survey snapshots for a user, newest first.
  Future<List<SurveyResponseWithMeta>> getUserSubmittedResponses(
    String userId,
  ) async {
    try {
      final supabaseUserId = await _resolveTargetSupabaseUserId(userId);
      if (supabaseUserId == null) return [];

      final rows = await _supabase
          .from('survey_responses')
          .select('*, surveys(title)')
          .eq('user_id', supabaseUserId)
          .eq('status', SurveyResponseStatus.submitted.name)
          .order('submitted_at', ascending: false);

      return rows.map((row) {
        final surveyId = row['survey_id']?.toString() ?? '';
        final surveyJoin = row['surveys'];
        final title = surveyJoin is Map
            ? surveyJoin['title'] as String? ?? 'Survey'
            : 'Survey';
        return SurveyResponseWithMeta(
          response: SurveyResponse.fromSupabaseRow(row, surveyId: surveyId),
          surveyTitle: title,
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }

  /// Fetches the most recent submitted CHED GTS survey answers for [userId],
  /// optionally excluding [excludeSurveyId] (e.g. the survey currently being taken).
  Future<Map<String, dynamic>?> getLatestSubmittedChedAnswers(
    String userId, {
    String? excludeSurveyId,
  }) async {
    final ctx = await getLatestSubmittedChedContext(
      userId,
      excludeSurveyId: excludeSurveyId,
    );
    return ctx?.answers;
  }

  /// Same as [getLatestSubmittedChedAnswers], plus wave title and submit time
  /// for first-job history reuse notices.
  Future<({
    Map<String, dynamic> answers,
    String surveyTitle,
    DateTime? submittedAt,
  })?> getLatestSubmittedChedContext(
    String userId, {
    String? excludeSurveyId,
  }) async {
    try {
      final list = await getUserSubmittedResponses(userId);
      for (final item in list) {
        if (excludeSurveyId != null &&
            item.response.surveyId == excludeSurveyId) {
          continue;
        }
        final answers = item.response.answers;
        if (answers.keys.any((k) => k.startsWith('ched_'))) {
          return (
            answers: Map<String, dynamic>.from(answers),
            surveyTitle: item.surveyTitle,
            submittedAt: item.response.submittedAt,
          );
        }
      }
    } catch (_) {}
    return null;
  }

  Future<List<SurveyQuestion>> getQuestions(String surveyId) async {
    final merged = <String, SurveyQuestion>{};

    try {
      final rows = await _supabase
          .from('survey_questions')
          .select()
          .eq('survey_id', surveyId)
          .order('order', ascending: true);
      for (final row in rows) {
        final question = SurveyQuestion.fromSupabaseRow(
          row,
          surveyId: surveyId,
        );
        if (question.id.isNotEmpty) merged[question.id] = question;
      }
    } catch (_) {}

    final list = merged.values.toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    return list;
  }

  Future<String> createSurvey({
    required String title,
    required String description,
    List<String> targetPrograms = const [],
    List<String> targetBatchYears = const [],
  }) async {
    final userId = AppSession.requireUserId();

    final survey = Survey(
      id: LocalId.generate(),
      title: title,
      description: description,
      status: SurveyStatus.draft,
      targetPrograms: targetPrograms,
      targetBatchYears: targetBatchYears,
      createdBy: userId,
      createdAt: DateTime.now(),
    );

    await _upsertSurveyToSupabase(survey);
    _notifyCatalogChanged();
    unawaited(
      _audit.logAction(
        action: AuditActions.createSurvey,
        resource: 'Survey',
        resourceId: survey.id,
        description: 'Created survey: ${survey.title}',
        userRole: 'admin',
        module: AuditModules.surveys,
        targetLabel: survey.title,
      ),
    );
    return survey.id;
  }

  /// Creates a draft locked CHED GTS (built-in schema, no editable questions).
  Future<String> createBuiltinChedGtsSurvey({
    String? title,
    String? description,
    List<String> targetPrograms = const [],
    List<String> targetBatchYears = const [],
  }) async {
    final userId = AppSession.requireUserId();
    final surveyId = LocalId.generate();
    final survey = Survey(
      id: surveyId,
      title: (title?.trim().isNotEmpty == true)
          ? title!.trim()
          : ChedGtsBuiltin.defaultTitle,
      description: (description?.trim().isNotEmpty == true)
          ? description!.trim()
          : ChedGtsBuiltin.defaultDescription,
      status: SurveyStatus.draft,
      targetPrograms: targetPrograms,
      targetBatchYears: targetBatchYears,
      createdBy: userId,
      createdAt: DateTime.now(),
      kind: ChedGtsBuiltin.kind,
      templateKey: ChedGtsBuiltin.templateKey,
      schemaVersion: ChedGtsBuiltin.schemaVersion,
      templateVersion: ChedGtsBuiltin.schemaVersion,
    );
    await _upsertSurveyToSupabase(survey);
    _notifyCatalogChanged();
    unawaited(
      _audit.logAction(
        action: AuditActions.createSurvey,
        resource: 'Survey',
        resourceId: surveyId,
        description: 'Created CHED GTS survey: ${survey.title}',
        userRole: 'admin',
        module: AuditModules.surveys,
        targetLabel: survey.title,
        meta: {'kind': 'ched_gts'},
      ),
    );
    return surveyId;
  }

  Future<SurveyTemplate?> getSurveyTemplateMeta(String surveyId) async {
    final survey = await getSurvey(surveyId);
    if (survey?.templateId == null) return null;
    return _templateService.getTemplate(survey!.templateId!);
  }

  Future<void> updateSurvey(Survey survey, {bool audit = true}) async {
    await _upsertSurveyToSupabase(survey);
    // Keep alumni list titles in sync (assignments store a title snapshot).
    try {
      await _supabase
          .from('survey_assignments')
          .update({'survey_title': survey.title})
          .eq('survey_id', survey.id);
    } catch (_) {
      // Non-fatal: My Surveys prefers live surveys.title when loaded.
    }
    if (audit) {
      unawaited(
        _audit.logAction(
          action: AuditActions.updateSurvey,
          resource: 'Survey',
          resourceId: survey.id,
          description: 'Updated survey: ${survey.title}',
          userRole: 'admin',
          module: AuditModules.surveys,
          targetLabel: survey.title,
        ),
      );
    }
  }

  Future<void> deleteSurvey(String surveyId) async {
    try {
      // Blocked server-side once the survey has submitted responses.
      await _supabase.from('surveys').delete().eq('id', surveyId);
      _notifyCatalogChanged();
      unawaited(
        _audit.logAction(
          action: AuditActions.deleteSurvey,
          resource: 'Survey',
          resourceId: surveyId,
          description: 'Deleted survey',
          userRole: 'admin',
          module: AuditModules.surveys,
          category: AuditCategories.security,
        ),
      );
    } on PostgrestException catch (e) {
      throw Exception(e.message);
    } catch (e) {
      throw Exception('Error deleting survey: $e');
    }
  }

  Future<void> saveQuestion(SurveyQuestion question) async {
    await _upsertQuestionsToSupabase(question.surveyId, [question]);
  }

  /// Batch upsert (e.g. after reorder). Same persistence path as [saveQuestion].
  Future<void> saveQuestions(List<SurveyQuestion> questions) async {
    if (questions.isEmpty) return;
    final surveyId = questions.first.surveyId;
    await _upsertQuestionsToSupabase(surveyId, questions);
  }

  Future<void> deleteQuestion(String surveyId, String questionId) async {
    try {
      await _supabase.from('survey_questions').delete().eq('id', questionId);
    } catch (e) {
      throw Exception('Error deleting question: $e');
    }
  }

  /// Alumni accounts eligible for new survey assignments.
  ///
  /// Excludes admins, anonymized/removed accounts, deactivated portal users,
  /// and anyone without an active (non-deactivated) alumni list link.
  Future<List<Map<String, dynamic>>> _fetchEligibleAlumni() async {
    final rows = await _supabase.from('users').select();
    final candidates = rows.where((row) {
      final role = (row['role'] as String?)?.toLowerCase() ?? 'user';
      if (role == 'admin') return false;
      if (row['anonymized_at'] != null) return false;
      if (row['deactivated_at'] != null) return false;
      final id = row['id']?.toString() ?? '';
      return id.isNotEmpty;
    }).toList();
    if (candidates.isEmpty) return const [];

    final activeAuthIds = await _activeRosterAuthIds([
      for (final row in candidates) row['id'] as String,
    ]);
    return [
      for (final row in candidates)
        if (activeAuthIds.contains(row['id']?.toString())) row,
    ];
  }

  /// Auth UIDs on the alumni list that are not deactivated.
  Future<Set<String>> _activeRosterAuthIds(List<String> authUids) async {
    if (authUids.isEmpty) return const {};
    final active = <String>{};
    const chunk = 200;
    for (var i = 0; i < authUids.length; i += chunk) {
      final slice = authUids.sublist(
        i,
        i + chunk > authUids.length ? authUids.length : i + chunk,
      );
      try {
        final members = await _supabase
            .from('alumni_members')
            .select('auth_uid')
            .eq('is_deactivated', false)
            .inFilter('auth_uid', slice);
        for (final m in members) {
          final uid = m['auth_uid']?.toString().trim() ?? '';
          if (uid.isNotEmpty) active.add(uid);
        }
      } catch (_) {
        // Fall through with whatever chunks succeeded.
      }
    }
    return active;
  }

  static bool _userRowIsRemoved(Map<String, dynamic>? row) {
    if (row == null) return true;
    return row['anonymized_at'] != null || row['deactivated_at'] != null;
  }

  @visibleForTesting
  static bool userRowIsRemovedForTest(Map<String, dynamic>? row) =>
      _userRowIsRemoved(row);

  /// Pending assignments that would be dropped on publish for ineligible users.
  @visibleForTesting
  static List<SurveyAssignment> pendingAssignmentsToDropForTest({
    required List<SurveyAssignment> existing,
    required Set<String> eligibleAccountIds,
  }) =>
      [
        for (final a in existing)
          if (a.status != SurveyAssignmentStatus.completed &&
              !eligibleAccountIds.contains(a.userId))
            a,
      ];

  /// Whether a users-row candidate would pass the non-roster eligibility gates.
  @visibleForTesting
  static bool userRowPassesEligibilityGatesForTest(Map<String, dynamic> row) {
    final role = (row['role'] as String?)?.toLowerCase() ?? 'user';
    if (role == 'admin') return false;
    if (row['anonymized_at'] != null) return false;
    if (row['deactivated_at'] != null) return false;
    final id = row['id']?.toString() ?? '';
    return id.isNotEmpty;
  }

  bool _matchesTarget(Survey survey, TracerProfile profile) {
    return AudienceTargeting.matches(
      targetPrograms: survey.targetPrograms,
      targetBatchYears: survey.targetBatchYears,
      profile: profile,
    );
  }

  Future<int> countAudience({
    required List<String> targetPrograms,
    required List<String> targetBatchYears,
  }) async {
    final rows = await _fetchEligibleAlumni();
    final profiles = rows.map(TracerProfile.fromSupabaseRow).toList();
    return AudienceTargeting.countMatches(
      targetPrograms: targetPrograms,
      targetBatchYears: targetBatchYears,
      profiles: profiles,
    );
  }

  /// Creates or refreshes assignments. Safe to run again on published surveys.
  ///
  /// Newly assigned alumni are notified by the database (once per survey,
  /// when the survey is published and open), not by this method.
  Future<int> publishSurvey(String surveyId) async {
    final survey = await getSurvey(surveyId);
    if (survey == null) throw Exception('Survey not found');
    if (survey.archived) {
      throw Exception(
        'Unarchive this survey before publishing or re-assigning',
      );
    }

    final questions = await getQuestions(surveyId);
    if (questions.isEmpty && !survey.isChedGtsBuiltin) {
      throw Exception('Add at least one question before publishing');
    }

    final rows = await _fetchEligibleAlumni();
    final existingAssignments = await getSurveyAssignments(surveyId);
    final existingByUser = {for (final a in existingAssignments) a.userId: a};
    final now = DateTime.now();
    final matchedUserIds = <String>[];

    for (final row in rows) {
      final profile = TracerProfile.fromSupabaseRow(row);
      if (!_matchesTarget(survey, profile)) continue;

      final userId = row['id'] as String? ?? '';
      if (userId.isEmpty) continue;
      matchedUserIds.add(userId);

      final isNew = !existingByUser.containsKey(userId);
      final assignment = SurveyAssignment(
        id: isNew ? LocalId.generate() : existingByUser[userId]!.id,
        surveyId: surveyId,
        userId: userId,
        surveyTitle: survey.title,
        status: isNew
            ? SurveyAssignmentStatus.notStarted
            : existingByUser[userId]!.status,
        assignedAt: isNew ? now : existingByUser[userId]!.assignedAt,
        lastReminderAt: existingByUser[userId]?.lastReminderAt,
        reminderCount: existingByUser[userId]?.reminderCount ?? 0,
      );

      try {
        await _supabase
            .from('survey_assignments')
            .upsert(
              assignment.toSupabaseRow(
                surveySupabaseId: surveyId,
                userSupabaseId: userId,
              ),
              onConflict: 'survey_id,user_id',
            );
      } catch (e) {
        throw Exception('Error assigning survey: $e');
      }
    }

    if (matchedUserIds.isEmpty) {
      final hasFilters =
          survey.targetPrograms.isNotEmpty ||
          survey.targetBatchYears.isNotEmpty;
      throw Exception(
        hasFilters
            ? 'No alumni in this program/batch range. Check tracer profiles or adjust filters.'
            : 'No alumni accounts found to assign.',
      );
    }

    // Drop pending assignments for removed/deactivated accounts (keep completed).
    final eligibleAccountIds = {
      for (final row in rows) row['id']?.toString() ?? '',
    }..removeWhere((id) => id.isEmpty);
    await _deletePendingAssignmentsForIneligible(
      surveyId: surveyId,
      existing: existingAssignments,
      eligibleAccountIds: eligibleAccountIds,
    );

    try {
      final existing = await _supabase
          .from('surveys')
          .select('data, open_at')
          .eq('id', surveyId)
          .maybeSingle();
      final data = Map<String, dynamic>.from(existing?['data'] as Map? ?? {});
      final publishedAtIso = now.toUtc().toIso8601String();
      // Sticky first-publish timestamp (survives re-publish / assignment refresh).
      data['publishedAt'] ??= publishedAtIso;

      final patch = <String, dynamic>{
        'status': SurveyStatus.published.name,
        'updated_at': publishedAtIso,
        'data': data,
      };
      // If no schedule window was set, record open_at on first publish.
      if (existing?['open_at'] == null && survey.openAt == null) {
        patch['open_at'] = publishedAtIso;
      }

      await _supabase.from('surveys').update(patch).eq('id', surveyId);
    } catch (e) {
      throw Exception('Error publishing survey: $e');
    }

    // Freeze roster membership / registration once at first publish.
    try {
      await _supabase.rpc(
        'capture_survey_roster_snapshot',
        params: {'p_survey_id': surveyId},
      );
    } catch (_) {
      // Assignments already saved; list tallies fall back without a snapshot.
    }

    _notifyCatalogChanged();
    unawaited(
      _audit.logAction(
        action: AuditActions.publishSurvey,
        resource: 'Survey',
        resourceId: surveyId,
        description:
            'Published survey: ${survey.title} (${matchedUserIds.length} assigned)',
        changes: {'assignedCount': matchedUserIds.length},
        userRole: 'admin',
        module: AuditModules.surveys,
        targetLabel: survey.title,
      ),
    );
    return matchedUserIds.length;
  }

  Future<List<SurveyAssignment>> getUserAssignments(String userId) async {
    try {
      final supabaseUserId = await _resolveTargetSupabaseUserId(userId);
      if (supabaseUserId == null) return [];

      final rows = await _supabase
          .from('survey_assignments')
          .select(
            'id, survey_id, user_id, survey_title, status, assigned_at, '
            'last_reminder_at, reminder_count',
          )
          .eq('user_id', supabaseUserId);
      final list = rows.map(SurveyAssignment.fromSupabaseRow).toList()
        ..sort((a, b) => b.assignedAt.compareTo(a.assignedAt));
      return list;
    } catch (_) {
      return [];
    }
  }

  Stream<List<SurveyAssignment>> watchUserAssignments(String userId) {
    final controller = StreamController<List<SurveyAssignment>>();

    Future<void> emit() async {
      try {
        final items = await getUserAssignments(userId);
        if (!controller.isClosed) controller.add(items);
      } catch (_) {
        if (!controller.isClosed) controller.add(const []);
      }
    }

    StreamSubscription<dynamic>? supabaseSub;
    Timer? poller;

    Future<void> startPolling() async {
      await supabaseSub?.cancel();
      supabaseSub = null;
      poller?.cancel();
      poller = Timer.periodic(const Duration(seconds: 20), (_) => emit());
    }

    controller.onListen = () async {
      await emit();
      try {
        final supabaseUserId = await _resolveTargetSupabaseUserId(userId);
        if (supabaseUserId == null) {
          await startPolling();
          return;
        }
        supabaseSub = _supabase
            .from('survey_assignments')
            .stream(primaryKey: ['id'])
            .eq('user_id', supabaseUserId)
            .listen(
              (_) => emit(),
              onError: (_) => startPolling(),
              cancelOnError: true,
            );
      } catch (_) {
        await startPolling();
      }
    };

    controller.onCancel = () async {
      poller?.cancel();
      await supabaseSub?.cancel();
    };

    return controller.stream;
  }

  Future<SurveyResponse?> getResponse(String surveyId, String userId) async {
    try {
      final userSupabaseId = await _resolveTargetSupabaseUserId(userId);
      if (userSupabaseId != null) {
        final row = await _supabase
            .from('survey_responses')
            .select()
            .eq('survey_id', surveyId)
            .eq('user_id', userSupabaseId)
            .maybeSingle();
        if (row != null) {
          return SurveyResponse.fromSupabaseRow(row, surveyId: surveyId);
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> recordSurveyOpened(
    String surveyId, {
    SurveyClientContext? clientContext,
  }) async {
    final ctx = clientContext ?? SurveyClientContext.capture();
    try {
      await _supabase.rpc(
        'record_survey_opened',
        params: {
          'p_survey_id': surveyId,
          'p_device_category': ctx.deviceCategory,
          'p_platform_family': ctx.platformFamily,
          'p_browser_family': ctx.browserFamily,
        },
      );
    } catch (_) {}
  }

  Future<List<SurveyResponseEvent>> getResponseEvents({
    required String surveyId,
    required String userId,
  }) async {
    try {
      final userSupabaseId = await _resolveTargetSupabaseUserId(userId);
      if (userSupabaseId == null) return [];

      final rows = await _supabase
          .from('survey_response_events')
          .select()
          .eq('survey_id', surveyId)
          .eq('user_id', userSupabaseId)
          .order('created_at', ascending: true);
      return rows
          .map((row) => SurveyResponseEvent.fromSupabaseRow(row))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveResponse({
    required String surveyId,
    required Map<String, dynamic> answers,
    required bool submit,
    SurveyClientContext? clientContext,
    bool marriageNameChangeOptedIn = false,
  }) async {
    final userId = AppSession.requireUserId();
    final survey = await getSurvey(surveyId);
    final questions = await getQuestions(surveyId);

    if (survey != null && !survey.acceptsResponses) {
      if (survey.isNotYetOpen && survey.openAt != null) {
        throw Exception(
          'This survey is scheduled to open later. '
          'Please come back when it becomes available.',
        );
      }
      if (survey.isPastClose) {
        throw Exception(
          'This survey is closed and no longer accepts responses.',
        );
      }
      throw Exception('This survey is not currently available for responses.');
    }

    // Possession of a survey id (e.g. from a shared link) is not access:
    // only assigned alumni may save or submit a response.
    final assignments = await getUserAssignments(userId);
    if (!assignments.any((a) => a.surveyId == surveyId)) {
      throw Exception('This survey was not assigned to your account.');
    }

    var pruned = Map<String, dynamic>.from(answers);
    if (survey?.isChedGtsBuiltin == true) {
      pruned = ChedGtsVisibility.pruneHiddenAnswers(pruned);
      if (submit) {
        final missing = ChedGtsVisibility.missingRequired(pruned);
        if (missing.isNotEmpty) {
          final first = ChedGtsBuiltin.byId(missing.first);
          throw Exception(
            'Please answer: ${first?.chedNumber ?? missing.first}. '
            '${first?.prompt ?? "required item"}',
          );
        }
      }
    } else if (submit) {
      final rules = survey?.visibilityRules ?? const {};
      pruned = ClassicSurveyVisibility.pruneHiddenAnswers(
        questions: questions,
        answers: pruned,
        rules: rules,
      );
      final visible = ClassicSurveyVisibility.visibleQuestions(
        questions: questions,
        answers: pruned,
        rules: rules,
      );
      for (final q in visible) {
        if (!q.required) continue;
        final answer = pruned[q.id];
        if (answer == null || answer.toString().trim().isEmpty) {
          throw Exception('Please answer: ${q.prompt}');
        }
      }
    }

    final now = DateTime.now();
    final ctx = clientContext ?? SurveyClientContext.capture();
    final existing = await getResponse(surveyId, userId);
    final wasSubmitted = existing?.status == SurveyResponseStatus.submitted;
    if (wasSubmitted) {
      throw Exception(
        'You already submitted this survey. Submitted answers can no longer be changed.',
      );
    }
    final response = SurveyResponse(
      surveyId: surveyId,
      userId: userId,
      answers: pruned,
      status: submit
          ? SurveyResponseStatus.submitted
          : SurveyResponseStatus.draft,
      submittedAt: submit ? now : null,
      updatedAt: now,
      openedAt: existing?.openedAt,
      firstDraftAt: existing?.firstDraftAt ?? (!submit ? now : null),
      deviceCategory: existing?.deviceCategory ?? ctx.deviceCategory,
      platformFamily: existing?.platformFamily ?? ctx.platformFamily,
      browserFamily: existing?.browserFamily ?? ctx.browserFamily,
    );

    final status = submit
        ? SurveyAssignmentStatus.completed
        : SurveyAssignmentStatus.inProgress;

    try {
      final userSupabaseId =
          _bridge.currentSupabaseUserId ??
          await _bridge.resolveSupabaseUserId(userId);
      if (userSupabaseId == null) {
        throw Exception('Survey or user not found');
      }

      await _supabase
          .from('survey_responses')
          .upsert(
            response.toSupabaseRow(
              surveySupabaseId: surveyId,
              userSupabaseId: userSupabaseId,
            ),
            onConflict: 'survey_id,user_id',
          );
      await _recordResponseLifecycleEvent(
        surveyId: surveyId,
        userSupabaseId: userSupabaseId,
        submit: submit,
        wasSubmitted: wasSubmitted,
        clientContext: ctx,
        setFirstDraftAt: !submit && existing?.firstDraftAt == null,
      );
      await _supabase
          .from('survey_assignments')
          .update({
            'status': status.name,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('survey_id', surveyId)
          .eq('user_id', userSupabaseId);

      if (submit) {
        if (survey?.isChedGtsBuiltin == true) {
          await _syncProfileFromBuiltinChedGts(
            userId: userId,
            answers: pruned,
            marriageNameChangeOptedIn: marriageNameChangeOptedIn,
          );
        } else {
          await _syncProfileFromSurveySubmission(
            userId: userId,
            questions: questions,
            answers: pruned,
          );
        }
        unawaited(
          _audit.logAction(
            action: AuditActions.submitSurveyResponse,
            resource: 'Survey',
            resourceId: surveyId,
            description: 'Submitted survey response',
            module: AuditModules.surveys,
            targetLabel: survey?.title,
            // Answers intentionally omitted from activity logs.
          ),
        );
      }
    } catch (e) {
      throw Exception('Error saving survey response: $e');
    }
  }

  Future<void> _recordResponseLifecycleEvent({
    required String surveyId,
    required String userSupabaseId,
    required bool submit,
    required bool wasSubmitted,
    required SurveyClientContext clientContext,
    required bool setFirstDraftAt,
  }) async {
    try {
      if (setFirstDraftAt) {
        await _supabase
            .from('survey_responses')
            .update({
              'first_draft_at': DateTime.now().toUtc().toIso8601String(),
            })
            .eq('survey_id', surveyId)
            .eq('user_id', userSupabaseId)
            .isFilter('first_draft_at', null);
      }

      if (!submit) {
        await _supabase.from('survey_response_events').insert({
          'survey_id': surveyId,
          'user_id': userSupabaseId,
          'event_type': 'draft_saved',
          'device_category': clientContext.deviceCategory,
          'platform_family': clientContext.platformFamily,
          'browser_family': clientContext.browserFamily,
        });
        return;
      }

      if (!wasSubmitted) {
        await _supabase.from('survey_response_events').insert({
          'survey_id': surveyId,
          'user_id': userSupabaseId,
          'event_type': 'submitted',
          'device_category': clientContext.deviceCategory,
          'platform_family': clientContext.platformFamily,
          'browser_family': clientContext.browserFamily,
        });
      }
    } catch (_) {}
  }

  /// Server-gated rename after marriage (updates live + roster + audit).
  Future<void> applyMarriageNameChange(String newName) async {
    await _supabase.rpc(
      'apply_marriage_name_change',
      params: {'p_new_name': newName.trim()},
    );
  }

  Future<void> _syncProfileFromBuiltinChedGts({
    required String userId,
    required Map<String, dynamic> answers,
    bool marriageNameChangeOptedIn = false,
  }) async {
    String? desiredName;
    try {
      final current = await _userProfileService.getTracerProfile(userId);
      if (current == null) return;
      if (marriageNameChangeOptedIn) {
        final raw = answers['ched_1']?.toString().trim() ?? '';
        if (raw.isNotEmpty && raw != current.displayName.trim()) {
          desiredName = raw;
        }
      }
      final synced = ChedGtsPrefill.mergeIntoProfile(
        current: current,
        answers: answers,
        allowNameChange: marriageNameChangeOptedIn,
      );
      await _userProfileService.saveTracerProfile(synced, source: 'tracer');
      UserProfileEvents.notifyProfileFieldsChanged();
    } catch (_) {
      // Profile sync is best-effort except for an opted-in rename below.
      if (desiredName == null) return;
    }
    if (desiredName != null) {
      // Civil status is Married in the DB after the save above, so the RPC
      // gate passes; it writes both names and the audit row.
      await applyMarriageNameChange(desiredName);
      UserProfileEvents.notifyProfileFieldsChanged();
    }
  }

  Future<void> _syncProfileFromSurveySubmission({
    required String userId,
    required List<SurveyQuestion> questions,
    required Map<String, dynamic> answers,
  }) async {
    try {
      final current = await _userProfileService.getTracerProfile(userId);
      if (current == null) return;
      final updates = ProfileSurveySync.profileUpdatesFromAnswers(
        questions: questions,
        answers: answers,
        current: current,
      );
      if (updates.isEmpty) return;
      final synced = ProfileSurveySync.applyUpdates(current, updates);
      await _userProfileService.saveTracerProfile(synced, source: 'survey');
    } catch (_) {}
  }

  Future<List<SurveyResponse>> getSurveyResponses(String surveyId) async {
    try {
      final rows = await fetchAllPages(
        (from, to) => _supabase
            .from('survey_responses')
            .select()
            .eq('survey_id', surveyId)
            .eq('status', SurveyResponseStatus.submitted.name)
            .order('id')
            .range(from, to),
      );
      final merged = <String, SurveyResponse>{};
      for (final row in rows) {
        final response = SurveyResponse.fromSupabaseRow(
          row,
          surveyId: surveyId,
        );
        if (response.userId.isNotEmpty) {
          merged[response.userId] = response;
        }
      }
      return merged.values.toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<SurveyResponse>> _fetchAllSurveyResponses(String surveyId) async {
    try {
      final rows = await _supabase
          .from('survey_responses')
          .select()
          .eq('survey_id', surveyId);
      return rows
          .map((row) => SurveyResponse.fromSupabaseRow(row, surveyId: surveyId))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Count of submitted responses (source of truth for reporting).
  Future<int> countSubmittedResponses(String surveyId) async {
    final list = await getSurveyResponses(surveyId);
    return list.length;
  }

  Future<Map<String, int>> countAssignmentsBySurvey({
    bool activeRegisteredOnly = false,
  }) async {
    final counts = <String, int>{};
    try {
      Set<String>? activeIds;
      if (activeRegisteredOnly) {
        activeIds = await _activeRegisteredUserIds();
        if (activeIds.isEmpty) return counts;
      }

      var query = _supabase.from('survey_assignments').select('survey_id');
      if (activeIds != null) {
        query = query.inFilter('user_id', activeIds.toList());
      }
      final rows = await query;
      for (final row in rows) {
        final surveyId = row['survey_id']?.toString() ?? '';
        if (surveyId.isEmpty) continue;
        counts[surveyId] = (counts[surveyId] ?? 0) + 1;
      }
    } catch (_) {}
    return counts;
  }

  Future<List<SurveyAssignment>> getSurveyAssignments(String surveyId) async {
    try {
      final rows = await _supabase
          .from('survey_assignments')
          .select()
          .eq('survey_id', surveyId);
      final merged = <String, SurveyAssignment>{};
      for (final row in rows) {
        final assignment = SurveyAssignment.fromSupabaseRow(row);
        if (assignment.id.isNotEmpty) merged[assignment.id] = assignment;
      }
      return merged.values.toList();
    } catch (_) {
      return [];
    }
  }

  /// All incomplete assignments (notStarted + inProgress) across surveys.
  Future<int> countPendingSurveyAssignments({
    bool activeRegisteredOnly = false,
  }) async {
    try {
      Set<String>? activeIds;
      if (activeRegisteredOnly) {
        activeIds = await _activeRegisteredUserIds();
        if (activeIds.isEmpty) return 0;
      }

      var query = _supabase
          .from('survey_assignments')
          .count(CountOption.exact)
          .inFilter('status', [
            SurveyAssignmentStatus.notStarted.name,
            SurveyAssignmentStatus.inProgress.name,
          ]);
      if (activeIds != null) {
        query = query.inFilter('user_id', activeIds.toList());
      }
      return await query;
    } catch (_) {
      return 0;
    }
  }

  /// Per-user CHED GTS wave progress for the admin directory: auth uid →
  /// how many waves the member was assigned vs has submitted. A submitted
  /// response without an assignment still counts (as both assigned and
  /// submitted), and a `completed` assignment counts as submitted.
  Future<Map<String, ({int assigned, int submitted})>>
  getChedGtsProgressByUser() async {
    try {
      final surveyRows = await _supabase.from('surveys').select('id, data');
      final chedIds = <String>[
        for (final row in surveyRows)
          if (_isChedGtsData(row['data'])) row['id']?.toString() ?? '',
      ].where((id) => id.isNotEmpty).toList();
      if (chedIds.isEmpty) return {};

      final assignments = await fetchAllPages(
        (from, to) => _supabase
            .from('survey_assignments')
            .select('survey_id, user_id, status')
            .inFilter('survey_id', chedIds)
            .order('survey_id')
            .order('user_id')
            .range(from, to),
      );
      final responses = await fetchAllPages(
        (from, to) => _supabase
            .from('survey_responses')
            .select('survey_id, user_id')
            .inFilter('survey_id', chedIds)
            .eq('status', SurveyResponseStatus.submitted.name)
            .order('survey_id')
            .order('user_id')
            .range(from, to),
      );
      return chedProgressFromRows(
        assignments: assignments,
        responses: responses,
      );
    } catch (_) {
      return {};
    }
  }

  static bool _isChedGtsData(dynamic data) {
    if (data is! Map) return false;
    if (data['archived'] == true) return false;
    return data['kind'] == 'ched_gts_builtin' ||
        data['template_key'] == 'ched_gts_builtin';
  }

  /// Merges assignment/response rows into per-user wave counts.
  static Map<String, ({int assigned, int submitted})> chedProgressFromRows({
    required Iterable<Map<String, dynamic>> assignments,
    required Iterable<Map<String, dynamic>> responses,
  }) {
    final assigned = <String, Set<String>>{};
    final submitted = <String, Set<String>>{};

    void add(Map<String, Set<String>> map, Map<String, dynamic> row) {
      final user = row['user_id']?.toString() ?? '';
      final survey = row['survey_id']?.toString() ?? '';
      if (user.isEmpty || survey.isEmpty) return;
      map.putIfAbsent(user, () => {}).add(survey);
    }

    for (final row in assignments) {
      add(assigned, row);
      if (row['status']?.toString() == SurveyAssignmentStatus.completed.name) {
        add(submitted, row);
      }
    }
    for (final row in responses) {
      add(submitted, row);
    }

    final users = {...assigned.keys, ...submitted.keys};
    return {
      for (final user in users)
        user: (
          assigned: {...?assigned[user], ...?submitted[user]}.length,
          submitted: (submitted[user] ?? const <String>{}).length,
        ),
    };
  }

  /// Single-query survey stats for admin dashboard (avoids N+1 reads).
  Future<
    ({
      int publishedCount,
      int totalAssignments,
      int totalResponses,
      int unreadResponses,
    })
  >
  getAdminDashboardSurveyStats() async {
    try {
      final surveys = await getAllSurveysForAdmin();
      final activeAssignments = await countAssignmentsBySurvey(
        activeRegisteredOnly: true,
      );
      final liveCounts = await countSubmittedResponsesBySurvey(
        activeRegisteredOnly: true,
      );
      var published = 0;
      var assignments = 0;
      var responses = 0;
      for (final survey in surveys) {
        if (survey.archived) continue;
        final submitted = liveCounts[survey.id] ?? survey.responseCount;
        final assigned = activeAssignments[survey.id] ?? 0;
        if (survey.status == SurveyStatus.published) published++;
        assignments += assigned;
        responses += submitted;
      }

      // Submitted responses the admin has not yet opened in View responses
      // (NOT pending assignments — publishing must not raise this alert).
      var unread = 0;
      try {
        final rows = await _supabase.from('surveys').select('id, data');
        for (final row in rows) {
          final id = row['id']?.toString() ?? '';
          if (id.isEmpty) continue;
          final data = row['data'] is Map
              ? Map<String, dynamic>.from(row['data'] as Map)
              : <String, dynamic>{};
          if (data['archived'] == true) continue;
          final lastSeen =
              (data['adminLastSeenResponseCount'] as num?)?.toInt() ?? 0;
          final submitted = liveCounts[id] ?? 0;
          if (submitted > lastSeen) unread += submitted - lastSeen;
        }
      } catch (_) {}

      return (
        publishedCount: published,
        totalAssignments: assignments,
        totalResponses: responses,
        unreadResponses: unread,
      );
    } catch (_) {
      return (
        publishedCount: 0,
        totalAssignments: 0,
        totalResponses: 0,
        unreadResponses: 0,
      );
    }
  }

  /// Admin notification count for submitted responses not yet viewed in admin.
  Future<int> countUnreadSurveyResponsesForAdmin() async {
    final stats = await getAdminDashboardSurveyStats();
    return stats.unreadResponses;
  }

  /// Fast unread count (same single-query path as [getAdminDashboardSurveyStats]).
  Future<int> countUnreadSurveyResponsesForAdminFast() async {
    final stats = await getAdminDashboardSurveyStats();
    return stats.unreadResponses;
  }

  /// Marks all current submitted responses as seen by admin for this survey.
  Future<void> markSurveyResponsesSeenByAdmin(String surveyId) async {
    final liveSubmitted = await countSubmittedResponses(surveyId);
    try {
      final row = await _supabase
          .from('surveys')
          .select('data, open_at, created_at, status')
          .eq('id', surveyId)
          .maybeSingle();
      final data = Map<String, dynamic>.from(row?['data'] as Map? ?? {});
      var dirty = false;

      final prevSeen =
          (data['adminLastSeenResponseCount'] as num?)?.toInt() ?? 0;
      if (prevSeen != liveSubmitted || data['adminLastSeenAt'] == null) {
        data['adminLastSeenResponseCount'] = liveSubmitted;
        data['adminLastSeenAt'] = DateTime.now().toUtc().toIso8601String();
        dirty = true;
      }

      // Heal older published surveys that never stored a sticky publish time.
      final status = row?['status'] as String?;
      if (data['publishedAt'] == null &&
          status != null &&
          status != SurveyStatus.draft.name) {
        final seed = row?['open_at'] ?? row?['created_at'];
        if (seed != null) {
          data['publishedAt'] = seed is DateTime
              ? seed.toUtc().toIso8601String()
              : seed.toString();
          dirty = true;
        }
      }

      if (!dirty) return;

      // Update badge cursor / heal publish stamp only — do not bump updated_at.
      await _supabase.from('surveys').update({'data': data}).eq('id', surveyId);
    } catch (e) {
      throw Exception('Error marking survey responses seen: $e');
    }
  }

  Future<void> closeSurvey(String surveyId) async {
    try {
      await _supabase
          .from('surveys')
          .update({
            'status': SurveyStatus.closed.name,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', surveyId);
      _notifyCatalogChanged();
      unawaited(
        _audit.logAction(
          action: AuditActions.closeSurvey,
          resource: 'Survey',
          resourceId: surveyId,
          description: 'Closed survey',
          userRole: 'admin',
          module: AuditModules.surveys,
        ),
      );
    } catch (e) {
      throw Exception('Error closing survey: $e');
    }
  }

  /// Soft-archive via `surveys.data.archived`.
  ///
  /// Archive is a history bin (responses stay on this survey). Reuse a
  /// template via [duplicateSurvey] — unarchive/restore is not supported.
  Future<void> setSurveyArchived(
    String surveyId, {
    required bool archived,
  }) async {
    final survey = await getSurvey(surveyId);
    if (survey == null) throw Exception('Survey not found');

    if (!archived) {
      throw Exception(
        'Archived surveys cannot be restored. '
        'Duplicate to create a new draft from this template.',
      );
    }

    await updateSurvey(survey.copyWith(archived: true), audit: false);

    _notifyCatalogChanged();
    unawaited(
      _audit.logAction(
        action: AuditActions.archiveSurvey,
        resource: 'Survey',
        resourceId: surveyId,
        description: 'Archived survey: ${survey.title}',
        userRole: 'admin',
        module: AuditModules.surveys,
        targetLabel: survey.title,
      ),
    );
  }

  /// Clones survey metadata + questions (and remapped visibility rules) as a draft.
  /// Builtin CHED copies keep locked kind/schema with no question rows.
  Future<String> duplicateSurvey(String sourceId) async {
    final source = await getSurvey(sourceId);
    if (source == null) throw Exception('Survey not found');
    final userId = AppSession.requireUserId();
    final newId = LocalId.generate();
    final now = DateTime.now();

    Map<String, SurveyVisibilityRule> remappedRules = const {};
    List<SurveyQuestion> newQuestions = const [];

    if (!source.isChedGtsBuiltin) {
      final questions = await getQuestions(sourceId);
      final idMap = <String, String>{
        for (final q in questions) q.id: LocalId.generate(),
      };
      newQuestions = [
        for (final q in questions)
          SurveyQuestion(
            id: idMap[q.id]!,
            surveyId: newId,
            order: q.order,
            type: q.type,
            prompt: q.prompt,
            required: q.required,
            options: List<String>.from(q.options),
            scaleMin: q.scaleMin,
            scaleMax: q.scaleMax,
            section: q.section,
            chedItemNumber: q.chedItemNumber,
            prefillKey: q.prefillKey,
            isStandardItem: q.isStandardItem,
          ),
      ];
      remappedRules = {
        for (final e in source.visibilityRules.entries)
          if (idMap.containsKey(e.key) &&
              idMap.containsKey(e.value.sourceQuestionId))
            idMap[e.key]!: e.value.copyWith(
              sourceQuestionId: idMap[e.value.sourceQuestionId]!,
            ),
      };
    }

    final copy = Survey(
      id: newId,
      title: source.title.trim().isEmpty
          ? 'Untitled survey (Copy)'
          : '${source.title} (Copy)',
      description: source.description,
      status: SurveyStatus.draft,
      targetPrograms: List<String>.from(source.targetPrograms),
      targetBatchYears: List<String>.from(source.targetBatchYears),
      openAt: null,
      closeAt: null,
      createdBy: userId,
      createdAt: now,
      updatedAt: now,
      assignmentCount: 0,
      responseCount: 0,
      templateId: source.templateId,
      templateVersion: source.templateVersion,
      kind: source.kind,
      templateKey: source.templateKey,
      schemaVersion: source.schemaVersion,
      visibilityRules: remappedRules,
      archived: false,
      autoAssignNewAlumni: source.autoAssignNewAlumni,
      aiHelpEnabled: source.aiHelpEnabled,
    );

    await _upsertSurveyToSupabase(copy);
    if (newQuestions.isNotEmpty) {
      await _upsertQuestionsToSupabase(newId, newQuestions);
    }
    _notifyCatalogChanged();
    unawaited(
      _audit.logAction(
        action: AuditActions.duplicateSurvey,
        resource: 'Survey',
        resourceId: newId,
        description: 'Duplicated survey from ${source.title}',
        changes: {'sourceId': sourceId},
        userRole: 'admin',
        module: AuditModules.surveys,
        targetLabel: copy.title,
      ),
    );
    return newId;
  }

  void _notifyCatalogChanged() {
    SurveyCatalogRefresh.instance.notifyChanged();
  }

  Future<List<SurveyParticipant>> getSurveyParticipants(String surveyId) async {
    final assignments = await getSurveyAssignments(surveyId);
    final responses = await _fetchAllSurveyResponses(surveyId);
    final responseByUser = {for (final r in responses) r.userId: r};

    final userIds = assignments
        .map((a) => a.userId)
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    final userRowsById = <String, Map<String, dynamic>>{};
    if (userIds.isNotEmpty) {
      try {
        final rows = await _supabase
            .from('users')
            .select()
            .inFilter('id', userIds);
        for (final row in rows) {
          final id = row['id']?.toString();
          if (id != null && id.isNotEmpty) {
            userRowsById[id] = Map<String, dynamic>.from(row);
          }
        }
      } catch (_) {}
    }

    final activeRosterIds = await _activeRosterAuthIds(userIds);

    final participants = <SurveyParticipant>[];
    for (final assignment in assignments) {
      final row = userRowsById[assignment.userId];
      final profile = row != null ? TracerProfile.fromSupabaseRow(row) : null;
      final studentId = (row?['student_id'] as String?)?.trim();
      final avatar = (row?['profile_image_base64'] as String?)?.trim();
      participants.add(
        SurveyParticipant(
          assignment: assignment,
          displayName: (profile?.displayName.isNotEmpty ?? false)
              ? profile!.displayName
              : (profile?.email ?? ''),
          email: profile?.email ?? '',
          program: profile?.program ?? '',
          batchYear: profile?.batchYear ?? '',
          studentId: studentId != null && studentId.isNotEmpty
              ? studentId
              : null,
          profileImageUrl: avatar != null && avatar.isNotEmpty ? avatar : null,
          response: responseByUser[assignment.userId],
          isRemovedAccount: _userRowIsRemoved(row),
          hasActiveRosterLink: activeRosterIds.contains(assignment.userId),
        ),
      );
    }

    participants.sort((a, b) {
      if (a.showInPending != b.showInPending) {
        return a.showInPending ? -1 : 1;
      }
      if (a.isPending != b.isPending) return a.isPending ? -1 : 1;
      return b.assignment.assignedAt.compareTo(a.assignment.assignedAt);
    });
    return participants;
  }

  List<SurveyParticipant> pendingParticipants(List<SurveyParticipant> all) =>
      all.where((p) => p.showInPending).toList();

  /// Removes not-started / in-progress assignments for accounts that are no
  /// longer assignable. Completed assignments are kept for history.
  Future<void> _deletePendingAssignmentsForIneligible({
    required String surveyId,
    required List<SurveyAssignment> existing,
    required Set<String> eligibleAccountIds,
  }) async {
    final toRemove = [
      for (final a in existing)
        if (a.status != SurveyAssignmentStatus.completed &&
            !eligibleAccountIds.contains(a.userId))
          a,
    ];
    for (final a in toRemove) {
      try {
        await _supabase.from('survey_assignments').delete().eq('id', a.id);
      } catch (_) {
        try {
          await _supabase
              .from('survey_assignments')
              .delete()
              .eq('survey_id', surveyId)
              .eq('user_id', a.userId);
        } catch (_) {}
      }
    }
  }

  Future<SurveyReminderResult> sendReminders({
    required String surveyId,
    required List<String> userIds,
    bool inApp = true,
    bool email = true,
    bool sms = false,
  }) async {
    if (userIds.isEmpty) {
      return const SurveyReminderResult();
    }

    final survey = await getSurvey(surveyId);
    if (survey == null) throw Exception('Survey not found');

    EmailService? emailService;
    if (email && EmailDeliveryConfig.isConfigured) {
      emailService = EmailService();
    }

    var inAppSent = 0;
    var emailSent = 0;
    var emailSkippedNoAddress = 0;
    var emailSkippedOptedOut = 0;
    var smsSent = 0;
    var smsSkippedNoMobile = 0;
    var smsSkippedOptedOut = 0;
    final emailEnabled = email && EmailDeliveryConfig.isConfigured;
    final emailSkippedNotConfigured = email && !EmailDeliveryConfig.isConfigured
        ? userIds.length
        : 0;
    final smsEnabled = sms && SmsDeliveryConfig.isConfigured;
    final smsSkippedNotConfigured = sms && !SmsDeliveryConfig.isConfigured
        ? userIds.length
        : 0;
    final failures = <String>[];

    // The link is a locator only: opening it still requires sign-in and
    // an assignment for this alumnus (see SurveyService.getSurveyAccess).
    final shareable = ShareableContent.fromSurvey(survey);
    final actionUrl = shareable.isShareable ? shareable.canonicalUrl : null;
    final actionLabel = survey.isChedGtsBuiltin
        ? 'Answer the tracer study'
        : 'Answer the survey';
    final description = survey.description.trim();
    final reminderMessage = description.isNotEmpty
        ? description
        : survey.isChedGtsBuiltin
        ? 'This is a reminder to complete the Graduate Tracer Study. '
              'Your responses help USTP improve its programs and services '
              'for future graduates.'
        : 'This is a reminder to complete this USTP alumni survey. '
              'Your feedback helps USTP improve its programs and services.';
    final deadlineText = survey.closeAt == null
        ? null
        : 'Please respond on or before '
              '${DateFormat('MMMM d, yyyy').format(survey.closeAt!.toLocal())}.';

    // In-app reminders: server-side, at most one per alumnus per survey per
    // day (repeat clicks the same day are skipped).
    if (inApp) {
      try {
        final sent = await _supabase.rpc(
          'admin_send_survey_reminders',
          params: {'p_survey_id': surveyId, 'p_user_ids': userIds},
        );
        inAppSent = (sent as num?)?.toInt() ?? 0;
      } catch (e) {
        failures.add('In-app reminders: $e');
      }
    }

    var smsModeDisabled = false;
    if (smsEnabled) {
      try {
        final response = await _supabase.functions.invoke(
          SmsDeliveryConfig.functionName,
          body: {
            'surveyId': surveyId,
            'userIds': userIds,
          },
        );
        final data = response.data;
        if (data is Map) {
          if (data['skipped'] == 'sms_disabled') {
            smsModeDisabled = true;
          } else {
            smsSent = (data['sent'] as num?)?.toInt() ?? 0;
            smsSkippedNoMobile =
                (data['skippedNoMobile'] as num?)?.toInt() ?? 0;
            smsSkippedOptedOut =
                (data['skippedOptedOut'] as num?)?.toInt() ?? 0;
            final remoteFailures = data['failures'];
            if (remoteFailures is List) {
              for (final f in remoteFailures) {
                failures.add('SMS: $f');
              }
            }
          }
        }
      } catch (e) {
        failures.add('SMS reminders: $e');
      }
    }

    for (final userId in userIds) {
      Map<String, dynamic>? row;
      try {
        row = await _supabase
            .from('users')
            .select()
            .eq('id', userId)
            .maybeSingle();
      } catch (_) {}
      final profile = row != null ? TracerProfile.fromSupabaseRow(row) : null;
      final name = (profile?.displayName.isNotEmpty ?? false)
          ? profile!.displayName
          : (row?['email'] as String? ?? 'Alumni');

      if (emailEnabled) {
        final address = (profile?.email ?? '').trim();
        if (address.isEmpty || !address.contains('@')) {
          emailSkippedNoAddress++;
        } else {
          try {
            final sent = await emailService!.sendSurveyReminderEmail(
              toEmail: address,
              userName: name,
              surveyTitle: survey.title,
              message: reminderMessage,
              actionUrl: actionUrl,
              actionLabel: actionLabel,
              deadlineText: deadlineText,
            );
            if (sent) {
              emailSent++;
            } else {
              emailSkippedOptedOut++;
            }
          } catch (e) {
            failures.add('$name (email): $e');
          }
        }
      }

      try {
        final assignmentRow = await _supabase
            .from('survey_assignments')
            .select('reminder_count')
            .eq('survey_id', surveyId)
            .eq('user_id', userId)
            .maybeSingle();
        final current = assignmentRow?['reminder_count'] as int? ?? 0;
        await _supabase
            .from('survey_assignments')
            .update({
              'last_reminder_at': DateTime.now().toUtc().toIso8601String(),
              'reminder_count': current + 1,
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            })
            .eq('survey_id', surveyId)
            .eq('user_id', userId);
      } catch (_) {}
    }

    final result = SurveyReminderResult(
      inAppSent: inAppSent,
      emailSent: emailSent,
      emailSkippedNoAddress: emailSkippedNoAddress,
      emailSkippedNotConfigured: emailSkippedNotConfigured,
      emailSkippedOptedOut: emailSkippedOptedOut,
      smsSent: smsSent,
      smsSkippedNoMobile: smsSkippedNoMobile,
      smsSkippedOptedOut: smsSkippedOptedOut,
      smsSkippedNotConfigured: smsModeDisabled
          ? userIds.length
          : smsSkippedNotConfigured,
      failures: failures,
    );
    unawaited(
      _audit.logAction(
        action: AuditActions.sendSurveyReminders,
        resource: 'Survey',
        resourceId: surveyId,
        description:
            'Sent survey reminders (in-app: $inAppSent, email: $emailSent, '
            'sms: $smsSent)',
        changes: {
          'recipientCount': userIds.length,
          'inAppSent': inAppSent,
          'emailSent': emailSent,
          'smsSent': smsSent,
          'failureCount': failures.length,
        },
        status: failures.isEmpty
            ? AuditStatus.success
            : AuditStatus.failed,
        userRole: 'admin',
        module: AuditModules.surveys,
        targetLabel: survey.title,
      ),
    );
    return result;
  }

  String buildResponsesCsv({
    required Survey survey,
    required List<SurveyQuestion> questions,
    required List<SurveyParticipant> participants,
  }) {
    return SurveySubmittedResponsesExport.buildCsv(
      survey: survey,
      questions: questions,
      participants: participants,
    );
  }

  /// Records that an admin exported survey data (CSV/Excel/PDF). No file contents.
  Future<void> logSurveyExport({
    required String surveyId,
    required String surveyTitle,
    required String format,
    int? rowCount,
  }) {
    return _audit.logAction(
      action: AuditActions.exportSurvey,
      resource: 'Survey',
      resourceId: surveyId,
      description: 'Exported survey ($format): $surveyTitle',
      changes: {
        'format': format,
        if (rowCount != null) 'rowCount': rowCount,
      },
      userRole: 'admin',
      module: AuditModules.surveys,
      category: AuditCategories.security,
      targetLabel: surveyTitle,
    );
  }

  /// Detailed per-survey export:
  /// - respondent roster
  /// - per-question tally/count summaries
  /// - per-question raw responses by respondent
  String buildDetailedSurveyExportCsv({
    required Survey survey,
    required List<SurveyQuestion> questions,
    required List<SurveyParticipant> participants,
  }) {
    final submitted = participants
        .where((p) => !p.isPending && p.response != null)
        .toList(growable: false);
    final respondentById = {for (final p in submitted) p.assignment.userId: p};
    final buffer = StringBuffer();

    buffer.writeln('Survey,${_csvEscape(survey.title)}');
    buffer.writeln('Description,${_csvEscape(survey.description)}');
    buffer.writeln('Assigned,${participants.length}');
    buffer.writeln('Submitted,${submitted.length}');
    buffer.writeln('');

    buffer.writeln('Respondents');
    buffer.writeln('Name,Email,Program,Batch,Submitted At');
    for (final p in submitted) {
      final r = p.response!;
      buffer.writeln(
        [
          _csvEscape(p.displayName),
          _csvEscape(p.email),
          _csvEscape(p.program),
          _csvEscape(p.batchYear),
          _csvEscape(r.submittedAt?.toIso8601String() ?? ''),
        ].join(','),
      );
    }
    buffer.writeln('');

    for (final q in questions) {
      buffer.writeln('Question,${_csvEscape(q.prompt)}');
      buffer.writeln('Type,${q.type.name}');

      final responses = <(SurveyParticipant, dynamic)>[];
      for (final p in submitted) {
        final r = p.response!;
        if (!r.answers.containsKey(q.id)) continue;
        responses.add((p, r.answers[q.id]));
      }

      switch (q.type) {
        case SurveyQuestionType.singleChoice:
        case SurveyQuestionType.multipleChoice:
        case SurveyQuestionType.scale:
          final tally = <String, int>{};
          for (final (_, value) in responses) {
            if (value is List) {
              for (final v in value) {
                final k = '${v ?? ''}'.trim();
                if (k.isEmpty) continue;
                tally[k] = (tally[k] ?? 0) + 1;
              }
            } else {
              final k = '${value ?? ''}'.trim();
              if (k.isEmpty) continue;
              tally[k] = (tally[k] ?? 0) + 1;
            }
          }
          buffer.writeln('Tally Option,Count');
          final orderedKeys = tally.keys.toList()
            ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
          for (final key in orderedKeys) {
            buffer.writeln('${_csvEscape(key)},${tally[key]}');
          }
          if (tally.isEmpty) {
            buffer.writeln('No response,0');
          }
          break;
        case SurveyQuestionType.text:
        case SurveyQuestionType.longText:
        case SurveyQuestionType.date:
          buffer.writeln('Response Count,${responses.length}');
          break;
      }

      buffer.writeln('Respondent,Response');
      for (final (participant, value) in responses) {
        String responseValue;
        if (value is List) {
          responseValue = value.map((e) => '$e').join(' | ');
        } else {
          responseValue = '${value ?? ''}';
        }
        buffer.writeln(
          '${_csvEscape(participant.displayName)},${_csvEscape(responseValue)}',
        );
      }

      // Include explicit missing responders for auditing completion.
      final answeredIds = responses.map((e) => e.$1.assignment.userId).toSet();
      for (final participant in submitted) {
        if (answeredIds.contains(participant.assignment.userId)) continue;
        final p = respondentById[participant.assignment.userId];
        if (p == null) continue;
        buffer.writeln('${_csvEscape(p.displayName)},${_csvEscape('')}');
      }
      buffer.writeln('');
    }

    return buffer.toString();
  }

  Future<Uint8List> buildDetailedSurveySummaryPdfBytes({
    required Survey survey,
    required List<SurveyQuestion> questions,
    required List<SurveyParticipant> participants,
  }) async {
    await AessPdfHeader.ensureLoaded();
    final submitted = participants
        .where((p) => !p.isPending && p.response != null)
        .toList(growable: false);

    final doc = pw.Document();

    final byQuestion = <String, List<(SurveyParticipant, dynamic)>>{};
    for (final q in questions) {
      byQuestion[q.id] = <(SurveyParticipant, dynamic)>[];
    }
    for (final p in submitted) {
      final answers = p.response!.answers;
      for (final q in questions) {
        if (!answers.containsKey(q.id)) continue;
        byQuestion[q.id]!.add((p, answers[q.id]));
      }
    }

    final stamp = DateFormat.yMMMMEEEEd().add_jm().format(DateTime.now());
    final hasPersonal = submitted.isNotEmpty;

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: AessPdfTheme.pageMargin,
        header: (ctx) => AessPdfHeader.build(
          title: survey.title,
          subtitle: survey.description.trim().isNotEmpty
              ? survey.description.trim()
              : 'Detailed Survey Response Summary',
          generationDate: stamp,
          classification: hasPersonal ? 'CONFIDENTIAL' : 'OFFICIAL REPORT',
        ),
        footer: (ctx) => AessPdfFooter.build(
          ctx,
          containsPersonalData: hasPersonal,
        ),
        build: (context) => [
          AessPdfTable.sectionHeading('1. Participation Overview'),
          AessPdfKpiGrid.build(
            items: [
              AessKpiItem(label: 'Assigned', value: '${participants.length}'),
              AessKpiItem(
                label: 'Submitted',
                value: '${submitted.length}',
                isHighlight: true,
              ),
              AessKpiItem(
                label: 'Completion',
                value:
                    '${participants.isEmpty ? 0 : ((submitted.length / participants.length) * 100).toStringAsFixed(0)}%',
                isHighlight: true,
              ),
            ],
            columns: 3,
          ),
          pw.SizedBox(height: 14),
          if (submitted.isNotEmpty) ...[
            AessPdfTable.sectionHeading(
              '2. Submitted Respondents',
              countBadge: '${submitted.length} submitted',
            ),
            AessPdfTable.build(
              headers: const ['Name', 'Program', 'Batch', 'Submitted At'],
              rows: [
                for (final p in submitted)
                  [
                    p.displayName,
                    p.program,
                    p.batchYear,
                    (p.response!.submittedAt ?? p.response!.updatedAt)
                        .toIso8601String()
                        .split('T')
                        .first,
                  ],
              ],
              columnWidths: const {
                0: pw.FlexColumnWidth(2.5),
                1: pw.FlexColumnWidth(2.0),
                2: pw.FixedColumnWidth(48),
                3: pw.FixedColumnWidth(85),
              },
            ),
            pw.SizedBox(height: 14),
          ],
          AessPdfTable.sectionHeading('3. Question Responses'),
          ...questions.expand((q) {
            final answers =
                byQuestion[q.id] ?? const <(SurveyParticipant, dynamic)>[];
            final tally = <String, int>{};
            for (final (_, v) in answers) {
              if (v is List) {
                for (final item in v) {
                  final k = '$item'.trim();
                  if (k.isEmpty) continue;
                  tally[k] = (tally[k] ?? 0) + 1;
                }
              } else {
                final k = '$v'.trim();
                if (k.isEmpty) continue;
                tally[k] = (tally[k] ?? 0) + 1;
              }
            }
            final maxTally = tally.values.isEmpty
                ? 1
                : tally.values.reduce((a, b) => a > b ? a : b);
            final tallyRows = tally.entries.toList()
              ..sort((a, b) => b.value.compareTo(a.value));

            return <pw.Widget>[
              pw.Container(
                margin: const pw.EdgeInsets.only(top: 8, bottom: 6),
                child: pw.Text(
                  PdfSafeText.sanitize(
                    'Q${q.order + 1}. ${q.prompt} (${q.type.name})',
                  ),
                  style: pw.TextStyle(
                    fontSize: 11,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
              if (q.type == SurveyQuestionType.singleChoice ||
                  q.type == SurveyQuestionType.multipleChoice ||
                  q.type == SurveyQuestionType.scale)
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: tallyRows.isEmpty
                      ? [
                          pw.Text(
                            'No responses',
                            style: const pw.TextStyle(fontSize: 9),
                          ),
                        ]
                      : tallyRows.map((entry) {
                          final ratio = entry.value / maxTally;
                          return pw.Padding(
                            padding: const pw.EdgeInsets.only(bottom: 4),
                            child: pw.Row(
                              children: [
                                pw.SizedBox(
                                  width: 140,
                                  child: pw.Text(
                                    PdfSafeText.sanitize(entry.key),
                                    style: const pw.TextStyle(fontSize: 9),
                                  ),
                                ),
                                pw.Container(
                                  width: 170 * ratio,
                                  height: 8,
                                  decoration: const pw.BoxDecoration(
                                    color: PdfColors.blue400,
                                  ),
                                ),
                                pw.SizedBox(width: 6),
                                pw.Text(
                                  '${entry.value}',
                                  style: const pw.TextStyle(fontSize: 9),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                )
              else
                pw.Text(
                  'Responses: ${answers.length}',
                  style: const pw.TextStyle(fontSize: 9),
                ),
              pw.SizedBox(height: 4),
              AessPdfTable.build(
                headers: const ['Respondent', 'Response'],
                rows: [
                  for (final entry in answers)
                    [
                      entry.$1.displayName,
                      entry.$2 is List
                          ? (entry.$2 as List).map((e) => '$e').join(' | ')
                          : '${entry.$2}',
                    ],
                ],
                columnWidths: const {
                  0: pw.FlexColumnWidth(2.0),
                  1: pw.FlexColumnWidth(4.5),
                },
              ),
            ];
          }),
        ],
      ),
    );

    return doc.save();
  }

  Future<void> _upsertSurveyToSupabase(Survey survey) async {
    final createdBySupabaseId =
        _bridge.currentSupabaseUserId ??
        await _bridge.resolveSupabaseUserId(survey.createdBy);
    if (createdBySupabaseId == null) {
      throw Exception('Unable to resolve survey creator.');
    }

    try {
      final existing = await _supabase
          .from('surveys')
          .select('data')
          .eq('id', survey.id)
          .maybeSingle();
      final existingData = Map<String, dynamic>.from(
        existing?['data'] as Map? ?? {},
      );
      final row = survey.toSupabaseRow(
        createdBySupabaseId: createdBySupabaseId,
        templateSupabaseId: survey.templateId,
      );
      final newData = Map<String, dynamic>.from(row['data'] as Map? ?? {});
      // Preserve keys like adminLastSeen* while overlaying kind / visibility_rules.
      row['data'] = {...existingData, ...newData};
      if (existing != null) {
        // Counts are maintained by publish and the auto-assign trigger; an
        // editor holding a stale copy must not overwrite them.
        row.remove('assignment_count');
        row.remove('response_count');
      }
      await _supabase.from('surveys').upsert(row, onConflict: 'id');
    } catch (e) {
      throw Exception('Error saving survey: $e');
    }
  }

  Future<void> _upsertQuestionsToSupabase(
    String surveyId,
    List<SurveyQuestion> questions,
  ) async {
    if (questions.isEmpty) return;

    try {
      for (final question in questions) {
        await _supabase
            .from('survey_questions')
            .upsert(
              question.toSupabaseRow(surveySupabaseId: surveyId),
              onConflict: 'id',
            );
      }
    } catch (e) {
      throw Exception('Error saving survey question: $e');
    }
  }

  Future<String?> _resolveTargetSupabaseUserId(String userId) {
    if (userId.isEmpty) return Future.value(null);
    return _bridge.resolveSupabaseUserId(userId);
  }

  Future<List<Survey>> _fetchAllSurveysFromSupabase() async {
    try {
      final rows = await _supabase
          .from('surveys')
          .select()
          .order('created_at', ascending: false);
      return rows.map(Survey.fromSupabaseRow).toList();
    } catch (_) {
      return [];
    }
  }

  static String _csvEscape(String value) => CsvSafe.cell(value);
}
