import 'package:alumni_system/core/constants/audience_targeting.dart';
import 'package:alumni_system/core/constants/event_category_constants.dart';
import 'package:alumni_system/features/events/models/event_agenda_item.dart';

class AlumniEvent {
  final String id;
  final String theme;

  /// Denormalized display label (synced from [targetBatchYears] on save).
  final String batchYear;

  /// Empty = all batches. Real audience filter for alumni visibility.
  final List<String> targetBatchYears;

  final DateTime date;
  final String venue;
  final String status;
  final int comments;
  final String startTime; // Format: HH:mm (e.g., "14:00")
  final String endTime; // Format: HH:mm (e.g., "18:00")
  final String description;
  final DateTime createdAt;
  final String coverImageUrl;
  final String category;
  final int? capacity;
  final DateTime? registrationDeadline;
  final List<EventAgendaItem> agenda;
  final int viewsCount;
  final bool cancelled;
  final double? venueLatitude;
  final double? venueLongitude;

  AlumniEvent({
    required this.id,
    required this.theme,
    required this.batchYear,
    this.targetBatchYears = const [],
    required this.date,
    required this.venue,
    required this.status,
    required this.comments,
    this.startTime = '09:00',
    this.endTime = '17:00',
    this.description = '',
    DateTime? createdAt,
    this.coverImageUrl = '',
    this.category = EventCategoryConstants.other,
    this.capacity,
    this.registrationDeadline,
    this.agenda = const [],
    this.viewsCount = 0,
    this.cancelled = false,
    this.venueLatitude,
    this.venueLongitude,
  }) : createdAt = createdAt ?? DateTime.now();

  bool get hasCoverImage => coverImageUrl.trim().isNotEmpty;

  bool get hasVenuePin =>
      venueLatitude != null &&
      venueLongitude != null &&
      venueLatitude!.isFinite &&
      venueLongitude!.isFinite;

  bool get targetsAllBatches =>
      AudienceTargeting.expandBatchYearTargets(targetBatchYears).isEmpty &&
      (batchYear.trim().isEmpty ||
          batchYear.trim().toLowerCase() == 'all batches');

  /// Chip / detail label for the audience.
  String get audienceLabel {
    final expanded = AudienceTargeting.expandBatchYearTargets(targetBatchYears);
    if (expanded.isEmpty) {
      final legacy = batchYear.trim();
      if (legacy.isEmpty || legacy.toLowerCase() == 'all batches') {
        return 'All batches';
      }
      return 'Batch $legacy';
    }
    // Prefer real YYYY years; fall back to the raw label for legacy junk
    // like "2" that survived in target_batch_years / batch_year.
    final formatted = AudienceTargeting.formatBatchYearsForDisplay(
      expanded.where((y) => RegExp(r'^\d{4}$').hasMatch(y)).toList(),
    );
    if (formatted.isNotEmpty) return 'Batch $formatted';
    final legacy = batchYear.trim();
    if (legacy.isNotEmpty && legacy.toLowerCase() != 'all batches') {
      return 'Batch $legacy';
    }
    if (expanded.length == 1) return 'Batch ${expanded.first}';
    return 'All batches';
  }

  /// Whether an alumnus with [yearDigits] (YYYY) may see this event.
  bool isVisibleToYear(String? yearDigits) {
    final targets = targetBatchYears.isNotEmpty
        ? targetBatchYears
        : _legacyTargetsFromBatchYear(batchYear);
    return AudienceTargeting.matchesBatchYears(
      targetBatchYears: targets,
      yearDigits: yearDigits,
    );
  }

  bool get isRegistrationOpen {
    if (cancelled || status == 'Archived' || status == 'Draft') return false;
    if (registrationDeadline == null) return true;
    return DateTime.now().isBefore(registrationDeadline!);
  }

  int? seatsRemaining(int goingCount) {
    if (capacity == null || capacity! <= 0) return null;
    final left = capacity! - goingCount;
    return left < 0 ? 0 : left;
  }

  bool isFull(int goingCount) {
    final left = seatsRemaining(goingCount);
    return left != null && left <= 0;
  }

  /// Create AlumniEvent from Supabase `events` row.
  factory AlumniEvent.fromSupabaseRow(Map<String, dynamic> row) {
    final batchYear = row['batch_year'] as String? ?? '';
    return AlumniEvent(
      id: row['id']?.toString() ?? '',
      theme: row['theme'] as String? ?? '',
      batchYear: batchYear,
      targetBatchYears: _parseTargetBatchYears(
        row['target_batch_years'],
        batchYear,
      ),
      date: _parseDateTime(row['date']),
      venue: row['venue'] as String? ?? '',
      status: row['status'] as String? ?? 'Active',
      comments: row['comments_count'] as int? ?? 0,
      startTime: row['start_time'] as String? ?? '09:00',
      endTime: row['end_time'] as String? ?? '17:00',
      description: row['description'] as String? ?? '',
      createdAt: _parseDateTime(row['created_at']),
      coverImageUrl: row['cover_image_url'] as String? ?? '',
      category: EventCategoryConstants.normalize(row['category'] as String?),
      capacity: row['capacity'] as int?,
      registrationDeadline: row['registration_deadline'] != null
          ? _parseDateTime(row['registration_deadline'])
          : null,
      agenda: EventAgendaItem.listFromJson(row['agenda']),
      viewsCount: (row['views_count'] as num?)?.toInt() ?? 0,
      cancelled: row['cancelled'] as bool? ?? false,
      venueLatitude: _parseDouble(row['venue_latitude']),
      venueLongitude: _parseDouble(row['venue_longitude']),
    );
  }

  /// Convert AlumniEvent to Supabase row payload.
  Map<String, dynamic> toSupabaseRow() {
    final targets = List<String>.from(targetBatchYears);
    final label = targets.isEmpty
        ? ''
        : AudienceTargeting.formatBatchYearsForDisplay(targets);
    return {
      'id': id,
      'theme': theme,
      'batch_year': label.isEmpty ? batchYear : label,
      'target_batch_years': targets,
      'date': date.toUtc().toIso8601String(),
      'venue': venue,
      'status': status,
      'comments_count': comments,
      'start_time': startTime,
      'end_time': endTime,
      'description': description,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      'cover_image_url': coverImageUrl,
      'category': category,
      'capacity': capacity,
      'registration_deadline': registrationDeadline?.toUtc().toIso8601String(),
      'agenda': agenda.map((e) => e.toJson()).toList(),
      // views_count is server-owned (increment_event_views); omit so upserts
      // cannot reset engagement counters.
      'cancelled': cancelled,
      'venue_latitude': venueLatitude,
      'venue_longitude': venueLongitude,
    };
  }

  static List<String> _parseTargetBatchYears(dynamic raw, String batchYear) {
    if (raw is List) {
      return [
        for (final item in raw)
          if (item != null && item.toString().trim().isNotEmpty)
            item.toString().trim(),
      ];
    }
    return _legacyTargetsFromBatchYear(batchYear);
  }

  static List<String> _legacyTargetsFromBatchYear(String batchYear) {
    final raw = batchYear.trim();
    if (raw.isEmpty || raw.toLowerCase() == 'all batches') return const [];
    try {
      return AudienceTargeting.parseBatchYearInput(raw);
    } on FormatException {
      return [raw];
    }
  }

  static DateTime _parseDateTime(dynamic value) {
    if (value is DateTime) return value.toLocal();
    if (value is String && value.isNotEmpty) {
      return DateTime.parse(value).toLocal();
    }
    return DateTime.now();
  }

  static double? _parseDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    if (value is String && value.trim().isNotEmpty) {
      return double.tryParse(value.trim());
    }
    return null;
  }

  AlumniEvent copyWith({
    String? id,
    String? theme,
    String? batchYear,
    List<String>? targetBatchYears,
    DateTime? date,
    String? venue,
    String? status,
    int? comments,
    String? startTime,
    String? endTime,
    String? description,
    DateTime? createdAt,
    String? coverImageUrl,
    String? category,
    int? capacity,
    bool clearCapacity = false,
    DateTime? registrationDeadline,
    bool clearRegistrationDeadline = false,
    List<EventAgendaItem>? agenda,
    int? viewsCount,
    bool? cancelled,
    double? venueLatitude,
    double? venueLongitude,
    bool clearVenuePin = false,
  }) {
    return AlumniEvent(
      id: id ?? this.id,
      theme: theme ?? this.theme,
      batchYear: batchYear ?? this.batchYear,
      targetBatchYears: targetBatchYears ?? this.targetBatchYears,
      date: date ?? this.date,
      venue: venue ?? this.venue,
      status: status ?? this.status,
      comments: comments ?? this.comments,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      description: description ?? this.description,
      createdAt: createdAt ?? this.createdAt,
      coverImageUrl: coverImageUrl ?? this.coverImageUrl,
      category: category ?? this.category,
      capacity: clearCapacity ? null : (capacity ?? this.capacity),
      registrationDeadline: clearRegistrationDeadline
          ? null
          : (registrationDeadline ?? this.registrationDeadline),
      agenda: agenda ?? this.agenda,
      viewsCount: viewsCount ?? this.viewsCount,
      cancelled: cancelled ?? this.cancelled,
      venueLatitude: clearVenuePin
          ? null
          : (venueLatitude ?? this.venueLatitude),
      venueLongitude: clearVenuePin
          ? null
          : (venueLongitude ?? this.venueLongitude),
    );
  }
}
