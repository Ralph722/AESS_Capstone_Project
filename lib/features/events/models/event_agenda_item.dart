class EventAgendaItem {
  const EventAgendaItem({
    required this.time,
    required this.title,
    this.endTime = '',
  });

  /// Start time (HH:mm or localized AM/PM).
  final String time;

  /// Optional end time for a range; empty when unset.
  final String endTime;

  final String title;

  bool get hasEnd => endTime.trim().isNotEmpty;

  String get timeLabel {
    final start = time.trim();
    final end = endTime.trim();
    if (start.isEmpty) return end;
    if (end.isEmpty) return start;
    return '$start – $end';
  }

  factory EventAgendaItem.fromJson(Map<String, dynamic> json) {
    return EventAgendaItem(
      time: (json['time'] as String?)?.trim() ?? '',
      endTime: (json['endTime'] as String?)?.trim() ??
          (json['end_time'] as String?)?.trim() ??
          '',
      title: (json['title'] as String?)?.trim() ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    final out = <String, dynamic>{
      'time': time.trim(),
      'title': title.trim(),
    };
    final end = endTime.trim();
    if (end.isNotEmpty) out['endTime'] = end;
    return out;
  }

  static List<EventAgendaItem> listFromJson(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => EventAgendaItem.fromJson(Map<String, dynamic>.from(e)))
        .where((e) => e.title.isNotEmpty)
        .toList();
  }
}
