import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:alumni_system/core/constants/philippine_location_constants.dart';
import 'package:alumni_system/features/surveys/ched_gts/ched_gts_help_service.dart';
import 'package:alumni_system/features/surveys/ched_gts/ched_gts_help_sheet.dart';
import 'package:alumni_system/features/surveys/ched_gts/ched_gts_prefill.dart';
import 'package:alumni_system/features/surveys/ched_gts/ched_gts_schema.dart';
import 'package:alumni_system/features/surveys/ched_gts/ched_gts_visibility.dart';
import 'package:alumni_system/shared/widgets/onboarding/onboarding_ui.dart';
import 'package:alumni_system/shared/widgets/user/portal_theme.dart';

typedef ChedGtsAnswersChanged = void Function(Map<String, dynamic> answers);

/// How each question card shows its description and notes.
enum ChedGtsNotesStyle {
  /// Inside an "About this question" dropdown that starts closed.
  dropdown,

  /// Earlier cards: a separate always-visible box per note.
  inline,
}

/// App-wide default; set to [ChedGtsNotesStyle.inline] for the earlier cards.
const ChedGtsNotesStyle kChedGtsNotesStyle = ChedGtsNotesStyle.dropdown;

InputDecoration _portalFieldDecoration({
  required String label,
  String? hint,
  IconData? icon,
  bool readOnly = false,
}) {
  final radius = BorderRadius.circular(PortalTheme.radiusMd);
  return InputDecoration(
    labelText: label,
    hintText: hint,
    prefixIcon: icon != null
        ? Icon(icon, color: PortalTheme.navy, size: 20)
        : null,
    filled: true,
    fillColor: readOnly ? PortalTheme.surfaceMuted : PortalTheme.card,
    labelStyle: PortalTheme.meta.copyWith(color: PortalTheme.textSecondary),
    hintStyle: PortalTheme.meta.copyWith(color: PortalTheme.textMuted),
    border: OutlineInputBorder(
      borderRadius: radius,
      borderSide: const BorderSide(color: PortalTheme.border),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: radius,
      borderSide: const BorderSide(color: PortalTheme.border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: radius,
      borderSide: const BorderSide(color: PortalTheme.navy, width: 1.6),
    ),
  );
}

/// Digitized official CHED GTS form with paper-accurate skip logic.
class ChedGtsForm extends StatefulWidget {
  const ChedGtsForm({
    super.key,
    required this.answers,
    required this.onChanged,
    this.readOnly = false,
    this.showIntro = true,
    this.sectionFilter,
    this.showSectionHeaders = true,
    this.onlyItemIds,
    this.highlightMissing = false,
    this.helpSurveyId,
    this.prefilledAnswers = const {},
    this.notesStyle = kChedGtsNotesStyle,
    this.nameLocked = false,
    this.lockedItemIds = const {},
    this.lockedMatrixColumns = const {},
  });

  final Map<String, dynamic> answers;

  /// How question descriptions and notes are shown.
  final ChedGtsNotesStyle notesStyle;

  /// Answers pre-filled from the profile. Details that may be out of date
  /// get a re-check note until edited.
  final Map<String, dynamic> prefilledAnswers;
  final ChedGtsAnswersChanged onChanged;
  final bool readOnly;
  final bool showIntro;

  /// When set, only items in this section are rendered.
  final ChedGtsSection? sectionFilter;
  final bool showSectionHeaders;

  /// When set, only these (visible) items are rendered.
  final Set<String>? onlyItemIds;

  /// Outlines required items that are still unanswered.
  final bool highlightMissing;

  /// When set (and not [readOnly]), Q19/Q20 show "Help me answer" backed by
  /// the `tracer-help` Edge Function for this survey.
  final String? helpSurveyId;

  /// Q1 name is read-only (verified record) unless the marriage opt-in
  /// unlocks it in the wizard.
  final bool nameLocked;

  /// First-job history items locked after Q22 reuse.
  final Set<String> lockedItemIds;

  /// Matrix columns locked per item id (e.g. Q30.1).
  final Map<String, Set<String>> lockedMatrixColumns;

  @override
  State<ChedGtsForm> createState() => _ChedGtsFormState();
}

class _ChedGtsFormState extends State<ChedGtsForm> {
  late Map<String, dynamic> _answers;
  final Map<String, TextEditingController> _textControllers = {};

  @override
  void initState() {
    super.initState();
    _answers = Map<String, dynamic>.from(widget.answers);
    _syncTextControllers();
  }

  @override
  void didUpdateWidget(covariant ChedGtsForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.answers, widget.answers)) {
      _answers = Map<String, dynamic>.from(widget.answers);
      _syncTextControllers();
    }
  }

  @override
  void dispose() {
    for (final c in _textControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _syncTextControllers() {
    for (final item in ChedGtsBuiltin.items) {
      if (item.type != ChedGtsFieldType.text &&
          item.type != ChedGtsFieldType.longText) {
        continue;
      }
      final text = _answers[item.id]?.toString() ?? '';
      final existing = _textControllers[item.id];
      if (existing == null) {
        _textControllers[item.id] = TextEditingController(text: text);
      } else if (existing.text != text) {
        existing.text = text;
      }
    }
  }

  Set<String> get _visible => ChedGtsVisibility.visibleItemIds(_answers);

  void _set(String id, dynamic value) => _setMany({id: value});

  void _setMany(Map<String, dynamic> updates) {
    if (widget.readOnly || updates.isEmpty) return;
    setState(() {
      _answers.addAll(updates);
      _answers = ChedGtsVisibility.pruneHiddenAnswers(_answers);
      _syncTextControllers();
    });
    widget.onChanged(Map<String, dynamic>.from(_answers));
  }

  /// Answer keys filled from a helper suggestion, and the latest suggestion,
  /// per survey for this app session. Static because the wizard rebuilds this
  /// form per section.
  static final Map<String, Set<String>> _helpAppliedKeys = {};
  static final Map<String, ChedGtsHelpSuggestion> _helpSuggestions = {};

  bool get _helpAvailable => widget.helpSurveyId != null && !widget.readOnly;

  Set<String> get _applied =>
      _helpAppliedKeys[widget.helpSurveyId] ?? const <String>{};

  /// The button lives on Q19 only; it reads "Ask again" after use.
  VoidCallback? _helpFor(ChedGtsItem item) {
    final surveyId = widget.helpSurveyId;
    if (!_helpAvailable || item.id != 'ched_19') return null;
    return () => showChedGtsHelpSheet(
      context,
      surveyId: surveyId!,
      onApply: (updates, source) {
        _helpAppliedKeys.putIfAbsent(surveyId, () => {}).addAll(updates.keys);
        _helpSuggestions[surveyId] = source;
        if (mounted) _setMany(updates);
      },
    );
  }

  /// Q20 recommendation after only the Q19 suggestion was used. Hidden once
  /// Q19 no longer matches the suggested title, or Q20 already has that answer.
  ChedGtsHelpSuggestion? _q20Recommendation() {
    if (!_helpAvailable) return null;
    final s = _helpSuggestions[widget.helpSurveyId];
    if (s == null || s.unclear || s.lineOfBusiness == null) return null;
    if (_applied.contains('ched_20')) return null;
    final q19 = _answers['ched_19']?.toString().trim() ?? '';
    if (q19 != s.occupation.trim()) return null;
    if (_answers['ched_20'] == s.lineOfBusiness) return null;
    return s;
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    final missing = widget.highlightMissing
        ? ChedGtsVisibility.missingRequired(_answers).toSet()
        : const <String>{};
    ChedGtsSection? lastSection;

    final children = <Widget>[];
    if (widget.showIntro) {
      children.add(_IntroBanner());
      children.add(const SizedBox(height: 16));
    }

    final q20Recommendation = _q20Recommendation();

    for (final item in ChedGtsBuiltin.items) {
      if (!visible.contains(item.id)) continue;
      if (widget.sectionFilter != null &&
          item.section != widget.sectionFilter) {
        continue;
      }
      final only = widget.onlyItemIds;
      if (only != null && !only.contains(item.id)) continue;
      if (widget.showSectionHeaders && item.section != lastSection) {
        lastSection = item.section;
        children.add(_SectionHeader(title: item.sectionTitle));
        children.add(const SizedBox(height: 12));
      }
      final isPermanentDemographic =
          item.id == 'ched_7' || item.id == 'ched_8' || item.id == 'ched_9';
      final isHistoricalSingleOrMatrix =
          (item.id == 'ched_15b' || item.id == 'ched_15b_other') &&
          widget.prefilledAnswers[item.id] != null;
      final isFirstJobLocked = widget.lockedItemIds.contains(item.id);
      final matrixLocks = widget.lockedMatrixColumns[item.id] ?? const {};
      final effectiveReadOnly = widget.readOnly ||
          isPermanentDemographic ||
          isHistoricalSingleOrMatrix ||
          isFirstJobLocked;

      children.add(
        _ItemCard(
          item: item,
          value: _answers[item.id],
          textController: _textControllers[item.id],
          readOnly: effectiveReadOnly,
          notesStyle: widget.notesStyle,
          missing: missing.contains(item.id),
          fromProfile:
              !effectiveReadOnly &&
              matrixLocks.isEmpty &&
              ChedGtsPrefill.showsProfileNote(
                item.id,
                _answers[item.id],
                widget.prefilledAnswers,
              ),
          demographicLocked: isPermanentDemographic,
          historicalLocked: isHistoricalSingleOrMatrix || isFirstJobLocked,
          lockedMatrixColumns: matrixLocks,
          prefilledRows: widget.prefilledAnswers[item.id] is List
              ? widget.prefilledAnswers[item.id] as List
              : null,
          onChanged: (v) => _set(item.id, v),
          nameLocked: item.id == 'ched_1' && widget.nameLocked,
          onHelp: _helpFor(item),
          helpUsed: _applied.isNotEmpty,
          recommendation: item.id == 'ched_20' && q20Recommendation != null
              ? _Q20Recommendation(
                  suggestion: q20Recommendation,
                  onUse: () {
                    _helpAppliedKeys
                        .putIfAbsent(widget.helpSurveyId!, () => {})
                        .add('ched_20');
                    _setMany(chedGtsLineOfBusinessUpdates(q20Recommendation));
                  },
                )
              : null,
          helpPointer:
              item.id == 'ched_20' &&
              _helpAvailable &&
              q20Recommendation == null &&
              !_applied.contains('ched_20'),
        ),
      );
      children.add(const SizedBox(height: 12));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}

class _IntroBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PortalTheme.navy.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(PortalTheme.radiusXl),
        border: Border.all(color: PortalTheme.border.withValues(alpha: 0.8)),
      ),
      child: Text(
        'Complete this GTS questionnaire as accurately as you can. '
        'Answers are confidential and used to assess graduate outcomes. '
        'Optional items may be skipped (for example, leave professional exams blank if none).',
        style: PortalTheme.bodySecondary.copyWith(fontSize: 13, height: 1.4),
      ),
    );
  }
}

class _RequiredBadge extends StatelessWidget {
  const _RequiredBadge({required this.required});

  final bool required;

  @override
  Widget build(BuildContext context) {
    final bg = required ? const Color(0xFFFEF3C7) : const Color(0xFFECFDF5);
    final fg = required ? const Color(0xFF92400E) : const Color(0xFF047857);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        required ? 'Required' : 'Optional',
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: PortalTheme.navy.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: PortalTheme.navy.withValues(alpha: 0.15)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: PortalTheme.navy),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: PortalTheme.navy,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: PortalTheme.navy.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(PortalTheme.radiusXl),
        border: Border.all(color: PortalTheme.border.withValues(alpha: 0.8)),
      ),
      child: Text(title, style: PortalTheme.cardTitle.copyWith(fontSize: 13)),
    );
  }
}

/// Inline-style profile note ([ChedGtsNotesStyle.inline]).
class _ProfileValueNote extends StatelessWidget {
  const _ProfileValueNote();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: PortalTheme.sky.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(PortalTheme.radiusLg),
        border: Border.all(color: PortalTheme.sky.withValues(alpha: 0.22)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              Icons.edit_note_rounded,
              size: 16,
              color: PortalTheme.navyMid,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _ItemCard.profileNote,
              style: PortalTheme.meta.copyWith(
                height: 1.4,
                color: PortalTheme.navyMid,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Inline-style description ([ChedGtsNotesStyle.inline]); long text
/// collapses to two lines.
class _HelpNote extends StatefulWidget {
  const _HelpNote({required this.text});

  final String text;

  @override
  State<_HelpNote> createState() => _HelpNoteState();
}

class _HelpNoteState extends State<_HelpNote> {
  static const _collapsedLines = 2;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final style = PortalTheme.meta.copyWith(
      height: 1.4,
      color: PortalTheme.textSecondary,
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: PortalTheme.navy.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(PortalTheme.radiusLg),
        border: Border.all(color: PortalTheme.navy.withValues(alpha: 0.08)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              Icons.lightbulb_outline_rounded,
              size: 16,
              color: Color(0xFFD99A00),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final painter = TextPainter(
                  text: TextSpan(text: widget.text, style: style),
                  maxLines: _collapsedLines,
                  textDirection: Directionality.of(context),
                  textScaler: MediaQuery.textScalerOf(context),
                )..layout(maxWidth: constraints.maxWidth);
                final overflows = painter.didExceedMaxLines;
                painter.dispose();

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedSize(
                      duration: PortalTheme.fast,
                      alignment: Alignment.topCenter,
                      child: Text(
                        widget.text,
                        style: style,
                        maxLines: _expanded || !overflows
                            ? null
                            : _collapsedLines,
                        overflow: _expanded || !overflows
                            ? TextOverflow.visible
                            : TextOverflow.ellipsis,
                      ),
                    ),
                    if (overflows)
                      InkWell(
                        onTap: () => setState(() => _expanded = !_expanded),
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Text(
                            _expanded ? 'Less' : 'More',
                            style: style.copyWith(
                              color: PortalTheme.navy,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// "About this question" dropdown holding the question's description and
/// notes, one per block with dividers between them. Starts closed.
class _AboutQuestion extends StatefulWidget {
  const _AboutQuestion({required this.notes});

  final List<Widget> notes;

  @override
  State<_AboutQuestion> createState() => _AboutQuestionState();
}

class _AboutQuestionState extends State<_AboutQuestion> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: _open,
          child: InkWell(
            onTap: () => setState(() => _open = !_open),
            borderRadius: BorderRadius.circular(PortalTheme.radiusMd),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'About this question',
                      style: PortalTheme.bodySecondary.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: PortalTheme.fast,
                    child: const Icon(
                      Icons.expand_more_rounded,
                      size: 20,
                      color: PortalTheme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: PortalTheme.fast,
          alignment: Alignment.topCenter,
          child: _open
              ? Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 4),
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(PortalTheme.radiusLg),
                    border: Border.all(
                      color: PortalTheme.border.withValues(alpha: 0.9),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < widget.notes.length; i++) ...[
                        if (i > 0)
                          const Divider(
                            height: 24,
                            thickness: 1,
                            color: PortalTheme.border,
                          ),
                        widget.notes[i],
                      ],
                    ],
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// "Based on your job…" Q20 recommendation from the Q19 AI suggestion.
class _Q20Recommendation extends StatelessWidget {
  const _Q20Recommendation({required this.suggestion, required this.onUse});

  final ChedGtsHelpSuggestion suggestion;
  final VoidCallback onUse;

  @override
  Widget build(BuildContext context) {
    final line = suggestion.lineOfBusiness!;
    final value =
        line == ChedGtsBuiltin.othersSpecify &&
            suggestion.specifyText.isNotEmpty
        ? 'Others: ${suggestion.specifyText}'
        : line;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(PortalTheme.radiusLg),
        border: Border.all(
          color: PortalTheme.navy.withValues(alpha: 0.25),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: PortalTheme.navy.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: PortalTheme.navy,
                  borderRadius: BorderRadius.circular(PortalTheme.radiusSm),
                ),
                child: const Icon(
                  Icons.auto_awesome_rounded,
                  size: 14,
                  color: PortalTheme.gold,
                ),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'AI RECOMMENDATION FOR QUESTION 20',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                    color: PortalTheme.navy,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: PortalTheme.navy.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(PortalTheme.radiusMd),
            ),
            child: Text(
              value,
              style: PortalTheme.cardTitle.copyWith(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: PortalTheme.navyDeep,
                height: 1.3,
              ),
            ),
          ),
          if (suggestion.reason.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.tips_and_updates_outlined,
                    size: 13,
                    color: PortalTheme.navyMid,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    suggestion.reason,
                    style: PortalTheme.caption.copyWith(
                      fontSize: 12,
                      height: 1.35,
                      color: PortalTheme.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Suggestion only · choose what best matches.',
                  style: PortalTheme.caption.copyWith(
                    fontSize: 11,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: onUse,
                style: FilledButton.styleFrom(
                  backgroundColor: PortalTheme.navy.withValues(alpha: 0.08),
                  foregroundColor: PortalTheme.navy,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  minimumSize: const Size(0, 32),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(PortalTheme.radiusMd),
                  ),
                ),
                icon: const Icon(Icons.check_rounded, size: 14),
                label: const Text(
                  'Use this',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HelpMeAnswerPill extends StatelessWidget {
  const _HelpMeAnswerPill({required this.onPressed, required this.label});

  final VoidCallback onPressed;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: StadiumBorder(
        side: BorderSide(
          color: PortalTheme.navy.withValues(alpha: 0.22),
          width: 1.2,
        ),
      ),
      child: InkWell(
        onTap: onPressed,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: PortalTheme.navy.withValues(alpha: 0.08),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.auto_awesome_rounded,
                  size: 13,
                  color: PortalTheme.navy,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: PortalTheme.navy,
                  letterSpacing: 0.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ItemCard extends StatelessWidget {
  const _ItemCard({
    required this.item,
    required this.value,
    required this.onChanged,
    required this.readOnly,
    this.textController,
    this.missing = false,
    this.fromProfile = false,
    this.demographicLocked = false,
    this.historicalLocked = false,
    this.lockedMatrixColumns = const {},
    this.prefilledRows,
    this.nameLocked = false,
    this.onHelp,
    this.helpUsed = false,
    this.recommendation,
    this.helpPointer = false,
    this.notesStyle = kChedGtsNotesStyle,
  });

  static const profileNote =
      'Filled in from your profile. If this has changed, update it to your '
      'current details.';
  static const optionalNote =
      'Optional — you may skip this item or write None / N/A if it does not '
      'apply.';

  final ChedGtsItem item;
  final ChedGtsNotesStyle notesStyle;
  final dynamic value;
  final ValueChanged<dynamic> onChanged;
  final bool readOnly;
  final TextEditingController? textController;
  final bool missing;

  /// Still shows a pre-filled profile value that may be out of date.
  final bool fromProfile;

  /// Permanent demographic item (Q7 Sex, Q8 Birthday, Q9 Region of origin).
  final bool demographicLocked;

  /// Single choice or matrix prefilled from a previous survey.
  final bool historicalLocked;

  /// Matrix columns locked for this item (Q30.1 first-job history).
  final Set<String> lockedMatrixColumns;

  /// Prefilled rows for table items (Q12 degrees, Q13 exams, Q15a studies).
  final List<dynamic>? prefilledRows;

  /// Q1 only: verified name, locked unless marriage opt-in.
  final bool nameLocked;
  final VoidCallback? onHelp;
  final bool helpUsed;

  /// Replaces the written note (Q20 after a Q19 AI suggestion).
  final Widget? recommendation;

  /// Adds "Not sure? Tap Help me answer on question 19." under the note.
  final bool helpPointer;

  static final TextStyle _noteStyle = PortalTheme.bodySecondary.copyWith(
    fontSize: 13,
    height: 1.45,
  );

  List<Widget> _notes() {
    final helpText = item.helpText;
    final isQ1 = item.id == 'ched_1';
    final isDemographic =
        item.id == 'ched_7' || item.id == 'ched_8' || item.id == 'ched_9';

    // Q1 when locked, and Q7-Q9: no dropdown notes at all
    if (isDemographic || (isQ1 && nameLocked)) {
      return const [];
    }

    // Q1 when unlocked via married civil status:
    if (isQ1 && !nameLocked) {
      return [
        Text(
          'Change your maiden name to your married legal name (e.g. updating your surname or family name).',
          style: _noteStyle,
        ),
      ];
    }

    return [
      if (recommendation == null && helpText != null)
        Text(helpText, style: _noteStyle),
      if (historicalLocked || lockedMatrixColumns.isNotEmpty)
        Text(
          lockedMatrixColumns.isNotEmpty && !historicalLocked
              ? 'First-job level (30.1) is prefilled from your previous '
                    'tracer survey · Read only. Update your current job (30.2).'
              : 'Prefilled from your previous tracer survey response · Read only.',
          style: _noteStyle,
        ),
      if (fromProfile) Text(profileNote, style: _noteStyle),
      if (helpPointer)
        Text.rich(
          TextSpan(
            children: [
              const TextSpan(text: 'Not sure? Tap '),
              TextSpan(
                text: 'Help me answer',
                style: _noteStyle.copyWith(
                  color: PortalTheme.navy,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const TextSpan(text: ' on question 19.'),
            ],
          ),
          style: _noteStyle,
        ),
      if (!item.required && !item.isOthersSpecify)
        Text(optionalNote, style: _noteStyle),
    ];
  }

  List<Widget> _dropdownNotes() {
    final notes = _notes();
    return [
      if (recommendation != null) ...[
        const SizedBox(height: 10),
        recommendation!,
      ],
      if (notes.isNotEmpty) ...[
        const SizedBox(height: 6),
        _AboutQuestion(notes: notes),
      ],
    ];
  }

  List<Widget> _inlineNotes() {
    final isQ1 = item.id == 'ched_1';
    final isDemographic =
        item.id == 'ched_7' || item.id == 'ched_8' || item.id == 'ched_9';

    if (isDemographic || (isQ1 && nameLocked)) {
      return const [];
    }

    if (isQ1 && !nameLocked) {
      return [
        const SizedBox(height: 8),
        Text(
          'Change your maiden name to your married legal name (e.g. updating your surname or family name).',
          style: _noteStyle,
        ),
      ];
    }

    return [
      if (recommendation != null) ...[
        const SizedBox(height: 10),
        recommendation!,
      ] else if (item.helpText != null) ...[
        const SizedBox(height: 8),
        _HelpNote(text: item.helpText!),
      ],
      if (historicalLocked || lockedMatrixColumns.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(
          lockedMatrixColumns.isNotEmpty && !historicalLocked
              ? 'First-job level (30.1) is prefilled from your previous '
                    'tracer survey · Read only. Update your current job (30.2).'
              : 'Prefilled from your previous tracer survey · Read only.',
          style: _noteStyle.copyWith(fontStyle: FontStyle.italic),
        ),
      ],
      if (fromProfile) ...[
        const SizedBox(height: 8),
        const _ProfileValueNote(),
      ],
      if (helpPointer) ...[
        const SizedBox(height: 6),
        Row(
          children: [
            const Icon(
              Icons.auto_awesome_rounded,
              size: 14,
              color: PortalTheme.navy,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: 'Not sure? Tap '),
                    TextSpan(
                      text: 'Help me answer',
                      style: PortalTheme.meta.copyWith(
                        color: PortalTheme.navy,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const TextSpan(text: ' on question 19.'),
                  ],
                ),
                style: PortalTheme.meta.copyWith(height: 1.35),
              ),
            ),
          ],
        ),
      ],
      if (!item.required && !item.isOthersSpecify) ...[
        const SizedBox(height: 6),
        Text(
          optionalNote,
          style: PortalTheme.meta.copyWith(
            height: 1.35,
            fontStyle: FontStyle.italic,
          ),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final isLockedDemographic =
        demographicLocked || (nameLocked && item.id == 'ched_1');

    return AnimatedContainer(
      duration: PortalTheme.fast,
      decoration: BoxDecoration(
        color: PortalTheme.card,
        borderRadius: BorderRadius.circular(PortalTheme.radius2xl),
        border: Border.all(
          color: missing
              ? PortalTheme.danger.withValues(alpha: 0.6)
              : PortalTheme.border.withValues(alpha: 0.75),
          width: missing ? 1.5 : 1,
        ),
        boxShadow: PortalTheme.softShadow,
      ),
      padding: const EdgeInsets.all(PortalTheme.space3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  '${item.chedNumber}. ${item.prompt}',
                  style: PortalTheme.cardTitle.copyWith(
                    fontSize: 14,
                    height: 1.35,
                  ),
                ),
              ),
              if (historicalLocked || lockedMatrixColumns.isNotEmpty) ...[
                const SizedBox(width: 8),
                const _StatusBadge(
                  label: 'From Previous Survey',
                  icon: Icons.history_rounded,
                ),
              ] else if (!isLockedDemographic) ...[
                const SizedBox(width: 8),
                _RequiredBadge(required: item.required),
              ],
            ],
          ),
          if (isLockedDemographic) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: PortalTheme.surfaceMuted,
                borderRadius: BorderRadius.circular(PortalTheme.radiusMd),
                border: Border.all(
                  color: PortalTheme.border.withValues(alpha: 0.8),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.lock_outline_rounded,
                    size: 14,
                    color: PortalTheme.navy,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Verified record · Read only',
                      style: PortalTheme.meta.copyWith(
                        fontSize: 12,
                        color: PortalTheme.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else if (historicalLocked || lockedMatrixColumns.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: PortalTheme.surfaceMuted,
                borderRadius: BorderRadius.circular(PortalTheme.radiusMd),
                border: Border.all(
                  color: PortalTheme.border.withValues(alpha: 0.8),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.history_rounded,
                    size: 14,
                    color: PortalTheme.navy,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      lockedMatrixColumns.isNotEmpty && !historicalLocked
                          ? 'First-job level (30.1) from previous survey · '
                              'Read only — update current job (30.2)'
                          : 'Prefilled from your previous survey response · Read only',
                      style: PortalTheme.meta.copyWith(
                        fontSize: 12,
                        color: PortalTheme.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (missing) ...[
            const SizedBox(height: 6),
            const Row(
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 15,
                  color: PortalTheme.danger,
                ),
                SizedBox(width: 6),
                Text(
                  'This question needs an answer',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: PortalTheme.danger,
                  ),
                ),
              ],
            ),
          ],
          ...switch (notesStyle) {
            ChedGtsNotesStyle.dropdown => _dropdownNotes(),
            ChedGtsNotesStyle.inline => _inlineNotes(),
          },
          if (onHelp != null) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: _HelpMeAnswerPill(
                onPressed: onHelp!,
                label: helpUsed ? 'Ask again' : 'Help me answer',
              ),
            ),
          ],
          const SizedBox(height: 14),
          _buildField(),
        ],
      ),
    );
  }

  Widget _buildField() {
    switch (item.type) {
      case ChedGtsFieldType.text:
      case ChedGtsFieldType.longText:
        if (item.id == 'ched_10') {
          final strValue = value?.toString() ?? '';
          return Builder(
            builder: (context) {
              return InkWell(
                onTap: readOnly
                    ? null
                    : () async {
                        final picked = await showProvincePicker(
                          context: context,
                          provinces: PhilippineLocationConstants.allProvinces,
                          selected: strValue.isEmpty ? null : strValue,
                        );
                        if (picked != null) {
                          onChanged(picked);
                        }
                      },
                borderRadius: BorderRadius.circular(PortalTheme.radiusMd),
                child: InputDecorator(
                  decoration: _portalFieldDecoration(
                    label: item.required ? 'Province *' : 'Province (optional)',
                    hint: 'Search and select province',
                    icon: Icons.location_on_outlined,
                    readOnly: readOnly,
                  ).copyWith(
                    suffixIcon: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: PortalTheme.textSecondary,
                    ),
                  ),
                  child: Text(
                    strValue.isEmpty ? 'Search and select province' : strValue,
                    style: PortalTheme.body.copyWith(
                      color: strValue.isEmpty
                          ? PortalTheme.textMuted
                          : PortalTheme.textPrimary,
                    ),
                  ),
                ),
              );
            },
          );
        }
        final locked = readOnly || nameLocked;
        return TextField(
          controller: textController,
          readOnly: locked,
          maxLines: item.type == ChedGtsFieldType.longText ? 4 : 1,
          onChanged: onChanged,
          decoration: _portalFieldDecoration(
            label: item.required ? 'Your answer *' : 'Optional — skip if N/A',
            hint: item.required ? null : 'None / N/A or leave blank',
            readOnly: locked,
          ),
        );
      case ChedGtsFieldType.date:
        return _DateField(
          value: value?.toString(),
          readOnly: readOnly,
          onChanged: onChanged,
        );
      case ChedGtsFieldType.single:
        if (item.id == 'ched_20') {
          return _LineOfBusinessDropdownField(
            options: item.options,
            value: value?.toString(),
            required: item.required,
            readOnly: readOnly,
            onChanged: onChanged,
          );
        }
        final chips = item.options.map((opt) {
          final selected = value?.toString() == opt;
          return ChoiceChip(
            label: Text(opt),
            selected: selected,
            onSelected: readOnly ? null : (_) => onChanged(opt),
            selectedColor: PortalTheme.navy.withValues(alpha: 0.12),
            backgroundColor: PortalTheme.surfaceMuted,
            disabledColor: selected
                ? PortalTheme.navy.withValues(alpha: 0.12)
                : PortalTheme.surfaceMuted.withValues(alpha: 0.4),
            side: BorderSide(
              color: selected
                  ? PortalTheme.navy.withValues(alpha: 0.35)
                  : PortalTheme.border.withValues(alpha: readOnly ? 0.4 : 1.0),
            ),
            labelStyle: TextStyle(
              fontWeight: FontWeight.w600,
              color: selected
                  ? PortalTheme.navy
                  : (readOnly
                      ? PortalTheme.textMuted
                      : PortalTheme.textSecondary),
              fontSize: 12,
            ),
          );
        }).toList();

        final isScrollable = item.id == 'ched_28';
        if (isScrollable) {
          return _VisibleHorizontalScroll(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < chips.length; i++)
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: i == chips.length - 1 ? 0 : 8,
                    ),
                    child: chips[i],
                  ),
              ],
            ),
          );
        }

        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: chips,
        );
      case ChedGtsFieldType.multi:
        final selected = value is List
            ? value!.map((e) => e.toString()).toSet()
            : <String>{};
        return Column(
          children: item.options.map((opt) {
            final checked = selected.contains(opt);
            return CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              activeColor: PortalTheme.navy,
              title: Text(opt, style: PortalTheme.body.copyWith(fontSize: 13)),
              value: checked,
              onChanged: readOnly
                  ? null
                  : (v) {
                      final next = Set<String>.from(selected);
                      if (v == true) {
                        next.add(opt);
                      } else {
                        next.remove(opt);
                      }
                      onChanged(next.toList());
                    },
            );
          }).toList(),
        );
      case ChedGtsFieldType.matrix:
        return _MatrixField(
          item: item,
          value: value is Map
              ? Map<String, dynamic>.from(value as Map)
              : <String, dynamic>{},
          readOnly: readOnly,
          lockedColumns: lockedMatrixColumns,
          onChanged: onChanged,
        );
      case ChedGtsFieldType.tableRows:
        return _TableRowsField(
          item: item,
          value: value is List
              ? List<Map<String, dynamic>>.from(
                  (value as List).map(
                    (e) => e is Map
                        ? Map<String, dynamic>.from(e)
                        : <String, dynamic>{},
                  ),
                )
              : <Map<String, dynamic>>[],
          prefilledRows: prefilledRows,
          readOnly: readOnly,
          onChanged: onChanged,
        );
    }
  }
}

/// Compact dropdown-styled selector for Q20 (Major line of business) that opens
/// a searchable modal sheet so respondents don't have to scroll through all 18
/// options inline.
class _LineOfBusinessDropdownField extends StatelessWidget {
  const _LineOfBusinessDropdownField({
    required this.options,
    required this.value,
    required this.required,
    required this.readOnly,
    required this.onChanged,
  });

  final List<String> options;
  final String? value;
  final bool required;
  final bool readOnly;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final selected = value?.trim() ?? '';
    final hasValue = selected.isNotEmpty;
    final displayText = hasValue
        ? selected
        : (readOnly ? 'None recorded' : 'Select line of business');

    return InkWell(
      onTap: readOnly
          ? null
          : () async {
              final picked = await _showLineOfBusinessPicker(
                context: context,
                options: options,
                selected: hasValue ? selected : null,
              );
              if (picked != null) {
                onChanged(picked);
              }
            },
      borderRadius: BorderRadius.circular(PortalTheme.radiusMd),
      child: InputDecorator(
        decoration:
            _portalFieldDecoration(
              label: required
                  ? 'Major line of business *'
                  : 'Major line of business',
              icon: Icons.business_outlined,
              readOnly: readOnly,
            ).copyWith(
              suffixIcon: readOnly
                  ? null
                  : const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: PortalTheme.textSecondary,
                    ),
            ),
        child: Text(
          displayText,
          softWrap: true,
          style: PortalTheme.body.copyWith(
            color: hasValue ? PortalTheme.textPrimary : PortalTheme.textMuted,
            height: 1.35,
          ),
        ),
      ),
    );
  }
}

Future<String?> _showLineOfBusinessPicker({
  required BuildContext context,
  required List<String> options,
  String? selected,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: PortalTheme.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(PortalTheme.radius2xl),
      ),
    ),
    builder: (ctx) =>
        _LineOfBusinessPickerSheet(options: options, selected: selected),
  );
}

class _LineOfBusinessPickerSheet extends StatefulWidget {
  const _LineOfBusinessPickerSheet({required this.options, this.selected});

  final List<String> options;
  final String? selected;

  @override
  State<_LineOfBusinessPickerSheet> createState() =>
      _LineOfBusinessPickerSheetState();
}

class _LineOfBusinessPickerSheetState
    extends State<_LineOfBusinessPickerSheet> {
  late final TextEditingController _query;
  late List<String> _filtered;

  @override
  void initState() {
    super.initState();
    _query = TextEditingController();
    _filtered = List.of(widget.options);
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _filter(String q) {
    final needle = q.trim().toLowerCase();
    setState(() {
      _filtered = needle.isEmpty
          ? List.of(widget.options)
          : widget.options
                .where((o) => o.toLowerCase().contains(needle))
                .toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final hasOthersOption = widget.options.contains(
      ChedGtsBuiltin.othersSpecify,
    );

    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.72,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: PortalTheme.borderStrong,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Major line of business',
                        style: PortalTheme.pageTitle,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded, size: 20),
                      color: PortalTheme.textSecondary,
                      style: IconButton.styleFrom(
                        backgroundColor: PortalTheme.surfaceMuted,
                        fixedSize: const Size(36, 36),
                        minimumSize: const Size(36, 36),
                        padding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: TextField(
                  controller: _query,
                  onChanged: _filter,
                  decoration:
                      _portalFieldDecoration(
                        label: 'Search line of business',
                        hint: 'Type to filter…',
                        icon: Icons.search_rounded,
                      ).copyWith(
                        suffixIcon: _query.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Clear search',
                                icon: const Icon(
                                  Icons.clear_rounded,
                                  size: 18,
                                  color: PortalTheme.textSecondary,
                                ),
                                onPressed: () {
                                  _query.clear();
                                  _filter('');
                                },
                              ),
                      ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: _filtered.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'No matching line of business',
                                style: PortalTheme.bodySecondary,
                                textAlign: TextAlign.center,
                              ),
                              if (hasOthersOption) ...[
                                const SizedBox(height: 12),
                                OutlinedButton(
                                  onPressed: () => Navigator.pop(
                                    context,
                                    ChedGtsBuiltin.othersSpecify,
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: PortalTheme.navy,
                                    side: const BorderSide(
                                      color: PortalTheme.navy,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(
                                        PortalTheme.radiusMd,
                                      ),
                                    ),
                                  ),
                                  child: const Text(
                                    'Select "Others, please specify"',
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.only(bottom: 12),
                        itemCount: _filtered.length,
                        separatorBuilder: (_, _) => Divider(
                          height: 1,
                          thickness: 1,
                          color: PortalTheme.border.withValues(alpha: 0.6),
                        ),
                        itemBuilder: (context, index) {
                          final option = _filtered[index];
                          final isSelected = option == widget.selected;
                          return Material(
                            color: isSelected
                                ? PortalTheme.navy.withValues(alpha: 0.06)
                                : Colors.transparent,
                            child: InkWell(
                              onTap: () => Navigator.pop(context, option),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 14,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        option,
                                        softWrap: true,
                                        style: PortalTheme.body.copyWith(
                                          fontSize: 14.5,
                                          height: 1.35,
                                          fontWeight: isSelected
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: isSelected
                                              ? PortalTheme.navy
                                              : PortalTheme.textPrimary,
                                        ),
                                      ),
                                    ),
                                    if (isSelected) ...[
                                      const SizedBox(width: 12),
                                      const Icon(
                                        Icons.check_rounded,
                                        size: 18,
                                        color: PortalTheme.navy,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({
    required this.value,
    required this.onChanged,
    required this.readOnly,
  });

  final String? value;
  final ValueChanged<String> onChanged;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    DateTime? parsed;
    if (value != null && value!.isNotEmpty) {
      parsed = DateTime.tryParse(value!);
    }
    final label = parsed != null
        ? DateFormat.yMMMd().format(parsed)
        : (readOnly ? 'None recorded' : 'Tap to select date');

    return InkWell(
      onTap: readOnly
          ? null
          : () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: parsed ?? DateTime(2000, 1, 1),
                firstDate: DateTime(1950),
                lastDate: DateTime.now(),
              );
              if (picked != null) {
                onChanged(DateFormat('yyyy-MM-dd').format(picked));
              }
            },
      borderRadius: BorderRadius.circular(PortalTheme.radiusMd),
      child: InputDecorator(
        decoration: _portalFieldDecoration(
          label: 'Birthday',
          icon: Icons.calendar_today_outlined,
          readOnly: readOnly,
        ),
        child: Text(
          label,
          style: PortalTheme.body.copyWith(
            color: readOnly ? PortalTheme.textPrimary : null,
          ),
        ),
      ),
    );
  }
}

/// Horizontal scroll with a visible scrollbar that has arrow buttons at both
/// ends (shown only on overflow).
class _VisibleHorizontalScroll extends StatefulWidget {
  const _VisibleHorizontalScroll({required this.child});

  final Widget child;

  @override
  State<_VisibleHorizontalScroll> createState() =>
      _VisibleHorizontalScrollState();
}

class _VisibleHorizontalScrollState extends State<_VisibleHorizontalScroll> {
  static const _barHeight = 10.0;
  static const _minThumb = 40.0;

  final _controller = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _overflows =>
      _controller.hasClients &&
      _controller.position.hasContentDimensions &&
      _controller.position.maxScrollExtent > 0;

  void _step(int direction) {
    final p = _controller.position;
    final target = (p.pixels + direction * p.viewportDimension * 0.6).clamp(
      0.0,
      p.maxScrollExtent,
    );
    _controller.animateTo(
      target,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _arrow({required bool left, required bool enabled}) {
    return Material(
      color: enabled
          ? PortalTheme.navy.withValues(alpha: 0.08)
          : PortalTheme.surfaceMuted,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: enabled ? () => _step(left ? -1 : 1) : null,
        child: SizedBox(
          width: 28,
          height: 28,
          child: Icon(
            left ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
            size: 20,
            color: enabled ? PortalTheme.navy : PortalTheme.textMuted,
          ),
        ),
      ),
    );
  }

  Widget _track() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final p = _controller.position;
        final trackWidth = constraints.maxWidth;
        final content = p.viewportDimension + p.maxScrollExtent;
        final thumbWidth = (trackWidth * p.viewportDimension / content).clamp(
          _minThumb,
          trackWidth,
        );
        final travel = trackWidth - thumbWidth;
        final fraction = p.maxScrollExtent == 0
            ? 0.0
            : (p.pixels / p.maxScrollExtent).clamp(0.0, 1.0);

        void dragBy(double dx) {
          if (travel <= 0) return;
          _controller.jumpTo(
            (p.pixels + dx * p.maxScrollExtent / travel).clamp(
              0.0,
              p.maxScrollExtent,
            ),
          );
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) {
            final thumbLeft = travel * fraction;
            if (d.localPosition.dx < thumbLeft) _step(-1);
            if (d.localPosition.dx > thumbLeft + thumbWidth) _step(1);
          },
          onHorizontalDragUpdate: (d) => dragBy(d.delta.dx),
          child: SizedBox(
            height: 28,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(
                  height: _barHeight,
                  decoration: BoxDecoration(
                    color: PortalTheme.navy.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                Positioned(
                  left: travel * fraction,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: Container(
                      width: thumbWidth,
                      height: _barHeight,
                      decoration: BoxDecoration(
                        color: PortalTheme.navy,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() {});
        });
        return false;
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScrollConfiguration(
            // Avoids Flutter's own hover-only scrollbar on desktop/web.
            behavior: ScrollConfiguration.of(
              context,
            ).copyWith(scrollbars: false),
            child: SingleChildScrollView(
              controller: _controller,
              scrollDirection: Axis.horizontal,
              child: widget.child,
            ),
          ),
          if (_overflows)
            AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final p = _controller.position;
                return Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Row(
                    children: [
                      _arrow(left: true, enabled: p.pixels > 1),
                      const SizedBox(width: 8),
                      Expanded(child: _track()),
                      const SizedBox(width: 8),
                      _arrow(
                        left: false,
                        enabled: p.pixels < p.maxScrollExtent - 1,
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _MatrixField extends StatelessWidget {
  const _MatrixField({
    required this.item,
    required this.value,
    required this.onChanged,
    required this.readOnly,
    this.lockedColumns = const {},
  });

  final ChedGtsItem item;
  final Map<String, dynamic> value;
  final ValueChanged<Map<String, dynamic>> onChanged;
  final bool readOnly;
  final Set<String> lockedColumns;

  static const _minLabelWidth = 160.0;
  static const _minCheckWidth = 120.0;
  static const _margin = 12.0;
  static const _spacing = 16.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Fill the card: spare width is split between the label column and
        // the checkbox columns; below the minimum it scrolls instead.
        final cols = item.matrixColumns.length;
        final chrome = _margin * 2 + _spacing * cols + 1;
        final extra =
            constraints.maxWidth -
            chrome -
            _minLabelWidth -
            cols * _minCheckWidth;
        final spare = extra > 0 ? extra : 0.0;
        final labelWidth = _minLabelWidth + spare / 2;
        final checkWidth = _minCheckWidth + (cols == 0 ? 0 : spare / 2 / cols);
        return _buildTable(labelWidth, checkWidth);
      },
    );
  }

  Widget _buildTable(double labelWidth, double checkWidth) {
    return _VisibleHorizontalScroll(
      child: DataTable(
        headingRowHeight: 40,
        dataRowMinHeight: 40,
        dataRowMaxHeight: 56,
        horizontalMargin: _margin,
        columnSpacing: _spacing,
        columns: [
          DataColumn(label: SizedBox(width: labelWidth)),
          ...item.matrixColumns.map(
            (c) => DataColumn(
              label: SizedBox(
                width: checkWidth,
                child: Text(
                  c,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ),
          ),
        ],
        rows: item.matrixRows.map((row) {
          final rowMap = value[row] is Map
              ? Map<String, dynamic>.from(value[row] as Map)
              : <String, dynamic>{};
          return DataRow(
            cells: [
              DataCell(
                SizedBox(
                  width: labelWidth,
                  child: Text(row, style: const TextStyle(fontSize: 12)),
                ),
              ),
              ...item.matrixColumns.map((col) {
                final checked = rowMap[col] == true;
                final colLocked = readOnly || lockedColumns.contains(col);
                return DataCell(
                  SizedBox(
                    width: checkWidth,
                    child: Center(
                      child: Checkbox(
                        value: checked,
                        activeColor: PortalTheme.navy,
                        side: BorderSide(
                          color: PortalTheme.navy.withValues(alpha: 0.6),
                          width: 1.5,
                        ),
                        onChanged: colLocked
                            ? null
                            : (v) {
                                final next = Map<String, dynamic>.from(value);
                                final nextRow = Map<String, dynamic>.from(
                                  rowMap,
                                );
                                // Single select per column for job level (item 30).
                                if (item.id == 'ched_30' && v == true) {
                                  for (final r in item.matrixRows) {
                                    final other = next[r] is Map
                                        ? Map<String, dynamic>.from(
                                            next[r] as Map,
                                          )
                                        : <String, dynamic>{};
                                    other[col] = false;
                                    next[r] = other;
                                  }
                                }
                                nextRow[col] = v == true;
                                next[row] = nextRow;
                                onChanged(next);
                              },
                      ),
                    ),
                  ),
                );
              }),
            ],
          );
        }).toList(),
      ),
    );
  }
}

class _TableRowsField extends StatelessWidget {
  const _TableRowsField({
    required this.item,
    required this.value,
    required this.onChanged,
    required this.readOnly,
    this.prefilledRows,
  });

  final ChedGtsItem item;
  final List<Map<String, dynamic>> value;
  final ValueChanged<List<Map<String, dynamic>>> onChanged;
  final bool readOnly;
  final List<dynamic>? prefilledRows;

  @override
  Widget build(BuildContext context) {
    final List<Map<String, dynamic>> rows;
    if (value.isNotEmpty) {
      rows = value;
    } else if (prefilledRows != null && prefilledRows!.isNotEmpty) {
      rows = prefilledRows!
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } else {
      rows = const [];
    }

    final prefilledCount = prefilledRows?.length ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rows.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: PortalTheme.surfaceMuted,
              borderRadius: BorderRadius.circular(PortalTheme.radiusLg),
              border: Border.all(
                color: PortalTheme.border.withValues(alpha: 0.8),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 16,
                  color: PortalTheme.textMuted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    switch (item.id) {
                      'ched_12' =>
                        'No degrees recorded. Tap below to add your degree.',
                      'ched_13' =>
                        'No examinations recorded. If you passed any board or civil service exam, tap below to add.',
                      'ched_15a' =>
                        'No advance studies or trainings recorded. If applicable, tap below to add.',
                      _ => 'No records entered yet.',
                    },
                    style: PortalTheme.meta.copyWith(
                      color: PortalTheme.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        for (var i = 0; i < rows.length; i++) ...[
          _buildRowCard(
            context: context,
            index: i,
            rows: rows,
            prefilledCount: prefilledCount,
          ),
        ],
        if (!readOnly)
          _buildAddButton(rows: rows),
      ],
    );
  }

  Widget _buildRowCard({
    required BuildContext context,
    required int index,
    required List<Map<String, dynamic>> rows,
    required int prefilledCount,
  }) {
    final isQ12Row0 = item.id == 'ched_12' && index == 0;
    final isPastSurveyRow = index < prefilledCount && !isQ12Row0;
    final isRowLocked = readOnly || isQ12Row0 || index < prefilledCount;

    final String title;
    final String statusLabel;
    final IconData icon;

    if (isQ12Row0) {
      title = 'Degree 1';
      statusLabel = 'Official Degree · Read only';
      icon = Icons.school_rounded;
    } else if (isPastSurveyRow) {
      title = switch (item.id) {
        'ched_12' => 'Degree ${index + 1}',
        'ched_13' => 'Examination ${index + 1}',
        'ched_15a' => 'Training / Study ${index + 1}',
        _ => 'Record ${index + 1}',
      };
      statusLabel = 'Previous survey · Read only';
      icon = Icons.history_rounded;
    } else {
      title = switch (item.id) {
        'ched_12' => 'Degree ${index + 1}',
        'ched_13' => 'Examination ${index + 1}',
        'ched_15a' => 'Training / Study ${index + 1}',
        _ => 'Record ${index + 1}',
      };
      statusLabel = 'New entry';
      icon = Icons.edit_note_rounded;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isRowLocked
            ? PortalTheme.surfaceMuted.withValues(alpha: 0.55)
            : PortalTheme.card,
        borderRadius: BorderRadius.circular(PortalTheme.radiusLg),
        border: Border.all(
          color: isRowLocked
              ? PortalTheme.border.withValues(alpha: 0.8)
              : PortalTheme.navy.withValues(alpha: 0.25),
          width: isRowLocked ? 1.0 : 1.2,
        ),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: PortalTheme.navy),
              const SizedBox(width: 8),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: PortalTheme.textPrimary,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: isRowLocked
                      ? PortalTheme.navy.withValues(alpha: 0.07)
                      : const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: isRowLocked
                        ? PortalTheme.navy
                        : const Color(0xFF047857),
                  ),
                ),
              ),
              const Spacer(),
              if (!isRowLocked && !readOnly)
                IconButton(
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: PortalTheme.danger,
                  ),
                  tooltip: 'Remove entry',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  onPressed: () {
                    final next = rows
                        .map((r) => Map<String, dynamic>.from(r))
                        .toList();
                    next.removeAt(index);
                    onChanged(next);
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          ...item.tableColumns.map((col) {
            if (item.id == 'ched_13' && col == 'Date Taken') {
              final val = rows[index][col]?.toString() ?? '';
              DateTime? parsed;
              if (val.isNotEmpty) {
                parsed = DateTime.tryParse(val);
              }
              final label = parsed != null
                  ? DateFormat.yMMMd().format(parsed)
                  : (val.isNotEmpty
                      ? val
                      : (isRowLocked
                          ? 'None recorded'
                          : 'Tap to select date taken'));

              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  onTap: isRowLocked
                      ? null
                      : () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: parsed ?? DateTime.now(),
                            firstDate: DateTime(1970),
                            lastDate: DateTime.now(),
                          );
                          if (picked != null) {
                            final next = rows
                                .map((r) => Map<String, dynamic>.from(r))
                                .toList();
                            next[index][col] =
                                DateFormat('yyyy-MM-dd').format(picked);
                            onChanged(next);
                          }
                        },
                  borderRadius: BorderRadius.circular(PortalTheme.radiusMd),
                  child: InputDecorator(
                    decoration: _portalFieldDecoration(
                      label: 'Date Taken',
                      hint: 'Tap to select date taken',
                      icon: Icons.calendar_today_outlined,
                      readOnly: isRowLocked,
                    ).copyWith(
                      suffixIcon: (val.isNotEmpty && !isRowLocked)
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 18),
                              color: PortalTheme.textSecondary,
                              tooltip: 'Clear date',
                              onPressed: () {
                                final next = rows
                                    .map((r) => Map<String, dynamic>.from(r))
                                    .toList();
                                next[index][col] = '';
                                onChanged(next);
                              },
                            )
                          : null,
                    ),
                    child: Text(
                      label,
                      style: PortalTheme.body.copyWith(
                        color: (parsed != null || val.isNotEmpty)
                            ? PortalTheme.textPrimary
                            : PortalTheme.textMuted,
                      ),
                    ),
                  ),
                ),
              );
            }

            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextFormField(
                key: ValueKey('${item.id}_row_${index}_$col'),
                initialValue: rows[index][col]?.toString() ?? '',
                readOnly: isRowLocked,
                onChanged: isRowLocked
                    ? null
                    : (text) {
                        final next = rows
                            .map((r) => Map<String, dynamic>.from(r))
                            .toList();
                        next[index][col] = text;
                        onChanged(next);
                      },
                decoration: _portalFieldDecoration(
                  label: col,
                  hint: isRowLocked ? null : 'Enter $col',
                  readOnly: isRowLocked,
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildAddButton({required List<Map<String, dynamic>> rows}) {
    final String title;
    final String subtitle;

    switch (item.id) {
      case 'ched_12':
        title = rows.isEmpty ? 'Add degree' : 'Add another degree';
        subtitle =
            'Add a newly earned degree or another applicable educational record.';
        break;
      case 'ched_13':
        title = rows.isEmpty ? 'Add examination' : 'Add another examination';
        subtitle =
            'Add a newly passed examination, civil service, or board license.';
        break;
      case 'ched_15a':
        title = rows.isEmpty
            ? 'Add training or advance study'
            : 'Add another training or advance study';
        subtitle =
            'Add a newly attended training program, seminar, or advance study.';
        break;
      default:
        title = rows.isEmpty ? 'Add row' : 'Add another row';
        subtitle = 'Add an additional entry to this table.';
    }

    return _AddRecordCardButton(
      title: title,
      subtitle: subtitle,
      onTap: () {
        final next = rows
            .map((r) => Map<String, dynamic>.from(r))
            .toList();
        next.add(<String, dynamic>{});
        onChanged(next);
      },
    );
  }
}

class _AddRecordCardButton extends StatelessWidget {
  const _AddRecordCardButton({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(PortalTheme.radiusLg),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: PortalTheme.navy.withValues(alpha: 0.03),
            borderRadius: BorderRadius.circular(PortalTheme.radiusLg),
            border: Border.all(
              color: PortalTheme.navy.withValues(alpha: 0.3),
              width: 1.2,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.add_circle_outline_rounded,
                    size: 19,
                    color: PortalTheme.navy,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: PortalTheme.navy,
                        letterSpacing: -0.1,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                style: PortalTheme.meta.copyWith(
                  fontSize: 12,
                  color: PortalTheme.textSecondary,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Formats a builtin answer for history / admin display.
String formatChedGtsAnswer(ChedGtsItem item, dynamic value) {
  if (value == null) return '—';
  switch (item.type) {
    case ChedGtsFieldType.multi:
      if (value is List) return value.join(', ');
      return value.toString();
    case ChedGtsFieldType.matrix:
      if (value is! Map) return value.toString();
      final parts = <String>[];
      value.forEach((row, cols) {
        if (cols is Map) {
          final checked = cols.entries
              .where((e) => e.value == true)
              .map((e) => e.key.toString())
              .toList();
          if (checked.isNotEmpty) {
            parts.add('$row: ${checked.join(", ")}');
          }
        }
      });
      return parts.isEmpty ? '—' : parts.join(' · ');
    case ChedGtsFieldType.tableRows:
      if (value is! List) return value.toString();
      return value
          .whereType<Map>()
          .map(
            (row) =>
                row.values.where((v) => '$v'.trim().isNotEmpty).join(' | '),
          )
          .where((s) => s.isNotEmpty)
          .join('\n');
    default:
      return value.toString();
  }
}
