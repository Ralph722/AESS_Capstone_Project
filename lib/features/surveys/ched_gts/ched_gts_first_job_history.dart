import 'package:alumni_system/features/surveys/ched_gts/ched_gts_schema.dart';
import 'package:alumni_system/features/surveys/ched_gts/ched_gts_visibility.dart';

/// Prior-wave first-job answers reused when a returning alumnus answers Q22.
class ChedGtsFirstJobHistory {
  const ChedGtsFirstJobHistory({
    required this.priorAnswers,
    this.sourceTitle,
    this.sourceSubmittedAt,
  });

  final Map<String, dynamic> priorAnswers;
  final String? sourceTitle;
  final DateTime? sourceSubmittedAt;

  static const firstJobCol = '30.1. First Job';
  static const currentJobCol = '30.2. Current or Present Job';

  /// Stable first-job item ids (Q30 handled as a matrix column separately).
  static const stableItemIds = <String>{
    'ched_24a',
    'ched_24b',
    'ched_24b_other',
    'ched_28',
    'ched_28_other',
    'ched_29',
    'ched_29_other',
    'ched_31',
    'ched_32',
    'ched_33',
    'ched_33_other',
  };

  static const _usableMarkers = <String>{
    'ched_27',
    'ched_28',
    'ched_29',
    'ched_30',
    'ched_31',
    'ched_32',
  };

  factory ChedGtsFirstJobHistory.fromPriorAnswers(
    Map<String, dynamic>? answers, {
    String? sourceTitle,
    DateTime? sourceSubmittedAt,
  }) {
    return ChedGtsFirstJobHistory(
      priorAnswers: answers == null
          ? const {}
          : Map<String, dynamic>.from(answers),
      sourceTitle: sourceTitle,
      sourceSubmittedAt: sourceSubmittedAt,
    );
  }

  bool get isUsable {
    if (!_hasValue(priorAnswers['ched_22'])) return false;
    return _usableMarkers.any((id) => _hasValue(priorAnswers[id]));
  }

  String? get priorQ22 => _str(priorAnswers['ched_22']);

  String get sourceLabel {
    final title = sourceTitle?.trim();
    if (title != null && title.isNotEmpty) return title;
    final at = sourceSubmittedAt;
    if (at != null) {
      final y = at.year.toString().padLeft(4, '0');
      final m = at.month.toString().padLeft(2, '0');
      final d = at.day.toString().padLeft(2, '0');
      return '$y-$m-$d';
    }
    return 'your previous tracer';
  }

  /// Applies historical first-job values for the current Q22 answer.
  ///
  /// Returns `null` when history should not lock (no usable bundle, empty
  /// Q22, or prior No → current Yes edge case).
  ChedGtsFirstJobApplyResult? apply({
    required String? currentQ22,
    required Map<String, dynamic> currentAnswers,
  }) {
    final q22 = _str(currentQ22);
    if (q22 == null || !isUsable) return null;

    // Rare: prior said not first job, current says first job — do not lock.
    if (priorQ22 == ChedGtsBuiltin.no && q22 == ChedGtsBuiltin.yes) {
      return null;
    }

    final merged = Map<String, dynamic>.from(currentAnswers)..['ched_22'] = q22;
    final locked = <String>{};
    final lockedMatrixColumns = <String, Set<String>>{};

    dynamic copyValue(dynamic value) {
      if (value is Map) return Map<String, dynamic>.from(value);
      if (value is List) return List<dynamic>.from(value);
      return value;
    }

    void takePrior(String id, {bool onlyIfEmpty = false}) {
      final value = priorAnswers[id];
      if (!_hasValue(value)) return;
      if (onlyIfEmpty && _hasValue(merged[id])) return;
      merged[id] = copyValue(value);
    }

    // Seed stable + path fields before visibility (so Q32 unlocks Q33).
    for (final id in stableItemIds) {
      takePrior(id);
    }
    takePrior('ched_32'); // already in stable; harmless
    if (q22 == ChedGtsBuiltin.yes) {
      takePrior('ched_23', onlyIfEmpty: true);
      takePrior('ched_23_other', onlyIfEmpty: true);
      takePrior('ched_27', onlyIfEmpty: true);
      takePrior('ched_27_other', onlyIfEmpty: true);
    } else {
      takePrior('ched_27');
      takePrior('ched_27_other');
      takePrior('ched_25');
      takePrior('ched_25_other');
    }

    final visible = ChedGtsVisibility.visibleItemIds(merged);

    void lockIfVisible(String id) {
      if (!visible.contains(id)) {
        merged.remove(id);
        return;
      }
      if (_hasValue(merged[id])) locked.add(id);
    }

    for (final id in stableItemIds) {
      lockIfVisible(id);
    }

    if (q22 == ChedGtsBuiltin.no) {
      lockIfVisible('ched_27');
      lockIfVisible('ched_27_other');
      // Q26 only locks when prior had it (already taken above).
      if (_hasValue(priorAnswers['ched_25'])) {
        lockIfVisible('ched_25');
        lockIfVisible('ched_25_other');
      } else {
        merged.remove('ched_25');
        merged.remove('ched_25_other');
      }
    } else {
      // Yes path: keep Q23/Q27 editable; drop change-reason leftovers.
      merged.remove('ched_25');
      merged.remove('ched_25_other');
      if (!visible.contains('ched_23')) merged.remove('ched_23');
      if (!visible.contains('ched_23_other')) merged.remove('ched_23_other');
      if (!visible.contains('ched_27')) merged.remove('ched_27');
      if (!visible.contains('ched_27_other')) merged.remove('ched_27_other');
    }

    // Q30.1 column lock; preserve any existing Q30.2 in current answers.
    if (visible.contains('ched_30') && _hasValue(priorAnswers['ched_30'])) {
      final priorMatrix = priorAnswers['ched_30'];
      if (priorMatrix is Map) {
        final next = <String, dynamic>{};
        final currentMatrix = currentAnswers['ched_30'];
        final currentMap = currentMatrix is Map
            ? Map<String, dynamic>.from(currentMatrix)
            : <String, dynamic>{};

        for (final row in ChedGtsBuiltin.byId('ched_30')!.matrixRows) {
          final priorRow = priorMatrix[row];
          final currentRow = currentMap[row];
          final priorRowMap = priorRow is Map
              ? Map<String, dynamic>.from(priorRow)
              : <String, dynamic>{};
          final currentRowMap = currentRow is Map
              ? Map<String, dynamic>.from(currentRow)
              : <String, dynamic>{};

          next[row] = {
            firstJobCol: priorRowMap[firstJobCol] == true,
            currentJobCol: currentRowMap[currentJobCol] == true,
          };
        }

        final hasFirstJob = next.values.any(
          (row) => row is Map && row[firstJobCol] == true,
        );
        if (hasFirstJob) {
          merged['ched_30'] = next;
          lockedMatrixColumns['ched_30'] = {firstJobCol};
        }
      }
    }

    return ChedGtsFirstJobApplyResult(
      answers: merged,
      lockedItemIds: locked,
      lockedMatrixColumns: lockedMatrixColumns,
    );
  }
}

class ChedGtsFirstJobApplyResult {
  const ChedGtsFirstJobApplyResult({
    required this.answers,
    required this.lockedItemIds,
    required this.lockedMatrixColumns,
  });

  final Map<String, dynamic> answers;
  final Set<String> lockedItemIds;
  final Map<String, Set<String>> lockedMatrixColumns;
}

bool _hasValue(dynamic value) {
  if (value == null) return false;
  if (value is String) return value.trim().isNotEmpty;
  if (value is List) return value.isNotEmpty;
  if (value is Map) return value.isNotEmpty;
  return true;
}

String? _str(dynamic v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}
