import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:alumni_system/core/constants/audience_targeting.dart';
import 'package:alumni_system/core/constants/event_category_constants.dart';
import 'package:alumni_system/core/utils/local_id.dart';
import 'package:alumni_system/core/utils/web_file_upload.dart';
import 'package:alumni_system/features/admin/roster/data/alumni_member_service.dart';
import 'package:alumni_system/features/admin/roster/widgets/alumni_directory_ui.dart';
import 'package:alumni_system/features/events/data/event_service.dart';
import 'package:alumni_system/features/events/models/event_agenda_item.dart';
import 'package:alumni_system/features/events/models/event_model.dart';
import 'package:alumni_system/features/events/widgets/venue_pin_picker_dialog.dart';
import 'package:alumni_system/features/forum/widgets/forum_format_toolbar.dart';
import 'package:alumni_system/features/forum/widgets/forum_rich_text_controller.dart';
import 'package:alumni_system/features/messages/data/image_storage_service.dart';
import 'package:alumni_system/features/admin/events/widgets/admin_event_ui.dart';
import 'package:alumni_system/features/admin/surveys/widgets/admin_form_fields.dart';
import 'package:alumni_system/shared/widgets/admin/admin_buttons.dart';
import 'package:alumni_system/shared/widgets/admin/admin_density.dart';
import 'package:alumni_system/shared/widgets/admin/admin_dialogs.dart';
import 'package:alumni_system/shared/widgets/admin/admin_form_layout.dart';
import 'package:alumni_system/shared/widgets/admin/admin_surface.dart';
import 'package:alumni_system/shared/widgets/admin/admin_theme.dart';

const String _kAudienceAll = '__all__';
const String _kAudienceCustom = '__custom__';

Future<bool?> showAdminEventEditorDialog({
  required BuildContext context,
  AlumniEvent? event,
  DateTime? initialDate,
}) {
  return showAdminDialogSurface<bool>(
    context: context,
    maxWidth: kAdminDialogXl,
    barrierDismissible: false,
    child: AdminEventEditorDialog(event: event, initialDate: initialDate),
  );
}

class AdminEventEditorDialog extends StatefulWidget {
  const AdminEventEditorDialog({
    super.key,
    this.event,
    this.initialDate,
  });

  final AlumniEvent? event;
  final DateTime? initialDate;

  @override
  State<AdminEventEditorDialog> createState() => _AdminEventEditorDialogState();
}

class _AdminEventEditorDialogState extends State<AdminEventEditorDialog> {
  final _eventService = EventService();
  final _memberService = AlumniMemberService();
  final _imageStorage = ImageStorageService();
  final _picker = ImagePicker();

  late final TextEditingController _theme;
  late final TextEditingController _customBatch;
  late final TextEditingController _date;
  late final TextEditingController _venue;
  late final TextEditingController _start;
  late final TextEditingController _end;
  late final ForumRichTextController _description;
  late final FocusNode _descriptionFocus;
  late final TextEditingController _capacity;
  late final TextEditingController _deadline;

  String _category = EventCategoryConstants.other;
  String _coverUrl = '';
  Uint8List? _pendingCoverBytes;
  final List<_AgendaDraft> _agenda = [];
  bool _saving = false;
  bool _uploadingCover = false;
  bool _submitted = false;
  double? _venueLatitude;
  double? _venueLongitude;

  List<String> _rosterYears = const [];
  String _audienceMode = _kAudienceAll;
  String? _audienceError;

  bool get _isEdit => widget.event != null;
  bool get _isDraftEdit => widget.event?.status == 'Draft';
  bool get _hasVenuePin =>
      _venueLatitude != null &&
      _venueLongitude != null &&
      _venueLatitude!.isFinite &&
      _venueLongitude!.isFinite;

  List<String> get _missingRequiredFields {
    final missing = <String>[
      if (_theme.text.trim().isEmpty) 'Theme',
      if (_date.text.trim().isEmpty) 'Event date',
      if (_start.text.trim().isEmpty) 'Start time',
      if (_end.text.trim().isEmpty) 'End time',
      if (_venue.text.trim().isEmpty) 'Venue',
    ];
    if (_audienceMode == _kAudienceCustom) {
      if (_customBatch.text.trim().isEmpty) {
        missing.add('Target audience');
      } else if (_audienceError != null) {
        missing.add('Target audience');
      }
    } else if (_audienceMode != _kAudienceAll &&
        _audienceMode.trim().isEmpty) {
      missing.add('Target audience');
    }
    return missing;
  }

  InputDecoration _compactInputDecoration(
    String label, {
    IconData? icon,
    String? hintText,
    Color fillColor = Colors.white,
  }) {
    final radius = BorderRadius.circular(AdminDirectoryTheme.radiusSm);
    const borderSide = BorderSide(color: AdminColors.border);
    final shape = OutlineInputBorder(
      borderRadius: radius,
      borderSide: borderSide,
    );
    return InputDecoration(
      labelText: label,
      hintText: hintText,
      isDense: true,
      filled: true,
      fillColor: fillColor,
      prefixIcon: icon == null
          ? null
          : Icon(icon, size: 18, color: AdminColors.textSecondary),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: shape,
      enabledBorder: shape,
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: AdminColors.primary, width: 1.4),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    final e = widget.event;
    _theme = TextEditingController(text: e?.theme ?? '');
    _customBatch = TextEditingController();
    final initialDate = e?.date ?? widget.initialDate;
    _date = TextEditingController(
      text: initialDate == null
          ? ''
          : DateFormat('MM/dd/yyyy').format(initialDate),
    );
    _venue = TextEditingController(text: e?.venue ?? '');
    _start = TextEditingController(text: e?.startTime ?? '09:00');
    _end = TextEditingController(text: e?.endTime ?? '17:00');
    _description = ForumRichTextController();
    _descriptionFocus = FocusNode();
    if ((e?.description ?? '').trim().isNotEmpty) {
      _description.loadMarkdown(e!.description);
    }
    _capacity = TextEditingController(
      text: e?.capacity == null ? '' : '${e!.capacity}',
    );
    _deadline = TextEditingController(
      text: e?.registrationDeadline == null
          ? ''
          : DateFormat('MM/dd/yyyy').format(e!.registrationDeadline!),
    );
    _category = e?.category ?? EventCategoryConstants.other;
    _coverUrl = e?.coverImageUrl ?? '';
    _venueLatitude = e?.venueLatitude;
    _venueLongitude = e?.venueLongitude;
    _initAudienceFromEvent(e);
    for (final item in e?.agenda ?? const <EventAgendaItem>[]) {
      _agenda.add(
        _AgendaDraft(
          time: TextEditingController(text: item.time),
          endTime: TextEditingController(text: item.endTime),
          title: TextEditingController(text: item.title),
        ),
      );
    }
    _loadRosterYears();
  }

  void _initAudienceFromEvent(AlumniEvent? e) {
    if (e == null) {
      _audienceMode = _kAudienceAll;
      return;
    }
    final targets = e.targetBatchYears.isNotEmpty
        ? List<String>.from(e.targetBatchYears)
        : AudienceTargeting.expandBatchYearTargets(
            e.batchYear.trim().isEmpty ||
                    e.batchYear.trim().toLowerCase() == 'all batches'
                ? const []
                : [e.batchYear.trim()],
          );
    if (targets.isEmpty) {
      _audienceMode = _kAudienceAll;
      return;
    }
    if (targets.length == 1 && RegExp(r'^\d{4}$').hasMatch(targets.first)) {
      _audienceMode = targets.first;
      return;
    }
    _audienceMode = _kAudienceCustom;
    _customBatch.text = AudienceTargeting.formatBatchYearsForDisplay(targets);
  }

  Future<void> _loadRosterYears() async {
    try {
      final years = await _memberService.getBatchYears();
      if (!mounted) return;
      setState(() {
        _rosterYears = years;
        if (_audienceMode != _kAudienceAll &&
            _audienceMode != _kAudienceCustom &&
            !_rosterYears.contains(_audienceMode)) {
          final year = _audienceMode;
          _audienceMode = _kAudienceCustom;
          if (_customBatch.text.trim().isEmpty) {
            _customBatch.text = year;
          }
        }
      });
    } catch (_) {
      // Roster years stay empty; Custom / All still work.
    }
  }

  @override
  void dispose() {
    _theme.dispose();
    _customBatch.dispose();
    _date.dispose();
    _venue.dispose();
    _start.dispose();
    _end.dispose();
    _description.dispose();
    _descriptionFocus.dispose();
    _capacity.dispose();
    _deadline.dispose();
    for (final a in _agenda) {
      a.dispose();
    }
    super.dispose();
  }

  DateTime _parseDate(String raw) {
    final parts = raw.split('/');
    if (parts.length == 3) {
      return DateTime(
        int.parse(parts[2]),
        int.parse(parts[0]),
        int.parse(parts[1]),
      );
    }
    return DateTime.parse(raw);
  }

  List<String>? _resolveTargetBatchYears() {
    if (_audienceMode == _kAudienceAll) return const [];
    if (_audienceMode == _kAudienceCustom) {
      final text = _customBatch.text.trim();
      if (text.isEmpty) {
        _audienceError = 'Enter a batch year or range';
        return null;
      }
      final err = AudienceTargeting.validateBatchYearInput(text);
      if (err != null) {
        _audienceError = err;
        return null;
      }
      _audienceError = null;
      try {
        return AudienceTargeting.parseBatchYearInput(text);
      } on FormatException catch (e) {
        _audienceError = e.message;
        return null;
      }
    }
    _audienceError = null;
    return [_audienceMode];
  }

  Future<void> _pickCover() async {
    try {
      setState(() => _uploadingCover = true);
      Uint8List? bytes;
      try {
        bytes = await pickFileBytesOnWeb(accept: 'image/*');
      } catch (_) {}
      if (bytes == null) {
        final file = await _picker.pickImage(
          source: ImageSource.gallery,
          maxWidth: 1600,
          imageQuality: 85,
        );
        if (file != null) bytes = await file.readAsBytes();
      }
      if (bytes == null) return;

      var compressed = await FlutterImageCompress.compressWithList(
        bytes,
        minWidth: 1280,
        minHeight: 720,
        quality: 75,
        format: CompressFormat.jpeg,
      );
      if (compressed.length > 700 * 1024) {
        compressed = await FlutterImageCompress.compressWithList(
          compressed,
          quality: 55,
          format: CompressFormat.jpeg,
        );
      }
      setState(() {
        _pendingCoverBytes = compressed;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(eventFriendlyError(e, 'Could not pick cover image.')),
        ),
      );
    } finally {
      if (mounted) setState(() => _uploadingCover = false);
    }
  }

  void _removeCover() {
    setState(() {
      _pendingCoverBytes = null;
      _coverUrl = '';
    });
  }

  Future<void> _pickVenuePin() async {
    final result = await showVenuePinPickerDialog(
      context: context,
      venueLabel: _venue.text.trim(),
      initialLatitude: _venueLatitude,
      initialLongitude: _venueLongitude,
    );
    if (result == null || !mounted) return;
    setState(() {
      _venueLatitude = result.latitude;
      _venueLongitude = result.longitude;
    });
  }

  Future<void> _pickAgendaTime(_AgendaDraft draft, {required bool end}) async {
    final controller = end ? draft.endTime : draft.time;
    final parsed = _tryParseTimeOfDay(controller.text);
    final picked = await DirectoryDateTimePickers.pickTime(
      context,
      initialTime: parsed ?? const TimeOfDay(hour: 9, minute: 0),
      helpText: end ? 'End time' : 'Start time',
    );
    if (picked == null || !mounted) return;
    setState(() {
      controller.text = _formatHm(picked);
    });
  }

  TimeOfDay? _tryParseTimeOfDay(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final hm = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(text);
    if (hm != null) {
      final h = int.parse(hm.group(1)!);
      final m = int.parse(hm.group(2)!);
      if (h >= 0 && h < 24 && m >= 0 && m < 60) {
        return TimeOfDay(hour: h, minute: m);
      }
    }
    try {
      final dt = DateFormat.jm().parse(text);
      return TimeOfDay(hour: dt.hour, minute: dt.minute);
    } catch (_) {
      return null;
    }
  }

  String _formatHm(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  Future<void> _save({required bool publish}) async {
    final targets = _resolveTargetBatchYears();
    if (_missingRequiredFields.isNotEmpty || targets == null) {
      setState(() => _submitted = true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fill all required fields')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final id = widget.event?.id ?? LocalId.generate();
      var cover = _coverUrl;
      if (_pendingCoverBytes != null) {
        cover = await _imageStorage.uploadEventCoverImage(
          eventId: id,
          bytes: _pendingCoverBytes!,
        );
      } else if (_coverUrl.isEmpty && widget.event?.hasCoverImage == true) {
        await _imageStorage.deleteEventCoverImage(id);
      }

      final capacityText = _capacity.text.trim();
      final capacity = capacityText.isEmpty ? null : int.tryParse(capacityText);
      final deadlineText = _deadline.text.trim();
      final deadline =
          deadlineText.isEmpty ? null : _parseDate(deadlineText);

      final agenda = _agenda
          .map(
            (a) => EventAgendaItem(
              time: a.time.text.trim(),
              endTime: a.endTime.text.trim(),
              title: a.title.text.trim(),
            ),
          )
          .where((a) => a.title.isNotEmpty)
          .toList();

      final label = targets.isEmpty
          ? ''
          : AudienceTargeting.formatBatchYearsForDisplay(targets);

      String status;
      if (publish) {
        status = 'Active';
      } else if (_isEdit) {
        status = widget.event!.status;
      } else {
        status = 'Draft';
      }

      final event = AlumniEvent(
        id: id,
        theme: _theme.text.trim(),
        batchYear: label,
        targetBatchYears: targets,
        date: _parseDate(_date.text.trim()),
        venue: _venue.text.trim(),
        status: status,
        comments: widget.event?.comments ?? 0,
        startTime: _start.text.trim(),
        endTime: _end.text.trim(),
        description: _description.markdown.trim(),
        createdAt: widget.event?.createdAt,
        coverImageUrl: cover,
        category: _category,
        capacity: capacity,
        registrationDeadline: deadline,
        agenda: agenda,
        viewsCount: widget.event?.viewsCount ?? 0,
        cancelled: widget.event?.cancelled ?? false,
        venueLatitude: _venueLatitude,
        venueLongitude: _venueLongitude,
      );

      if (_isEdit) {
        await _eventService.updateEvent(event);
        if (publish && widget.event!.status == 'Draft' && status == 'Active') {
          // updateEvent already wrote Active; notifications fire on status change.
        }
      } else {
        await _eventService.addEvent(event);
      }

      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            eventFriendlyError(e, 'Could not save event. Please try again.'),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _audienceField() {
    final items = <DropdownMenuItem<String>>[
      const DropdownMenuItem(
        value: _kAudienceAll,
        child: Text('All batches', overflow: TextOverflow.ellipsis),
      ),
      for (final year in _rosterYears)
        DropdownMenuItem(
          value: year,
          child: Text(year, overflow: TextOverflow.ellipsis),
        ),
      const DropdownMenuItem(
        value: _kAudienceCustom,
        child: Text('Custom…', overflow: TextOverflow.ellipsis),
      ),
    ];
    final value = items.any((i) => i.value == _audienceMode)
        ? _audienceMode
        : _kAudienceCustom;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey('audience-$value-${_rosterYears.length}'),
          initialValue: value,
          isExpanded: true,
          decoration: DirectoryFilterField.decoration(
            label: 'Target audience *',
            fillColor: Colors.white,
          ).copyWith(
            prefixIcon: const Icon(
              Icons.groups_outlined,
              size: 18,
              color: AdminColors.textSecondary,
            ),
          ),
          borderRadius: BorderRadius.circular(AdminDirectoryTheme.radiusSm),
          dropdownColor: Colors.white,
          items: items,
          onChanged: (v) {
            if (v == null) return;
            setState(() {
              _audienceMode = v;
              _audienceError = null;
              if (v != _kAudienceCustom) _customBatch.clear();
            });
          },
        ),
        if (_audienceMode == _kAudienceCustom) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _customBatch,
            onChanged: (_) {
              setState(() {
                _audienceError = AudienceTargeting.validateBatchYearInput(
                  _customBatch.text,
                );
              });
            },
            decoration: _compactInputDecoration(
              'Custom batches',
              hintText: 'e.g. 2020-2027 or 2024, 2025',
              icon: Icons.edit_calendar_outlined,
            ).copyWith(
              errorText: _submitted ? _audienceError : null,
            ),
          ),
        ],
      ],
    );
  }

  Widget _agendaTimeButton({
    required String label,
    required TextEditingController controller,
    required VoidCallback onPick,
    required VoidCallback? onClear,
  }) {
    final hasValue = controller.text.trim().isNotEmpty;
    return InkWell(
      onTap: onPick,
      borderRadius: BorderRadius.circular(AdminDirectoryTheme.radiusSm),
      child: InputDecorator(
        decoration: _compactInputDecoration(label).copyWith(
          suffixIcon: hasValue && onClear != null
              ? IconButton(
                  tooltip: 'Clear',
                  visualDensity: VisualDensity.compact,
                  onPressed: onClear,
                  icon: const Icon(Icons.close, size: 16),
                )
              : const Icon(Icons.access_time, size: 18),
        ),
        child: Text(
          hasValue ? controller.text.trim() : 'Select',
          style: TextStyle(
            fontSize: 13,
            color: hasValue
                ? AdminColors.textPrimary
                : AdminColors.textSecondary,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
          child: AdminModalHeader(
            title: _isEdit ? 'Edit event' : 'New event',
            subtitle: _isEdit
                ? 'Update schedule, venue, and details'
                : 'Save as draft or publish when ready',
            icon: _isEdit ? Icons.edit_calendar_outlined : Icons.event_outlined,
            onClose: _saving ? null : () => Navigator.pop(context, false),
          ),
        ),
        AnimatedBuilder(
          animation: Listenable.merge([
            _theme,
            _customBatch,
            _date,
            _start,
            _end,
            _venue,
          ]),
          builder: (context, _) {
            final missing =
                _submitted ? _missingRequiredFields : const <String>[];
            if (missing.isEmpty) return const SizedBox.shrink();
            return Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              decoration: const BoxDecoration(
                color: Color(0xFFFEF2F2),
                border: Border(
                  top: BorderSide(color: Color(0xFFFECACA)),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.error_outline,
                    size: 16,
                    color: Color(0xFFB91C1C),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Required before saving: ${missing.join(', ')}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF991B1B),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const Divider(height: 1),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AdminDensity.formSectionPadding),
            child: Column(
              children: [
                AdminFormSection(
                  title: 'Basic information',
                  subtitle: 'Title, audience batch, and category',
                  child: Column(
                    children: [
                      adminFormField(
                        context,
                        'Event theme *',
                        _theme,
                        'Enter event title',
                        icon: Icons.event,
                      ),
                      const SizedBox(height: 12),
                      AdminFormRow(
                        breakpoint: 520,
                        children: [
                          _audienceField(),
                          DropdownButtonFormField<String>(
                            initialValue: _category,
                            isExpanded: true,
                            decoration: DirectoryFilterField.decoration(
                              label: 'Category',
                              fillColor: Colors.white,
                            ).copyWith(
                              prefixIcon: const Icon(
                                Icons.category_outlined,
                                size: 18,
                                color: AdminColors.textSecondary,
                              ),
                            ),
                            borderRadius: BorderRadius.circular(
                              AdminDirectoryTheme.radiusSm,
                            ),
                            dropdownColor: Colors.white,
                            items: EventCategoryConstants.all
                                .map(
                                  (c) => DropdownMenuItem(
                                    value: c,
                                    child: Text(
                                      c,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setState(() => _category = v);
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Description',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AdminColors.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      ForumFormatToolbar(
                        controller: _description,
                        focusNode: _descriptionFocus,
                        enabled: !_saving,
                        fullWidth: true,
                        borderRadius: AdminDirectoryTheme.radiusSm,
                      ),
                      const SizedBox(height: 8),
                      CallbackShortcuts(
                        bindings: {
                          for (final ctrl in [true, false]) ...{
                            SingleActivator(
                              LogicalKeyboardKey.keyB,
                              control: ctrl,
                              meta: !ctrl,
                            ): () => _description.toggle(ForumInline.bold),
                            SingleActivator(
                              LogicalKeyboardKey.keyI,
                              control: ctrl,
                              meta: !ctrl,
                            ): () => _description.toggle(ForumInline.italic),
                          },
                        },
                        child: TextField(
                          controller: _description,
                          focusNode: _descriptionFocus,
                          minLines: 4,
                          maxLines: 10,
                          decoration: _compactInputDecoration(
                            'Description',
                            hintText:
                                'Optional overview. Use the toolbar for '
                                'formatting; links stay clickable.',
                          ).copyWith(
                            // External label above; keep the field chrome clean.
                            labelText: null,
                            floatingLabelBehavior: FloatingLabelBehavior.never,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                AdminFormSection(
                  title: 'Schedule',
                  child: AdminFormRow(
                    breakpoint: 520,
                    children: [
                      adminFormField(
                        context,
                        'Event date *',
                        _date,
                        'MM/DD/YYYY',
                        isDate: true,
                        icon: Icons.calendar_today,
                      ),
                      adminFormField(
                        context,
                        'Start *',
                        _start,
                        'HH:mm',
                        isTime: true,
                        icon: Icons.access_time,
                      ),
                      adminFormField(
                        context,
                        'End *',
                        _end,
                        'HH:mm',
                        isTime: true,
                        icon: Icons.access_time,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                AdminFormSection(
                  title: 'Venue',
                  subtitle:
                      'Type a readable place name, then optionally pin the exact spot on the map.',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      adminFormField(
                        context,
                        'Venue *',
                        _venue,
                        'Location or address',
                        icon: Icons.location_on,
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _pickVenuePin,
                              style: AdminButtonStyles.outlined(),
                              icon: Icon(
                                _hasVenuePin
                                    ? Icons.edit_location_alt_outlined
                                    : Icons.add_location_alt_outlined,
                                size: 18,
                              ),
                              label: Text(
                                _hasVenuePin
                                    ? 'Edit map pin'
                                    : 'Pin on map',
                              ),
                            ),
                          ),
                          if (_hasVenuePin) ...[
                            const SizedBox(width: 8),
                            IconButton(
                              tooltip: 'Clear map pin',
                              style: AdminDensity.iconButtonStyle(
                                foregroundColor: AdminColors.textSecondary,
                              ),
                              onPressed: () => setState(() {
                                _venueLatitude = null;
                                _venueLongitude = null;
                              }),
                              icon: const Icon(Icons.close),
                            ),
                          ],
                        ],
                      ),
                      if (_hasVenuePin)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFECFDF5),
                              borderRadius: BorderRadius.circular(
                                AdminSurfaces.radiusSm,
                              ),
                              border: Border.all(
                                color: const Color(0xFFA7F3D0),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.check_circle_outline,
                                  size: 16,
                                  color: Color(0xFF047857),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Venue pin saved: ${_venueLatitude!.toStringAsFixed(5)}, '
                                    '${_venueLongitude!.toStringAsFixed(5)}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF047857),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                AdminFormSection(
                  title: 'Cover image',
                  subtitle: 'One image. Compressed automatically on save.',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AspectRatio(
                        aspectRatio: 16 / 7,
                        child: Material(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(
                            AdminSurfaces.radiusMd,
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(
                              AdminSurfaces.radiusMd,
                            ),
                            onTap: _uploadingCover ? null : _pickCover,
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(
                                  AdminSurfaces.radiusMd,
                                ),
                                border: Border.all(color: AdminColors.border),
                                image: _pendingCoverBytes != null
                                    ? DecorationImage(
                                        image: MemoryImage(_pendingCoverBytes!),
                                        fit: BoxFit.cover,
                                      )
                                    : (_coverUrl.isNotEmpty
                                        ? DecorationImage(
                                            image: NetworkImage(_coverUrl),
                                            fit: BoxFit.cover,
                                          )
                                        : null),
                              ),
                              child: _pendingCoverBytes == null &&
                                      _coverUrl.isEmpty
                                  ? Center(
                                      child: Padding(
                                        padding: const EdgeInsets.all(16),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.add_photo_alternate_outlined,
                                              size: 28,
                                              color: AdminColors.primary
                                                  .withValues(alpha: 0.72),
                                            ),
                                            const SizedBox(height: 6),
                                            const Text(
                                              'Add event cover image',
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                                color: AdminColors.textPrimary,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            const Text(
                                              'Click to browse · recommended 16:9 landscape',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color:
                                                    AdminColors.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    )
                                  : null,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _uploadingCover ? null : _pickCover,
                            style: AdminButtonStyles.outlined(),
                            icon: _uploadingCover
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.upload, size: 18),
                            label: Text(
                              _coverUrl.isEmpty && _pendingCoverBytes == null
                                  ? 'Upload cover'
                                  : 'Replace',
                            ),
                          ),
                          if (_coverUrl.isNotEmpty ||
                              _pendingCoverBytes != null)
                            TextButton.icon(
                              onPressed: _removeCover,
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFFB91C1C),
                                minimumSize: const Size(
                                  0,
                                  AdminDensity.buttonHeight,
                                ),
                              ),
                              icon: const Icon(Icons.delete_outline, size: 18),
                              label: const Text('Remove'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                AdminFormSection(
                  title: 'Capacity & registration',
                  child: AdminFormRow(
                    breakpoint: 520,
                    children: [
                      adminFormField(
                        context,
                        'Capacity',
                        _capacity,
                        'Optional seat limit',
                        icon: Icons.event_seat,
                      ),
                      adminFormField(
                        context,
                        'Registration deadline',
                        _deadline,
                        'MM/DD/YYYY',
                        isDate: true,
                        icon: Icons.timer_outlined,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                AdminFormSection(
                  title: 'Agenda',
                  subtitle:
                      'Optional timed program items. End time is optional.',
                  child: Column(
                    children: [
                      for (var i = 0; i < _agenda.length; i++) ...[
                        Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: _agendaTimeButton(
                                    label: 'Start',
                                    controller: _agenda[i].time,
                                    onPick: () => _pickAgendaTime(
                                      _agenda[i],
                                      end: false,
                                    ),
                                    onClear: null,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _agendaTimeButton(
                                    label: 'End (optional)',
                                    controller: _agenda[i].endTime,
                                    onPick: () => _pickAgendaTime(
                                      _agenda[i],
                                      end: true,
                                    ),
                                    onClear: () => setState(
                                      () => _agenda[i].endTime.clear(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                IconButton(
                                  tooltip: 'Remove',
                                  style: AdminDensity.iconButtonStyle(
                                    foregroundColor: AdminColors.textSecondary,
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      _agenda[i].dispose();
                                      _agenda.removeAt(i);
                                    });
                                  },
                                  icon: const Icon(Icons.close, size: 18),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _agenda[i].title,
                              decoration: _compactInputDecoration(
                                'Item',
                                hintText: 'Session title',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                      ],
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          style: AdminButtonStyles.ghost(),
                          onPressed: () {
                            setState(() {
                              _agenda.add(
                                _AgendaDraft(
                                  time: TextEditingController(),
                                  endTime: TextEditingController(),
                                  title: TextEditingController(),
                                ),
                              );
                            });
                          },
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Add agenda item'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        AdminFormActionsBar(
          leading: [
            OutlinedButton(
              onPressed: _saving ? null : () => Navigator.pop(context, false),
              style: AdminButtonStyles.outlined(),
              child: const Text('Cancel'),
            ),
          ],
          actions: [
            if (!_isEdit || _isDraftEdit)
              OutlinedButton.icon(
                onPressed: _saving ? null : () => _save(publish: false),
                icon: const Icon(Icons.edit_note_outlined, size: 18),
                label: Text(_isEdit ? 'Save draft' : 'Save draft'),
                style: AdminButtonStyles.outlined(),
              ),
            if (_isEdit && !_isDraftEdit)
              FilledButton.icon(
                onPressed: _saving ? null : () => _save(publish: false),
                icon: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.save_outlined, size: 18),
                label: const Text('Save'),
                style: AdminButtonStyles.filled(),
              ),
            if (!_isEdit || _isDraftEdit)
              FilledButton.icon(
                onPressed: _saving ? null : () => _save(publish: true),
                icon: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.publish_outlined, size: 18),
                label: const Text('Publish'),
                style: AdminButtonStyles.filled(),
              ),
          ],
        ),
      ],
    );
  }
}

class _AgendaDraft {
  _AgendaDraft({
    required this.time,
    required this.endTime,
    required this.title,
  });
  final TextEditingController time;
  final TextEditingController endTime;
  final TextEditingController title;
  void dispose() {
    time.dispose();
    endTime.dispose();
    title.dispose();
  }
}
