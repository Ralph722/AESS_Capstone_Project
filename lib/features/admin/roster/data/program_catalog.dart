import 'package:flutter/foundation.dart';
import 'package:alumni_system/core/constants/course_constants.dart';
import 'package:alumni_system/features/admin/roster/data/program_catalog_service.dart';
import 'package:alumni_system/features/admin/roster/models/program_record.dart';

/// In-memory cache of `public.programs` for pickers and normalize helpers.
class ProgramCatalog extends ChangeNotifier {
  ProgramCatalog._({ProgramCatalogService? service}) : _serviceOverride = service;

  static final ProgramCatalog instance = ProgramCatalog._();

  @visibleForTesting
  factory ProgramCatalog.forTest(ProgramCatalogService service) {
    return ProgramCatalog._(service: service);
  }

  ProgramCatalogService? _serviceOverride;
  ProgramCatalogService? _lazyService;
  List<ProgramRecord> _programs = const [];
  bool _loaded = false;
  bool _loading = false;
  bool _testLocked = false;

  ProgramCatalogService get _service =>
      _serviceOverride ?? (_lazyService ??= ProgramCatalogService());

  bool get isLoaded => _loaded;
  bool get isLoading => _loading;
  List<ProgramRecord> get all => List.unmodifiable(_programs);
  List<ProgramRecord> get active =>
      _programs.where((p) => p.active).toList(growable: false);
  List<ProgramRecord> get inactive =>
      _programs.where((p) => !p.active).toList(growable: false);
  List<String> get activeCodes =>
      active.map((p) => p.code).toList(growable: false);

  Future<void> ensureLoaded({bool force = false}) async {
    if (_testLocked) return;
    if (_loaded && !force) return;
    if (_loading) return;
    _loading = true;
    notifyListeners();
    try {
      final rows = await _service.listAll();
      _programs = rows;
      _loaded = true;
      CourseConstants.bindCatalog(rows);
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> refresh() => ensureLoaded(force: true);

  Future<ProgramRecord> create({
    required String code,
    required String name,
  }) async {
    final created = await _service.create(code: code, name: name);
    await refresh();
    return created;
  }

  Future<void> setActive({required String code, required bool active}) async {
    await _service.setActive(code: code, active: active);
    await refresh();
  }

  @visibleForTesting
  void replaceForTest(List<ProgramRecord> programs) {
    _programs = List.of(programs);
    _loaded = true;
    _testLocked = true;
    CourseConstants.bindCatalog(programs);
    notifyListeners();
  }

  @visibleForTesting
  void resetForTest() {
    _programs = const [];
    _loaded = false;
    _loading = false;
    _testLocked = false;
    CourseConstants.clearCatalog();
    notifyListeners();
  }
}
