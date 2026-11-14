import 'dart:convert';

import 'package:teacher_time_manager/domain/services/sync_schema_contract.dart';

/// The tables and columns a cloud server at [schema] accepts, derived from the
/// server's own `sync-schema.json` additions. Servers that do not declare
/// their schema predate negotiation and are treated as the oldest schema.
class SyncSchemaView {
  SyncSchemaView(int? schema)
      : schema = schema ?? _contract['oldestSchema'] as int {
    final additions = Map<String, dynamic>.from(_contract['additions'] as Map);
    for (final entry in additions.entries) {
      if (int.parse(entry.key) <= this.schema) continue;
      final addition = Map<String, dynamic>.from(entry.value as Map);
      _hiddenTables.addAll(List<String>.from(addition['tables'] as List? ?? const []));
      for (final column in Map<String, dynamic>.from(addition['columns'] as Map? ?? const {}).entries) {
        _hiddenColumns.putIfAbsent(column.key, () => {}).addAll(List<String>.from(column.value as List));
      }
    }
  }

  static final Map<String, dynamic> _contract =
      Map<String, dynamic>.from(jsonDecode(syncSchemaContractJson) as Map);

  final int schema;
  final _hiddenTables = <String>{};
  final _hiddenColumns = <String, Set<String>>{};

  bool knowsTable(String table) => !_hiddenTables.contains(table);
  bool knowsColumn(String table, String column) =>
      knowsTable(table) && !(_hiddenColumns[table]?.contains(column) ?? false);

  /// A whole data pack as this server validates it: unknown tables and columns
  /// removed and the pack labelled no newer than the server.
  Map<String, dynamic> trimPack(Map<String, dynamic> pack) {
    final tables = Map<String, dynamic>.from(pack['tables'] as Map? ?? const {});
    final out = <String, dynamic>{...pack, 'tables': {
      for (final entry in tables.entries)
        if (knowsTable(entry.key))
          entry.key: [
            for (final row in entry.value as List)
              {
                for (final cell in Map<String, dynamic>.from(row as Map).entries)
                  if (knowsColumn(entry.key, cell.key)) cell.key: cell.value
              }
          ]
    }};
    final cleanup = pack['cleanup'];
    if (cleanup is Map) {
      out['cleanup'] = {
        for (final kind in cleanup.entries)
          kind.key: kind.value is Map
              ? {
                  for (final count in (kind.value as Map).entries)
                    if (knowsTable('${count.key}')) count.key: count.value
                }
              : kind.value
      };
    }
    final version = pack['schemaVersion'];
    if (version is int && version > schema) out['schemaVersion'] = schema;
    return out;
  }
}
