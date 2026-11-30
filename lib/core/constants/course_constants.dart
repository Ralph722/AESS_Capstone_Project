import 'package:alumni_system/features/admin/roster/models/program_record.dart';

/// Roster / registration program helpers.
///
/// Active codes come from the live [ProgramCatalog] when bound; otherwise the
/// seeded USTP Oroquieta defaults are used (tests / offline before first load).
class CourseConstants {
  CourseConstants._();

  static const List<String> _seedCourses = [
    'BSIT',
    'BFPT',
    'BTLED-IA',
    'BTLED-ICT',
    'BTLED-HE',
  ];

  /// Full program titles (and light variants) → canonical code.
  /// Keys are produced by [aliasKey] (uppercase, punctuation stripped,
  /// spaces collapsed). Used as fallback alongside live catalog names.
  static const Map<String, String> _seedFullNameAliases = {
    // BSIT
    'BACHELOR OF SCIENCE IN INFORMATION TECHNOLOGY': 'BSIT',
    'BS INFORMATION TECHNOLOGY': 'BSIT',
    'BACHELOR OF SCIENCE IN IT': 'BSIT',
    // BFPT (official campus wording)
    'BACHELOR IN FOOD PROCESSING AND TECHNOLOGY': 'BFPT',
    'BACHELOR OF FOOD PROCESSING AND TECHNOLOGY': 'BFPT',
    // BTLED majors
    'BACHELOR OF TECHNOLOGY AND LIVELIHOOD EDUCATION MAJOR IN INDUSTRIAL ARTS':
        'BTLED-IA',
    'BACHELOR OF TECHNOLOGY AND LIVELIHOOD EDUCATION MAJOR IN INFORMATION AND COMMUNICATION TECHNOLOGY':
        'BTLED-ICT',
    'BACHELOR OF TECHNOLOGY AND LIVELIHOOD EDUCATION MAJOR IN HOME ECONOMICS':
        'BTLED-HE',
    'BTLED MAJOR IN INDUSTRIAL ARTS': 'BTLED-IA',
    'BTLED MAJOR IN INFORMATION AND COMMUNICATION TECHNOLOGY': 'BTLED-ICT',
    'BTLED MAJOR IN HOME ECONOMICS': 'BTLED-HE',
  };

  static List<ProgramRecord>? _catalog;

  /// Bind the live `programs` table rows (active + inactive).
  static void bindCatalog(List<ProgramRecord> programs) {
    _catalog = List.unmodifiable(programs);
  }

  /// Clear live catalog (tests / logout). Falls back to seed codes.
  static void clearCatalog() {
    _catalog = null;
  }

  /// Whether a live catalog is bound (may be empty).
  static bool get hasCatalog => _catalog != null;

  /// Active program codes for pickers (seed fallback when unbound).
  static List<String> get courses {
    final catalog = _catalog;
    if (catalog != null) {
      return catalog
          .where((p) => p.active)
          .map((p) => p.code)
          .toList(growable: false);
    }
    return List<String>.unmodifiable(_seedCourses);
  }

  /// All known codes including inactive (for normalize / display).
  static List<String> get allKnownCodes {
    final catalog = _catalog;
    if (catalog != null) {
      return catalog.map((p) => p.code).toList(growable: false);
    }
    return List<String>.unmodifiable(_seedCourses);
  }

  /// Collapse punctuation/dashes and whitespace so import cells with
  /// inconsistent spacing or "Major in" capitalization still match.
  static String aliasKey(String raw) {
    final upper = raw.toUpperCase();
    final buf = StringBuffer();
    var prevSpace = false;
    for (final unit in upper.runes) {
      final ch = String.fromCharCode(unit);
      final isLetterOrDigit =
          (unit >= 0x41 && unit <= 0x5A) || (unit >= 0x30 && unit <= 0x39);
      if (isLetterOrDigit) {
        buf.write(ch);
        prevSpace = false;
      } else if (!prevSpace && buf.isNotEmpty) {
        buf.write(' ');
        prevSpace = true;
      }
    }
    return buf.toString().trim();
  }

  /// Returns the canonical course code when [raw] is a known code, typo, or
  /// official full program name; otherwise the trimmed input (caller should
  /// check [isValid] for *new* assignments).
  ///
  /// Inactive catalog codes still normalize so historical alumni resolve.
  static String? normalize(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final upper = trimmed.toUpperCase();
    for (final c in allKnownCodes) {
      if (c.toUpperCase() == upper) return c;
    }

    // Legacy / common typos for codes
    switch (upper) {
      case 'BTLED HE':
      case 'BTLED- HE':
        return _resolveKnown('BTLED-HE') ?? 'BTLED-HE';
      case 'BTLED IA':
        return _resolveKnown('BTLED-IA') ?? 'BTLED-IA';
      case 'BTLED ICT':
        return _resolveKnown('BTLED-ICT') ?? 'BTLED-ICT';
    }

    final key = aliasKey(trimmed);
    final catalog = _catalog;
    if (catalog != null) {
      for (final p in catalog) {
        if (aliasKey(p.name) == key) return p.code;
      }
    }

    final seedAlias = _seedFullNameAliases[key];
    if (seedAlias != null) return _resolveKnown(seedAlias) ?? seedAlias;

    return trimmed;
  }

  static String? _resolveKnown(String code) {
    for (final c in allKnownCodes) {
      if (c.toUpperCase() == code.toUpperCase()) return c;
    }
    return null;
  }

  /// True when [course] is an **active** picker code.
  static bool isValid(String? course) =>
      course != null && courses.contains(course);
}
