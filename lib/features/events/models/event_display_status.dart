import 'package:flutter/material.dart';
import 'package:alumni_system/features/events/models/event_model.dart';

/// Derived presentation status for event badges.
enum EventDisplayStatus {
  draft,
  upcoming,
  today,
  ongoing,
  finished,
  cancelled,
  archived,
}

extension EventDisplayStatusX on EventDisplayStatus {
  String get label => switch (this) {
    EventDisplayStatus.draft => 'Draft',
    EventDisplayStatus.upcoming => 'Upcoming',
    EventDisplayStatus.today => 'Today',
    EventDisplayStatus.ongoing => 'Ongoing',
    EventDisplayStatus.finished => 'Finished',
    EventDisplayStatus.cancelled => 'Cancelled',
    EventDisplayStatus.archived => 'Archived',
  };

  Color get color => switch (this) {
    EventDisplayStatus.draft => const Color(0xFFD97706),
    EventDisplayStatus.upcoming => const Color(0xFF2563EB),
    EventDisplayStatus.today => const Color(0xFFD97706),
    EventDisplayStatus.ongoing => const Color(0xFF059669),
    EventDisplayStatus.finished => const Color(0xFF64748B),
    EventDisplayStatus.cancelled => const Color(0xFFDC2626),
    EventDisplayStatus.archived => const Color(0xFF94A3B8),
  };

  Color get background => color.withValues(alpha: 0.12);
}

EventDisplayStatus deriveEventDisplayStatus(
  AlumniEvent event, {
  DateTime? now,
}) {
  if (event.cancelled) return EventDisplayStatus.cancelled;
  if (event.status == 'Archived') return EventDisplayStatus.archived;
  if (event.status == 'Draft') return EventDisplayStatus.draft;

  final clock = now ?? DateTime.now();
  final day = DateTime(clock.year, clock.month, clock.day);
  final eventDay = DateTime(event.date.year, event.date.month, event.date.day);

  if (eventDay.isBefore(day)) return EventDisplayStatus.finished;
  if (eventDay.isAfter(day)) return EventDisplayStatus.upcoming;

  // Same calendar day — check time window when possible.
  final start = _parseHm(event.startTime, eventDay);
  final end = _parseHm(event.endTime, eventDay);
  if (start != null && end != null) {
    if (clock.isBefore(start)) return EventDisplayStatus.today;
    if (clock.isAfter(end)) return EventDisplayStatus.finished;
    return EventDisplayStatus.ongoing;
  }
  return EventDisplayStatus.today;
}

DateTime? _parseHm(String raw, DateTime day) {
  final text = raw.trim();
  if (text.isEmpty) return null;

  final hm24 = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(text);
  if (hm24 != null) {
    final h = int.tryParse(hm24.group(1)!);
    final m = int.tryParse(hm24.group(2)!);
    if (h == null || m == null || h > 23 || m > 59) return null;
    return DateTime(day.year, day.month, day.day, h, m);
  }

  final ampm = RegExp(
    r'^(\d{1,2}):(\d{2})\s*([AaPp])\.?[Mm]\.?$',
  ).firstMatch(text);
  if (ampm != null) {
    var h = int.tryParse(ampm.group(1)!);
    final m = int.tryParse(ampm.group(2)!);
    if (h == null || m == null || h < 1 || h > 12 || m > 59) return null;
    final isPm = ampm.group(3)!.toUpperCase() == 'P';
    if (h == 12) {
      h = isPm ? 12 : 0;
    } else if (isPm) {
      h += 12;
    }
    return DateTime(day.year, day.month, day.day, h, m);
  }

  return null;
}

/// True when an Active event's schedule is already over.
bool isEventFinished(AlumniEvent event, {DateTime? now}) =>
    deriveEventDisplayStatus(event, now: now) == EventDisplayStatus.finished;
