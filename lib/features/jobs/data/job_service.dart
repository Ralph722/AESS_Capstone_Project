import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:alumni_system/core/services/app_session.dart';
import 'package:alumni_system/core/services/audit_events.dart';
import 'package:alumni_system/core/services/audit_service.dart';
import 'package:alumni_system/core/utils/local_id.dart';
import 'package:alumni_system/features/jobs/application/job_expiration.dart';
import 'package:alumni_system/features/jobs/models/job_posting_model.dart';

/// Job postings data access — Supabase only.
class JobService {
  JobService({SupabaseClient? supabase, AuditService? auditService})
      : _supabase = supabase ?? Supabase.instance.client,
        _audit = auditService ?? AuditService(supabase: supabase);

  final SupabaseClient _supabase;
  final AuditService _audit;

  /// Columns needed by [JobPosting.fromSupabaseRow].
  static const jobSelectColumns =
      'id, title, company, location, description, status, data, views, updated_at';

  /// Session-scoped view debounce (prevents rapid duplicate increments).
  static final Set<String> _viewedThisSession = <String>{};

  /// Avoid re-running expire on every admin refresh.
  static DateTime? _lastExpireRun;
  static const _expireCooldown = Duration(minutes: 5);

  Future<void> addJobPosting(JobPosting job) async {
    try {
      await _supabase.from('jobs').upsert(job.toSupabaseRow(), onConflict: 'id');
      unawaited(
        _audit.logAction(
          action: AuditActions.createJob,
          resource: 'Job',
          resourceId: job.id,
          description: 'Created job: ${job.jobTitle}',
          userRole: 'admin',
          module: AuditModules.jobs,
          targetLabel: job.jobTitle,
        ),
      );
    } catch (e) {
      throw Exception('Error adding job posting: $e');
    }
  }

  /// Active jobs for alumni — read-only. Deadline filtering is client-side;
  /// server expiry runs via [expirePastDeadlineJobs] (admin / cron RPC).
  Future<List<JobPosting>> getActiveJobs() async {
    final jobs = await _getJobsFromSupabase(status: 'active');
    final visible = jobs.where((j) => j.isActiveForAlumni).toList()
      ..sort((a, b) => b.postedDate.compareTo(a.postedDate));
    return visible;
  }

  Future<List<JobPosting>> getAllJobs({bool expireFirst = true}) async {
    if (expireFirst) await expirePastDeadlineJobs();
    final jobs = await _getJobsFromSupabase();
    jobs.sort((a, b) => b.postedDate.compareTo(a.postedDate));
    return jobs;
  }

  Future<List<JobPosting>> getJobsByStatus(String status) async {
    await expirePastDeadlineJobs();
    final jobs = await _getJobsFromSupabase(status: status);
    jobs.sort((a, b) => b.postedDate.compareTo(a.postedDate));
    return jobs;
  }

  Future<JobPosting?> getJobPosting(String jobId) async {
    try {
      final row = await _supabase
          .from('jobs')
          .select(jobSelectColumns)
          .eq('id', jobId)
          .maybeSingle();
      if (row == null) return null;
      return JobPosting.fromSupabaseRow(row);
    } catch (e) {
      throw Exception('Error fetching job posting: $e');
    }
  }

  Future<void> updateJobPosting(JobPosting job) async {
    try {
      await _supabase.from('jobs').upsert(job.toSupabaseRow(), onConflict: 'id');
      unawaited(
        _audit.logAction(
          action: AuditActions.updateJob,
          resource: 'Job',
          resourceId: job.id,
          description: 'Updated job: ${job.jobTitle} (${job.status})',
          changes: {'status': job.status},
          userRole: 'admin',
          module: AuditModules.jobs,
          targetLabel: job.jobTitle,
        ),
      );
    } catch (e) {
      throw Exception('Error updating job posting: $e');
    }
  }

  Future<void> deleteJobPosting(String jobId) async {
    try {
      await _supabase.from('jobs').delete().eq('id', jobId);
      unawaited(
        _audit.logAction(
          action: AuditActions.deleteJob,
          resource: 'Job',
          resourceId: jobId,
          description: 'Deleted job posting',
          userRole: 'admin',
          module: AuditModules.jobs,
          category: AuditCategories.security,
        ),
      );
    } catch (e) {
      throw Exception('Error deleting job posting: $e');
    }
  }

  /// Soft-archive. Archive is a history bin — reuse via [duplicateJob].
  Future<void> archiveJob(String jobId) async {
    final job = await getJobPosting(jobId);
    if (job == null) throw Exception('Job not found');
    if (job.status == 'archived') return;
    if (job.status == 'draft') {
      throw Exception('Draft jobs cannot be archived. Delete or post them first.');
    }
    final archived = job.copyWith(status: 'archived', isActive: false);
    await _supabase.from('jobs').upsert(archived.toSupabaseRow(), onConflict: 'id');
    unawaited(
      _audit.logAction(
        action: AuditActions.archiveJob,
        resource: 'Job',
        resourceId: jobId,
        description: 'Archived job: ${job.jobTitle}',
        userRole: 'admin',
        module: AuditModules.jobs,
        targetLabel: job.jobTitle,
      ),
    );
  }

  /// Posts a draft job so alumni can see it.
  Future<void> publishJob(String jobId) async {
    final job = await getJobPosting(jobId);
    if (job == null) throw Exception('Job not found');
    if (job.status != 'draft') {
      throw Exception('Only draft jobs can be posted');
    }
    final posted = job.copyWith(status: 'active', isActive: true);
    await _supabase.from('jobs').upsert(posted.toSupabaseRow(), onConflict: 'id');
    unawaited(
      _audit.logAction(
        action: AuditActions.publishJob,
        resource: 'Job',
        resourceId: jobId,
        description: 'Posted job: ${job.jobTitle}',
        userRole: 'admin',
        module: AuditModules.jobs,
        targetLabel: job.jobTitle,
      ),
    );
  }

  /// Clones a job as a new draft (template only — no interest/favorite counts).
  Future<String> duplicateJob(String sourceId) async {
    final source = await getJobPosting(sourceId);
    if (source == null) throw Exception('Job not found');
    final userId = AppSession.userId ?? source.adminId;
    final baseTitle = source.jobTitle.trim().isEmpty
        ? 'Untitled job'
        : source.jobTitle.trim();
    final copy = JobPosting(
      id: LocalId.generate(),
      companyName: source.companyName,
      companyLogo: source.companyLogo,
      coverImage: source.coverImage,
      jobTitle: baseTitle.endsWith('(Copy)') ? baseTitle : '$baseTitle (Copy)',
      jobType: source.jobType,
      location: source.location,
      salaryRange: source.salaryRange,
      description: source.description,
      requirements: List<String>.from(source.requirements),
      benefits: List<String>.from(source.benefits),
      postedDate: DateTime.now(),
      applicationDeadline: source.applicationDeadline,
      contactEmail: source.contactEmail,
      applicationMethod: source.applicationMethod,
      isActive: false,
      views: 0,
      applications: 0,
      adminId: userId,
      isRemote: source.isRemote,
      experienceLevel: source.experienceLevel,
      status: 'draft',
      category: source.category,
      targetPrograms: List<String>.from(source.targetPrograms),
      applicationUrl: source.applicationUrl,
    );
    try {
      await _supabase.from('jobs').upsert(copy.toSupabaseRow(), onConflict: 'id');
      unawaited(
        _audit.logAction(
          action: AuditActions.duplicateJob,
          resource: 'Job',
          resourceId: copy.id,
          description: 'Duplicated job as draft: ${copy.jobTitle}',
          changes: {'sourceId': sourceId},
          userRole: 'admin',
          module: AuditModules.jobs,
          targetLabel: copy.jobTitle,
        ),
      );
    } catch (e) {
      throw Exception('Error duplicating job: $e');
    }
    return copy.id;
  }

  Future<int> getTotalJobsCount() async {
    try {
      return await _supabase.from('jobs').count(CountOption.exact);
    } catch (e) {
      throw Exception('Error fetching jobs count: $e');
    }
  }

  Future<int> getActiveJobsCount() async {
    try {
      await expirePastDeadlineJobs();
      return await _supabase
          .from('jobs')
          .count(CountOption.exact)
          .eq('status', 'active');
    } catch (e) {
      throw Exception('Error fetching active jobs count: $e');
    }
  }

  /// Archives past-deadline active jobs (admin / maintenance).
  /// Prefers the server RPC; falls back to a client scan if the RPC is missing.
  Future<int> expirePastDeadlineJobs({bool force = false}) async {
    final now = DateTime.now();
    if (!force &&
        _lastExpireRun != null &&
        now.difference(_lastExpireRun!) < _expireCooldown) {
      return 0;
    }
    _lastExpireRun = now;

    try {
      final result = await _supabase.rpc('expire_past_deadline_jobs');
      if (result is int) return result;
      if (result is num) return result.toInt();
      return 0;
    } catch (_) {
      return _expirePastDeadlineJobsClientSide();
    }
  }

  Future<int> _expirePastDeadlineJobsClientSide() async {
    try {
      final rows = await _supabase
          .from('jobs')
          .select('id, status, data')
          .eq('status', 'active');
      final jobs = rows.map(JobPosting.fromSupabaseRow).toList();
      final toArchive = JobExpiration.jobsNeedingExpire(jobs);
      for (final job in toArchive) {
        final archived = job.copyWith(status: 'archived', isActive: false);
        await _supabase
            .from('jobs')
            .upsert(archived.toSupabaseRow(), onConflict: 'id');
      }
      return toArchive.length;
    } catch (_) {
      return 0;
    }
  }

  /// Records a unique alumni view (server: once per user; admins ignored).
  /// Session set avoids repeat RPCs in the same app session.
  Future<void> incrementViewCount(String jobId) async {
    if (jobId.isEmpty || _viewedThisSession.contains(jobId)) return;
    _viewedThisSession.add(jobId);
    try {
      await _supabase.rpc('increment_job_views', params: {'p_job_id': jobId});
    } catch (_) {
      _viewedThisSession.remove(jobId);
    }
  }

  Future<void> incrementApplicationCount(String jobId) async {
    final job = await getJobPosting(jobId);
    if (job == null) return;
    try {
      await _supabase.from('jobs').update({
        'data': {
          ...job.toSupabaseRow()['data'] as Map<String, dynamic>,
          'applications': job.applications + 1,
        },
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', jobId);
    } catch (e) {
      throw Exception('Error incrementing application count: $e');
    }
  }

  /// Favorite counts keyed by job id (admin cards).
  Future<Map<String, int>> countFavoritesByJobIds(Iterable<String> jobIds) async {
    final ids = jobIds.where((id) => id.isNotEmpty).toList();
    if (ids.isEmpty) return {};
    try {
      final rows = await _supabase
          .from('favorite_jobs')
          .select('job_id')
          .inFilter('job_id', ids);
      final counts = <String, int>{};
      for (final row in rows) {
        final id = row['job_id']?.toString() ?? '';
        if (id.isEmpty) continue;
        counts[id] = (counts[id] ?? 0) + 1;
      }
      return counts;
    } catch (_) {
      return {};
    }
  }

  Future<List<JobPosting>> _getJobsFromSupabase({String? status}) async {
    try {
      var query = _supabase.from('jobs').select(jobSelectColumns);
      if (status != null) {
        query = query.eq('status', status);
      }
      final rows = await query;
      return rows.map(JobPosting.fromSupabaseRow).toList();
    } catch (e) {
      throw Exception('Error fetching job postings: $e');
    }
  }
}
