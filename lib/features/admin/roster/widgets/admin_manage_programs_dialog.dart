import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:alumni_system/features/admin/roster/data/program_catalog.dart';
import 'package:alumni_system/features/admin/roster/data/program_catalog_service.dart';
import 'package:alumni_system/features/admin/roster/models/program_record.dart';
import 'package:alumni_system/features/admin/roster/widgets/alumni_directory_ui.dart';
import 'package:alumni_system/shared/widgets/admin/admin_buttons.dart';
import 'package:alumni_system/shared/widgets/admin/admin_confirm_dialog.dart';
import 'package:alumni_system/shared/widgets/admin/admin_density.dart';
import 'package:alumni_system/shared/widgets/admin/admin_dialogs.dart';
import 'package:alumni_system/shared/widgets/admin/admin_form_layout.dart';
import 'package:alumni_system/shared/widgets/admin/admin_surface.dart';
import 'package:alumni_system/shared/widgets/admin/admin_theme.dart';

/// Opens the Manage programs catalog modal. Returns `true` if the catalog
/// may have changed (add / deactivate / reactivate).
Future<bool> showManageProgramsDialog(BuildContext context) async {
  final result = await showAdminDialogSurface<bool>(
    context: context,
    maxWidth: kAdminDialogLg,
    child: const _ManageProgramsDialog(),
  );
  return result ?? false;
}

class _ManageProgramsDialog extends StatefulWidget {
  const _ManageProgramsDialog();

  @override
  State<_ManageProgramsDialog> createState() => _ManageProgramsDialogState();
}

class _ManageProgramsDialogState extends State<_ManageProgramsDialog> {
  final _formKey = GlobalKey<FormState>();
  final _codeController = TextEditingController();
  final _nameController = TextEditingController();
  final _catalog = ProgramCatalog.instance;

  bool _loading = true;
  bool _saving = false;
  String? _busyCode;
  String? _error;
  String? _info;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _codeController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _catalog.ensureLoaded(force: true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not load programs. $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  InputDecoration _fieldDecoration(String label, {String? hint}) {
    return DirectoryFilterField.decoration(
      label: label,
      fillColor: Colors.white,
    ).copyWith(hintText: hint);
  }

  Future<void> _addProgram() async {
    if (_saving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
      _info = null;
    });
    try {
      final created = await _catalog.create(
        code: _codeController.text,
        name: _nameController.text,
      );
      if (!mounted) return;
      _codeController.clear();
      _nameController.clear();
      setState(() => _info = 'Added ${created.code}');
    } on ProgramCatalogException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not add program. $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deactivate(ProgramRecord program) async {
    final ok = await showAdminConfirmDialog(
      context,
      title: 'Deactivate ${program.code}?',
      message:
          'This program will no longer appear in pickers. Alumni already '
          'assigned keep their record.',
      confirmLabel: 'Deactivate',
      destructive: true,
      icon: Icons.school_outlined,
    );
    if (!ok || !mounted) return;
    setState(() {
      _busyCode = program.code;
      _error = null;
      _info = null;
    });
    try {
      await _catalog.setActive(code: program.code, active: false);
      if (!mounted) return;
      setState(() => _info = '${program.code} deactivated');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not deactivate ${program.code}. $e');
    } finally {
      if (mounted) setState(() => _busyCode = null);
    }
  }

  Future<void> _reactivate(ProgramRecord program) async {
    setState(() {
      _busyCode = program.code;
      _error = null;
      _info = null;
    });
    try {
      await _catalog.setActive(code: program.code, active: true);
      if (!mounted) return;
      setState(() => _info = '${program.code} reactivated');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not reactivate ${program.code}. $e');
    } finally {
      if (mounted) setState(() => _busyCode = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = _catalog.active;
    final inactive = _catalog.inactive;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
          child: AdminModalHeader(
            title: 'Manage programs',
            subtitle:
                'Active programs appear in add, import, and registration pickers.',
            icon: Icons.school_outlined,
            onClose: () => Navigator.pop(context, true),
          ),
        ),
        const Divider(height: 1, color: AdminColors.border),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(AdminDensity.formSectionPadding),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_error != null) ...[
                        _banner(
                          _error!,
                          bg: AdminColors.dangerBg,
                          fg: AdminColors.danger,
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (_info != null) ...[
                        _banner(
                          _info!,
                          bg: AdminColors.infoBg,
                          fg: AdminColors.primary,
                        ),
                        const SizedBox(height: 12),
                      ],
                      AdminFormSection(
                        title: 'Add program',
                        subtitle:
                            'Abbreviation (code) and the full degree name used for imports.',
                        child: Form(
                          key: _formKey,
                          child: Column(
                            children: [
                              AdminFormRow(
                                breakpoint: 520,
                                children: [
                                  TextFormField(
                                    controller: _codeController,
                                    textCapitalization:
                                        TextCapitalization.characters,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.allow(
                                        RegExp(r'[A-Za-z0-9\-]'),
                                      ),
                                      LengthLimitingTextInputFormatter(24),
                                    ],
                                    decoration: _fieldDecoration(
                                      'Abbreviation *',
                                      hint: 'e.g. BSIT',
                                    ),
                                    validator: (v) {
                                      final t = (v ?? '').trim();
                                      if (t.isEmpty) return 'Required';
                                      if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9\-]*$')
                                          .hasMatch(t)) {
                                        return 'Letters, numbers, hyphens';
                                      }
                                      return null;
                                    },
                                  ),
                                  TextFormField(
                                    controller: _nameController,
                                    textCapitalization:
                                        TextCapitalization.words,
                                    decoration: _fieldDecoration(
                                      'Full degree name *',
                                      hint:
                                          'e.g. Bachelor of Science in Information Technology',
                                    ),
                                    validator: (v) =>
                                        (v == null || v.trim().isEmpty)
                                            ? 'Required'
                                            : null,
                                  ),
                                ],
                              ),
                              const SizedBox(height: AdminDensity.space2),
                              Align(
                                alignment: Alignment.centerRight,
                                child: FilledButton.icon(
                                  onPressed: _saving ? null : _addProgram,
                                  icon: _saving
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white,
                                          ),
                                        )
                                      : const Icon(Icons.add, size: 18),
                                  label: const Text('Add'),
                                  style: AdminButtonStyles.filled(),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      AdminFormSection(
                        title: 'Active programs',
                        subtitle: active.isEmpty
                            ? 'No active programs — add, import, and registration pickers will be empty.'
                            : '${active.length} available in pickers',
                        child: active.isEmpty
                            ? const Padding(
                                padding: EdgeInsets.symmetric(vertical: 8),
                                child: Text(
                                  'Add a program above to populate pickers.',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: AdminColors.textMuted,
                                  ),
                                ),
                              )
                            : Column(
                                children: [
                                  for (var i = 0; i < active.length; i++) ...[
                                    if (i > 0)
                                      const Divider(
                                        height: 1,
                                        color: AdminColors.border,
                                      ),
                                    _ProgramRow(
                                      program: active[i],
                                      busy: _busyCode == active[i].code,
                                      actionLabel: 'Deactivate',
                                      actionOutlined: true,
                                      onAction: () => _deactivate(active[i]),
                                    ),
                                  ],
                                ],
                              ),
                      ),
                      if (inactive.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        AdminFormSection(
                          title: 'Inactive programs',
                          subtitle:
                              'Hidden from pickers. Reactivate to offer them again.',
                          child: Column(
                            children: [
                              for (var i = 0; i < inactive.length; i++) ...[
                                if (i > 0)
                                  const Divider(
                                    height: 1,
                                    color: AdminColors.border,
                                  ),
                                _ProgramRow(
                                  program: inactive[i],
                                  busy: _busyCode == inactive[i].code,
                                  muted: true,
                                  actionLabel: 'Reactivate',
                                  actionOutlined: true,
                                  onAction: () => _reactivate(inactive[i]),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
        ),
        AdminFormActionsBar(
          leading: [
            OutlinedButton(
              onPressed: () => Navigator.pop(context, true),
              style: AdminButtonStyles.outlined(),
              child: const Text('Close'),
            ),
          ],
          actions: const [],
        ),
      ],
    );
  }

  Widget _banner(String text, {required Color bg, required Color fg}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AdminDirectoryTheme.radiusSm),
        border: Border.all(color: fg.withValues(alpha: 0.25)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}

class _ProgramRow extends StatelessWidget {
  const _ProgramRow({
    required this.program,
    required this.actionLabel,
    required this.onAction,
    this.busy = false,
    this.muted = false,
    this.actionOutlined = false,
  });

  final ProgramRecord program;
  final String actionLabel;
  final VoidCallback onAction;
  final bool busy;
  final bool muted;
  final bool actionOutlined;

  @override
  Widget build(BuildContext context) {
    final nameColor =
        muted ? AdminColors.textMuted : AdminColors.textSecondary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: muted
                  ? AdminColors.surface
                  : AdminColors.primary.withValues(alpha: 0.08),
              borderRadius:
                  BorderRadius.circular(AdminDirectoryTheme.radiusSm),
              border: Border.all(color: AdminColors.border),
            ),
            child: Text(
              program.code,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: muted ? AdminColors.textMuted : AdminColors.primary,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              program.name,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.35,
                color: nameColor,
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (busy)
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else if (actionOutlined)
            OutlinedButton(
              onPressed: onAction,
              style: AdminButtonStyles.outlined(),
              child: Text(actionLabel),
            )
          else
            TextButton(
              onPressed: onAction,
              child: Text(actionLabel),
            ),
        ],
      ),
    );
  }
}
