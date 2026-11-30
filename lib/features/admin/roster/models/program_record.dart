/// A university degree/program row from `public.programs`.
class ProgramRecord {
  const ProgramRecord({
    required this.code,
    required this.name,
    required this.active,
    required this.sortOrder,
  });

  final String code;
  final String name;
  final bool active;
  final int sortOrder;

  factory ProgramRecord.fromRow(Map<String, dynamic> row) {
    return ProgramRecord(
      code: (row['code'] as String? ?? '').trim(),
      name: (row['name'] as String? ?? '').trim(),
      active: row['active'] as bool? ?? true,
      sortOrder: (row['sort_order'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toInsertRow() => {
        'code': code,
        'name': name,
        'active': active,
        'sort_order': sortOrder,
      };

  ProgramRecord copyWith({
    String? code,
    String? name,
    bool? active,
    int? sortOrder,
  }) {
    return ProgramRecord(
      code: code ?? this.code,
      name: name ?? this.name,
      active: active ?? this.active,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }
}
