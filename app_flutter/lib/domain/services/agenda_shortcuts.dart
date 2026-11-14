import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/write_access.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';

const agendaShortcutDefaults = <String, String>{
  'selectAll': 'Ctrl+A',
  'selectTutoring': 'Ctrl+Shift+A',
  'selectOther': 'Alt+A',
  'selectSchool': 'Ctrl+Alt+A',
  'copy': 'Ctrl+C',
  'paste': 'Ctrl+V',
  'clear': 'Escape',
  'undo': 'Ctrl+Z',
  'redo': 'Ctrl+Y',
  'previousWeek': 'Alt+ArrowLeft',
  'nextWeek': 'Alt+ArrowRight',
};
const agendaShortcutLabels = <String, String>{
  'selectAll': '全选当前周全部任务',
  'selectTutoring': '全选辅导课（含试听）',
  'selectOther': '全选非辅导任务（含学校课）',
  'selectSchool': '全选学校课',
  'copy': '复制选中任务',
  'paste': '粘贴到选中日期和时间',
  'clear': '取消选择或取消拖动',
  'undo': '撤销',
  'redo': '重做',
  'previousWeek': '上一周',
  'nextWeek': '下一周',
};

String? shortcutKeyName(LogicalKeyboardKey key) {
  final label = key.keyLabel;
  if (RegExp(r'^[a-zA-Z0-9]$').hasMatch(label)) return label.toUpperCase();
  if (key == LogicalKeyboardKey.escape) return 'Escape';
  if (key == LogicalKeyboardKey.delete) return 'Delete';
  if (key == LogicalKeyboardKey.arrowLeft) return 'ArrowLeft';
  if (key == LogicalKeyboardKey.arrowRight) return 'ArrowRight';
  if (key == LogicalKeyboardKey.arrowUp) return 'ArrowUp';
  if (key == LogicalKeyboardKey.arrowDown) return 'ArrowDown';
  if (RegExp(r'^F([1-9]|1[0-2])$').hasMatch(label)) return label;
  return null;
}

String? shortcutFromEvent(KeyEvent event) {
  final key = shortcutKeyName(event.logicalKey);
  if (key == null) return null;
  final keyboard = HardwareKeyboard.instance;
  return [
    if (keyboard.isControlPressed) 'Ctrl',
    if (keyboard.isAltPressed) 'Alt',
    if (keyboard.isShiftPressed) 'Shift',
    key
  ].join('+');
}

class AgendaShortcuts {
  AgendaShortcuts([Map<String, String> overrides = const {}])
      : bindings = {...agendaShortcutDefaults, ...overrides};
  final Map<String, String> bindings;
  factory AgendaShortcuts.load(UserSettingsRepository repo) {
    try {
      final raw = repo.db.select(
          "SELECT agenda_shortcuts_json FROM user_preferences WHERE id='default'");
      final json =
          jsonDecode(raw.first['agenda_shortcuts_json'] as String) as Map;
      final overrides = <String, String>{};
      for (final id in agendaShortcutDefaults.keys) {
        if (json[id] is String && isValid(json[id])) overrides[id] = json[id];
      }
      final result = AgendaShortcuts(overrides);
      if (result.bindings.values.toSet().length != result.bindings.length)
        return AgendaShortcuts();
      return result;
    } catch (_) {
      return AgendaShortcuts();
    }
  }
  static bool isValid(String value) {
    final parts = value.split('+');
    final key = parts.last;
    final modifiers = parts.take(parts.length - 1).toList();
    if (modifiers.toSet().length != modifiers.length ||
        modifiers.any((m) => !['Ctrl', 'Alt', 'Shift'].contains(m)))
      return false;
    if (!RegExp(
            r'^([A-Z0-9]|Escape|Delete|Arrow(Left|Right|Up|Down)|F([1-9]|1[0-2]))$')
        .hasMatch(key)) return false;
    return key == 'Escape' ||
        key.startsWith('F') && key.length > 1 ||
        modifiers.contains('Ctrl') ||
        modifiers.contains('Alt');
  }

  void save(UserSettingsRepository repo) {
    assertDatabaseWritable(repo.db);
    if (bindings.values.any((v) => !isValid(v)))
      throw const AppException('请使用 Ctrl / Alt 加按键，或 Esc、F1～F12');
    if (bindings.values.toSet().length != bindings.length)
      throw const AppException('快捷键重复，请为每个操作设置不同的组合');
    repo.ensureDefaultRow();
    repo.db.execute(
        "UPDATE user_preferences SET agenda_shortcuts_json=? WHERE id='default'",
        [jsonEncode(bindings)]);
  }

  String? actionFor(KeyEvent event) {
    if (event is! KeyDownEvent) return null;
    final binding = shortcutFromEvent(event);
    for (final entry in bindings.entries) {
      if (entry.value == binding) return entry.key;
    }
    return null;
  }
}
