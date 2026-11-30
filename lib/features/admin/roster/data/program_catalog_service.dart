import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:alumni_system/features/admin/roster/models/program_record.dart';

class ProgramCatalogException implements Exception {
  ProgramCatalogException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// CRUD for `public.programs` (abbreviation + full degree name).
class ProgramCatalogService {
  ProgramCatalogService({SupabaseClient? supabase})
      : _supabase = supabase ?? Supabase.instance.client;

  final SupabaseClient _supabase;

  Future<List<ProgramRecord>> listAll() async {
    final rows = await _supabase
        .from('programs')
        .select('code, name, active, sort_order')
        .order('sort_order', ascending: true)
        .order('code', ascending: true);
    return (rows as List)
        .map((r) => ProgramRecord.fromRow(Map<String, dynamic>.from(r as Map)))
        .where((p) => p.code.isNotEmpty)
        .toList();
  }

  Future<List<ProgramRecord>> listActive() async {
    final all = await listAll();
    return all.where((p) => p.active).toList();
  }

  Future<ProgramRecord> create({
    required String code,
    required String name,
  }) async {
    final trimmedCode = code.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
    final trimmedName = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (trimmedCode.isEmpty) {
      throw ProgramCatalogException('Abbreviation is required');
    }
    if (trimmedName.isEmpty) {
      throw ProgramCatalogException('Full degree name is required');
    }
    if (!RegExp(r'^[A-Z0-9][A-Z0-9\-]*$').hasMatch(trimmedCode)) {
      throw ProgramCatalogException(
        'Abbreviation may only use letters, numbers, and hyphens',
      );
    }

    final existing = await _supabase
        .from('programs')
        .select('code')
        .ilike('code', trimmedCode)
        .limit(1);
    if ((existing as List).isNotEmpty) {
      throw ProgramCatalogException(
        'A program with abbreviation $trimmedCode already exists',
      );
    }

    final maxRows = await _supabase
        .from('programs')
        .select('sort_order')
        .order('sort_order', ascending: false)
        .limit(1);
    final nextOrder = (maxRows as List).isEmpty
        ? 1
        : (((maxRows.first as Map)['sort_order'] as num?)?.toInt() ?? 0) + 1;

    final row = ProgramRecord(
      code: trimmedCode,
      name: trimmedName,
      active: true,
      sortOrder: nextOrder,
    );
    await _supabase.from('programs').insert(row.toInsertRow());
    return row;
  }

  Future<void> setActive({required String code, required bool active}) async {
    final trimmed = code.trim();
    if (trimmed.isEmpty) {
      throw ProgramCatalogException('Program code is required');
    }
    await _supabase
        .from('programs')
        .update({'active': active})
        .eq('code', trimmed);
  }
}
