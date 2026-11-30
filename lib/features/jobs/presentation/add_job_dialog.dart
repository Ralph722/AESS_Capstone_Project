import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:alumni_system/core/constants/course_constants.dart';
import 'package:alumni_system/core/services/app_session.dart';
import 'package:alumni_system/core/utils/app_image.dart';
import 'package:alumni_system/core/utils/local_id.dart';
import 'package:alumni_system/features/admin/roster/widgets/alumni_directory_ui.dart';
import 'package:alumni_system/features/forum/widgets/forum_format_toolbar.dart';
import 'package:alumni_system/features/forum/widgets/forum_rich_text_controller.dart';
import 'package:alumni_system/features/jobs/data/job_service.dart';
import 'package:alumni_system/features/jobs/models/job_category_constants.dart';
import 'package:alumni_system/features/jobs/models/job_posting_model.dart';
import 'package:alumni_system/features/messages/data/image_storage_service.dart';
import 'package:alumni_system/shared/widgets/admin/admin_buttons.dart';
import 'package:alumni_system/shared/widgets/admin/admin_density.dart';
import 'package:alumni_system/shared/widgets/admin/admin_dialogs.dart';
import 'package:alumni_system/shared/widgets/admin/admin_form_layout.dart';
import 'package:alumni_system/shared/widgets/admin/admin_theme.dart';

class AddJobDialog extends StatefulWidget {
  final JobPosting? job;
  final Function(JobPosting)? onJobAdded;
  final Function(JobPosting)? onJobUpdated;

  /// Optional override for widget tests.
  final JobService? service;

  /// Optional date picker override for widget tests.
  final Future<DateTime?> Function()? deadlinePicker;

  const AddJobDialog({
    super.key,
    this.job,
    this.onJobAdded,
    this.onJobUpdated,
    this.service,
    this.deadlinePicker,
  });

  @override
  State<AddJobDialog> createState() => _AddJobDialogState();
}

class _AddJobDialogState extends State<AddJobDialog> {
  final _formKey = GlobalKey<FormState>();
  final _companyNameController = TextEditingController();
  final _jobTitleController = TextEditingController();
  final _locationController = TextEditingController();
  final _salaryRangeController = TextEditingController();
  late final ForumRichTextController _descriptionController;
  final _descriptionFocus = FocusNode();
  final _requirementsController = TextEditingController();
  final _benefitsController = TextEditingController();
  final _contactEmailController = TextEditingController();
  final _applicationUrlController = TextEditingController();
  late final TextEditingController _deadlineController;

  final _picker = ImagePicker();
  final _imageStorage = ImageStorageService();

  String _selectedJobType = 'Full-time';
  String _selectedExperienceLevel = 'Mid-level';
  String _selectedCategory = JobCategoryConstants.others;
  bool _isRemote = false;
  DateTime? _applicationDeadline;
  String _companyLogoUrl = '';
  Uint8List? _pendingLogoBytes;
  String _coverUrl = '';
  Uint8List? _pendingCoverBytes;
  bool _coverRemoved = false;
  final Set<String> _targetPrograms = {};
  bool _saving = false;

  bool get _isEditing => widget.job != null;
  bool get _isDraftEdit =>
      !_isEditing || (widget.job?.status ?? 'draft') == 'draft';

  @override
  void initState() {
    super.initState();
    _descriptionController = ForumRichTextController();
    _deadlineController = TextEditingController();
    if (widget.job != null) _populateForm(widget.job!);
  }

  @override
  void dispose() {
    _companyNameController.dispose();
    _jobTitleController.dispose();
    _locationController.dispose();
    _salaryRangeController.dispose();
    _descriptionController.dispose();
    _descriptionFocus.dispose();
    _requirementsController.dispose();
    _benefitsController.dispose();
    _contactEmailController.dispose();
    _applicationUrlController.dispose();
    _deadlineController.dispose();
    super.dispose();
  }

  String _formatDeadline(DateTime deadline) =>
      DirectoryDateTimePickers.formatDate(deadline);

  void _populateForm(JobPosting job) {
    _companyNameController.text = job.companyName;
    _jobTitleController.text = job.jobTitle;
    _locationController.text = job.location;
    _salaryRangeController.text =
        _SalaryThousandsFormatter.format(job.salaryRange);
    _descriptionController.loadMarkdown(job.description);
    _requirementsController.text = job.requirements.join('\n');
    _benefitsController.text = job.benefits.join('\n');
    _contactEmailController.text = job.contactEmail;
    _applicationUrlController.text = job.applicationUrl;
    _selectedJobType = job.jobType.isNotEmpty ? job.jobType : 'Full-time';
    _selectedExperienceLevel = job.experienceLevel.isNotEmpty
        ? job.experienceLevel
        : 'Mid-level';
    _selectedCategory = JobCategoryConstants.normalize(job.category);
    _isRemote = job.isRemote;
    _applicationDeadline = job.applicationDeadline;
    _deadlineController.text = _formatDeadline(job.applicationDeadline);
    _companyLogoUrl = job.companyLogo;
    _coverUrl = job.coverImage;
    _targetPrograms
      ..clear()
      ..addAll(job.targetPrograms);
  }

  Future<void> _pickLogo() async {
    try {
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1200,
        imageQuality: 88,
      );
      if (file == null) return;
      var bytes = await file.readAsBytes();
      var compressed = await FlutterImageCompress.compressWithList(
        bytes,
        minWidth: 512,
        minHeight: 512,
        quality: 82,
        format: CompressFormat.jpeg,
      );
      if (compressed.length > 700 * 1024) {
        compressed = await FlutterImageCompress.compressWithList(
          compressed,
          minWidth: 400,
          minHeight: 400,
          quality: 70,
          format: CompressFormat.jpeg,
        );
      }
      if (!mounted) return;
      setState(() {
        _pendingLogoBytes = compressed;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not pick logo: $e')));
    }
  }

  Future<void> _pickCover() async {
    try {
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 2400,
        imageQuality: 90,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      var compressed = await FlutterImageCompress.compressWithList(
        bytes,
        minWidth: 1280,
        minHeight: 720,
        quality: 75,
        format: CompressFormat.jpeg,
      );
      if (compressed.length > ImageStorageService.maxUploadBytes) {
        compressed = await FlutterImageCompress.compressWithList(
          compressed,
          quality: 55,
          format: CompressFormat.jpeg,
        );
      }
      if (!mounted) return;
      setState(() {
        _pendingCoverBytes = compressed;
        _coverRemoved = false;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not pick cover photo: $e')));
    }
  }

  bool get _hasCover => _pendingCoverBytes != null || _coverUrl.isNotEmpty;

  Future<void> _pickDeadline() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final initial = _applicationDeadline == null ||
            _applicationDeadline!.isBefore(today)
        ? today
        : _applicationDeadline!;
    final DateTime? picked;
    if (widget.deadlinePicker != null) {
      picked = await widget.deadlinePicker!();
    } else {
      picked = await DirectoryDateTimePickers.pickDate(
        context,
        initialDate: initial,
        firstDate: today,
        lastDate: DateTime(today.year + 5),
        helpText: 'Application deadline',
      );
    }
    if (picked == null) return;
    if (!mounted) return;
    final deadline = picked;
    setState(() {
      _applicationDeadline = deadline;
      _deadlineController.text = _formatDeadline(deadline);
    });
  }

  String? _validateEmail(String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return 'Required';
    final ok = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t);
    if (!ok) return 'Enter a valid email';
    return null;
  }

  String? _validateUrl(String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return null;
    final uri = Uri.tryParse(t);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return 'Use http:// or https:// URL';
    }
    return null;
  }

  String _friendlyError(Object error, String fallback) {
    var text = '$error';
    while (text.startsWith('Exception: ')) {
      text = text.substring('Exception: '.length);
    }
    text = text.trim();
    final technical =
        text.isEmpty ||
        text.startsWith('Error ') ||
        text.contains('Exception') ||
        text.contains('Postgrest') ||
        text.contains('SocketException') ||
        text.length > 160;
    return technical ? fallback : text;
  }

  Future<void> _save({required bool publish}) async {
    if (!_formKey.currentState!.validate() || _saving) return;
    if (_applicationDeadline == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Application deadline is required'),
            backgroundColor: AdminColors.danger,
          ),
        );
      return;
    }
    if (_descriptionController.markdown.trim().isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Description is required'),
            backgroundColor: AdminColors.danger,
          ),
        );
      return;
    }
    setState(() => _saving = true);

    final jobId = widget.job?.id ?? LocalId.generate();
    var logoUrl = _companyLogoUrl;

    // Create/draft: Publish → active, Save draft → draft.
    // Editing a live job: Save keeps status; Publish forces active.
    final resolvedStatus = (_isEditing && !_isDraftEdit)
        ? (publish ? 'active' : (widget.job?.status ?? 'active'))
        : (publish ? 'active' : 'draft');

    try {
      if (_pendingLogoBytes != null) {
        logoUrl = await _imageStorage.uploadJobCompanyLogo(
          jobId: jobId,
          bytes: _pendingLogoBytes!,
        );
      }
      var coverUrl = _coverUrl;
      if (_pendingCoverBytes != null) {
        coverUrl = await _imageStorage.uploadJobCoverImage(
          jobId: jobId,
          bytes: _pendingCoverBytes!,
        );
      } else if (_coverRemoved) {
        coverUrl = '';
        await _imageStorage.deleteJobCoverImage(jobId);
      }

      final posting = JobPosting(
        id: jobId,
        companyName: _companyNameController.text.trim(),
        companyLogo: logoUrl,
        coverImage: coverUrl,
        jobTitle: _jobTitleController.text.trim(),
        jobType: _selectedJobType,
        location: _locationController.text.trim(),
        salaryRange: _salaryRangeController.text.trim(),
        description: _descriptionController.markdown.trim(),
        requirements: _requirementsController.text
            .split('\n')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
        benefits: _benefitsController.text
            .split('\n')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
        postedDate: widget.job?.postedDate ?? DateTime.now(),
        applicationDeadline: _applicationDeadline!,
        contactEmail: _contactEmailController.text.trim(),
        applicationMethod: 'email',
        isActive: resolvedStatus == 'active',
        views: widget.job?.views ?? 0,
        applications: widget.job?.applications ?? 0,
        adminId: AppSession.userId ?? 'admin',
        isRemote: _isRemote,
        experienceLevel: _selectedExperienceLevel,
        status: resolvedStatus,
        category: _selectedCategory,
        targetPrograms: _targetPrograms.toList()..sort(),
        applicationUrl: _applicationUrlController.text.trim(),
      );

      // Alumni notices come from the jobs table trigger (notify_job_changes)
      // only when status is active — drafts do not notify.
      final service = widget.service ?? JobService();
      if (_isEditing) {
        await service.updateJobPosting(posting);
        widget.onJobUpdated?.call(posting);
      } else {
        await service.addJobPosting(posting);
        widget.onJobAdded?.call(posting);
      }

      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context, true);
      final message = publish
          ? (_isEditing ? 'Job published' : 'Job published')
          : (_isEditing && !_isDraftEdit
              ? 'Job updated'
              : 'Job saved as draft');
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              _friendlyError(e, 'Could not save this job posting.'),
            ),
            backgroundColor: AdminColors.danger,
          ),
        );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  InputDecoration _fieldDecoration({
    required String label,
    String? hint,
    bool alignLabelWithHint = false,
    Widget? suffixIcon,
  }) {
    return DirectoryFilterField.decoration(
      label: label,
      fillColor: Colors.white,
    ).copyWith(
      hintText: hint,
      alignLabelWithHint: alignLabelWithHint,
      suffixIcon: suffixIcon,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
            child: AdminModalHeader(
              title: _isEditing ? 'Edit job' : 'New job',
              subtitle: _isEditing
                  ? (_isDraftEdit
                      ? 'Save as draft or publish when ready'
                      : 'Update posting details and targeting')
                  : 'Save as draft or publish when ready',
              icon: _isEditing
                  ? Icons.edit_outlined
                  : Icons.work_outline_rounded,
              onClose: _saving ? null : () => Navigator.pop(context, false),
            ),
          ),
          const Divider(height: 1, color: AdminColors.border),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AdminDensity.formSectionPadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AdminFormSection(
                    title: 'General',
                    subtitle: 'Role basics alumni will scan first',
                    child: Column(
                      children: [
                        TextFormField(
                          controller: _jobTitleController,
                          decoration: _fieldDecoration(label: 'Job title *'),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Required'
                              : null,
                        ),
                        const SizedBox(height: AdminDensity.space2),
                        AdminFormRow(
                          children: [
                            DropdownButtonFormField<String>(
                              // ignore: deprecated_member_use
                              value: _selectedCategory,
                              isExpanded: true,
                              borderRadius: BorderRadius.circular(
                                AdminDirectoryTheme.radiusSm,
                              ),
                              dropdownColor: Colors.white,
                              decoration: DirectoryFilterField.decoration(
                                label: 'Category',
                                fillColor: Colors.white,
                              ),
                              items: JobCategoryConstants.all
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
                              onChanged: (v) => setState(
                                () => _selectedCategory =
                                    v ?? JobCategoryConstants.others,
                              ),
                            ),
                            DropdownButtonFormField<String>(
                              // ignore: deprecated_member_use
                              value: _selectedJobType,
                              isExpanded: true,
                              borderRadius: BorderRadius.circular(
                                AdminDirectoryTheme.radiusSm,
                              ),
                              dropdownColor: Colors.white,
                              decoration: DirectoryFilterField.decoration(
                                label: 'Job type',
                                fillColor: Colors.white,
                              ),
                              items: JobCategoryConstants.jobTypes
                                  .map(
                                    (t) => DropdownMenuItem(
                                      value: t,
                                      child: Text(
                                        t,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) => setState(
                                () => _selectedJobType = v ?? 'Full-time',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AdminDensity.space2),
                        AdminFormRow(
                          children: [
                            DropdownButtonFormField<String>(
                              // ignore: deprecated_member_use
                              value: _selectedExperienceLevel,
                              isExpanded: true,
                              borderRadius: BorderRadius.circular(
                                AdminDirectoryTheme.radiusSm,
                              ),
                              dropdownColor: Colors.white,
                              decoration: DirectoryFilterField.decoration(
                                label: 'Experience',
                                fillColor: Colors.white,
                              ),
                              items: JobCategoryConstants.experienceLevels
                                  .map(
                                    (t) => DropdownMenuItem(
                                      value: t,
                                      child: Text(
                                        t,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) => setState(
                                () =>
                                    _selectedExperienceLevel = v ?? 'Mid-level',
                              ),
                            ),
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Remote work'),
                              value: _isRemote,
                              onChanged: (v) =>
                                  setState(() => _isRemote = v ?? false),
                              controlAffinity: ListTileControlAffinity.leading,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  AdminFormSection(
                    title: 'Company',
                    subtitle: 'Employer identity, logo and cover photo',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextFormField(
                          controller: _companyNameController,
                          decoration:
                              _fieldDecoration(label: 'Company name *'),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Required'
                              : null,
                        ),
                        const SizedBox(height: AdminDensity.space2),
                        Row(
                          children: [
                            _logoPreview(),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: _saving ? null : _pickLogo,
                                    style: AdminButtonStyles.outlined(),
                                    icon: const Icon(
                                      Icons.upload_outlined,
                                      size: 18,
                                    ),
                                    label: Text(
                                      _pendingLogoBytes != null ||
                                              _companyLogoUrl.isNotEmpty
                                          ? 'Replace logo'
                                          : 'Upload logo',
                                    ),
                                  ),
                                  if (_pendingLogoBytes != null ||
                                      _companyLogoUrl.isNotEmpty)
                                    TextButton(
                                      onPressed: _saving
                                          ? null
                                          : () => setState(() {
                                              _pendingLogoBytes = null;
                                              _companyLogoUrl = '';
                                            }),
                                      child: const Text('Remove'),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AdminDensity.space3),
                        Text(
                          'Cover photo (optional)',
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'A wide photo shown at the top of the job details. '
                          'Alumni can view and download it.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: AdminDensity.space2),
                        _coverPreview(),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _saving ? null : _pickCover,
                              style: AdminButtonStyles.outlined(),
                              icon: const Icon(Icons.image_outlined, size: 18),
                              label: Text(
                                _hasCover
                                    ? 'Replace cover photo'
                                    : 'Upload cover photo',
                              ),
                            ),
                            if (_hasCover)
                              TextButton(
                                onPressed: _saving
                                    ? null
                                    : () => setState(() {
                                        _pendingCoverBytes = null;
                                        _coverUrl = '';
                                        _coverRemoved = true;
                                      }),
                                child: const Text('Remove'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  AdminFormSection(
                    title: 'Job details',
                    subtitle: 'Location, pay, deadline, and role summary',
                    child: Column(
                      children: [
                        AdminFormRow(
                          children: [
                            TextFormField(
                              controller: _locationController,
                              decoration:
                                  _fieldDecoration(label: 'Location *'),
                              validator: (v) => (v == null || v.trim().isEmpty)
                                  ? 'Required'
                                  : null,
                            ),
                            TextFormField(
                              controller: _salaryRangeController,
                              keyboardType: TextInputType.text,
                              inputFormatters: const [
                                _SalaryThousandsFormatter(),
                              ],
                              decoration: _fieldDecoration(
                                label: 'Salary range *',
                                hint: 'e.g., 50,000 - 80,000',
                              ),
                              validator: (v) => (v == null || v.trim().isEmpty)
                                  ? 'Required'
                                  : null,
                            ),
                          ],
                        ),
                        const SizedBox(height: AdminDensity.space2),
                        TextFormField(
                          controller: _deadlineController,
                          readOnly: true,
                          onTap: _saving ? null : _pickDeadline,
                          mouseCursor: SystemMouseCursors.click,
                          decoration: _fieldDecoration(
                            label: 'Application deadline *',
                            hint: 'Select deadline',
                            suffixIcon: IconButton(
                              tooltip: 'Pick deadline',
                              onPressed: _saving ? null : _pickDeadline,
                              icon: const Icon(
                                Icons.calendar_month_rounded,
                                size: 20,
                              ),
                            ),
                          ),
                          validator: (_) => _applicationDeadline == null
                              ? 'Required'
                              : null,
                        ),
                        const SizedBox(height: AdminDensity.space2),
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Description *',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AdminColors.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        ForumFormatToolbar(
                          controller: _descriptionController,
                          focusNode: _descriptionFocus,
                          enabled: !_saving,
                          fullWidth: true,
                          adminStyle: true,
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
                              ): () => _descriptionController
                                  .toggle(ForumInline.bold),
                              SingleActivator(
                                LogicalKeyboardKey.keyI,
                                control: ctrl,
                                meta: !ctrl,
                              ): () => _descriptionController
                                  .toggle(ForumInline.italic),
                            },
                          },
                          child: TextFormField(
                            controller: _descriptionController,
                            focusNode: _descriptionFocus,
                            minLines: 4,
                            maxLines: 10,
                            decoration: _fieldDecoration(
                              label: 'Description',
                              hint:
                                  'Describe the role. Use the toolbar for '
                                  'formatting; links stay clickable.',
                              alignLabelWithHint: true,
                            ).copyWith(
                              labelText: null,
                              floatingLabelBehavior:
                                  FloatingLabelBehavior.never,
                            ),
                            validator: (v) =>
                                _descriptionController.markdown.trim().isEmpty
                                ? 'Required'
                                : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  AdminFormSection(
                    title: 'Requirements',
                    subtitle: 'One requirement per line',
                    child: TextFormField(
                      controller: _requirementsController,
                      maxLines: 3,
                      decoration: _fieldDecoration(
                        label: 'One requirement per line',
                        alignLabelWithHint: true,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  AdminFormSection(
                    title: 'Benefits',
                    subtitle: 'One benefit per line',
                    child: TextFormField(
                      controller: _benefitsController,
                      maxLines: 3,
                      decoration: _fieldDecoration(
                        label: 'One benefit per line',
                        alignLabelWithHint: true,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  AdminFormSection(
                    title: 'Application',
                    subtitle: 'How alumni reach the employer',
                    child: Column(
                      children: [
                        TextFormField(
                          controller: _contactEmailController,
                          decoration:
                              _fieldDecoration(label: 'Contact email *'),
                          validator: _validateEmail,
                        ),
                        const SizedBox(height: AdminDensity.space2),
                        TextFormField(
                          controller: _applicationUrlController,
                          decoration: _fieldDecoration(
                            label: 'External apply URL (optional)',
                            hint: 'https://…',
                          ),
                          validator: _validateUrl,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  AdminFormSection(
                    title: 'Recommended for (programs)',
                    subtitle: 'Optional targeting for career recommendations',
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: CourseConstants.courses.map((c) {
                        final selected = _targetPrograms.contains(c);
                        return FilterChip(
                          label: Text(c),
                          selected: selected,
                          onSelected: (v) => setState(() {
                            if (v) {
                              _targetPrograms.add(c);
                            } else {
                              _targetPrograms.remove(c);
                            }
                          }),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          AdminFormActionsBar(
            leading: [
              OutlinedButton(
                onPressed:
                    _saving ? null : () => Navigator.pop(context, false),
                style: AdminButtonStyles.outlined(),
                child: const Text('Cancel'),
              ),
            ],
            actions: [
              if (_isDraftEdit)
                OutlinedButton.icon(
                  onPressed: _saving ? null : () => _save(publish: false),
                  icon: const Icon(Icons.edit_note_outlined, size: 18),
                  label: const Text('Save draft'),
                  style: AdminButtonStyles.outlined(),
                ),
              if (!_isDraftEdit)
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
                  label: const Text('Save changes'),
                  style: AdminButtonStyles.filled(),
                ),
              if (_isDraftEdit)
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
      ),
    );
  }

  Widget _coverPreview() {
    Widget child;
    if (_pendingCoverBytes != null) {
      child = Image.memory(_pendingCoverBytes!, fit: BoxFit.cover);
    } else if (_coverUrl.isNotEmpty) {
      child = AppImage.widget(_coverUrl, fit: BoxFit.cover);
    } else {
      child = const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.panorama_outlined,
              color: AdminColors.textSecondary,
              size: 28,
            ),
            SizedBox(height: 6),
            Text(
              'No cover photo',
              style: TextStyle(color: AdminColors.textSecondary, fontSize: 12),
            ),
          ],
        ),
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Container(
          decoration: BoxDecoration(
            color: AdminColors.surface,
            borderRadius:
                BorderRadius.circular(AdminDirectoryTheme.radiusSm),
            border: Border.all(color: AdminColors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
      ),
    );
  }

  Widget _logoPreview() {
    Widget child;
    if (_pendingLogoBytes != null) {
      child = Image.memory(_pendingLogoBytes!, fit: BoxFit.cover);
    } else if (_companyLogoUrl.isNotEmpty) {
      child = AppImage.widget(_companyLogoUrl, fit: BoxFit.cover);
    } else {
      child = const Icon(Icons.business_rounded, color: AdminColors.primary);
    }
    return Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        color: AdminColors.surface,
        borderRadius: BorderRadius.circular(AdminDirectoryTheme.radiusSm),
        border: Border.all(color: AdminColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

/// Inserts thousand separators into each digit run while typing salary ranges.
///
/// Keeps currency symbols, dashes, and spaces so values like `50000-80000`
/// become `50,000-80,000` as the admin types.
class _SalaryThousandsFormatter extends TextInputFormatter {
  const _SalaryThousandsFormatter();

  static String format(String input) {
    final buffer = StringBuffer();
    final digits = StringBuffer();

    void flushDigits() {
      if (digits.isEmpty) return;
      buffer.write(_withCommas(digits.toString()));
      digits.clear();
    }

    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (ch.compareTo('0') >= 0 && ch.compareTo('9') <= 0) {
        digits.write(ch);
      } else if (ch == ',') {
        // Drop existing commas; they are re-inserted by [_withCommas].
      } else {
        flushDigits();
        buffer.write(ch);
      }
    }
    flushDigits();
    return buffer.toString();
  }

  static String _withCommas(String digits) {
    if (digits.length <= 3) return digits;
    final start = digits.length % 3;
    final parts = <String>[
      if (start > 0) digits.substring(0, start),
      for (var i = start; i < digits.length; i += 3)
        digits.substring(i, i + 3),
    ];
    return parts.join(',');
  }

  static int _significantCount(String text, int offset) {
    final end = offset.clamp(0, text.length);
    var count = 0;
    for (var i = 0; i < end; i++) {
      if (text[i] != ',') count++;
    }
    return count;
  }

  static int _offsetForSignificantCount(String text, int target) {
    if (target <= 0) return 0;
    var count = 0;
    for (var i = 0; i < text.length; i++) {
      if (text[i] != ',') count++;
      if (count >= target) return i + 1;
    }
    return text.length;
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final formatted = format(newValue.text);
    if (formatted == newValue.text) return newValue;
    final significant = _significantCount(
      newValue.text,
      newValue.selection.end,
    );
    final offset = _offsetForSignificantCount(formatted, significant);
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}
