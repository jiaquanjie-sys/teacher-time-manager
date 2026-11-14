import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/services/agenda_shortcuts.dart';

class AgendaShortcutsPanel extends StatefulWidget {
  const AgendaShortcutsPanel({super.key, required this.repo, this.onChanged});
  final UserSettingsRepository repo;
  final VoidCallback? onChanged;
  @override
  State<AgendaShortcutsPanel> createState() => _AgendaShortcutsPanelState();
}

class _AgendaShortcutsPanelState extends State<AgendaShortcutsPanel> {
  late AgendaShortcuts shortcuts;
  @override
  void initState() {
    super.initState();
    shortcuts = AgendaShortcuts.load(widget.repo);
  }

  void save(Map<String, String> bindings) {
    try {
      final value = AgendaShortcuts(bindings);
      value.save(widget.repo);
      setState(() => shortcuts = value);
      widget.onChanged?.call();
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('快捷键已保存，将随账号自动同步云端')));
    } catch (e) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
            SnackBar(content: Text(userErrorMessage(e))));
    }
  }

  Future<void> change(String id) async {
    String? picked;
    final focus = FocusNode();
    try {
      final result = await showDialog<String>(
          context: context,
          builder: (context) => StatefulBuilder(
              builder: (context, update) => AlertDialog(
                    title: Text(agendaShortcutLabels[id]!),
                    content: Focus(
                        autofocus: true,
                        focusNode: focus,
                        onKeyEvent: (_, event) {
                          if (event is! KeyDownEvent)
                            return KeyEventResult.handled;
                          final value = shortcutFromEvent(event);
                          if (value != null) update(() => picked = value);
                          return KeyEventResult.handled;
                        },
                        child: SizedBox(
                            width: 360,
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                      '按下新的快捷键组合（Ctrl / Alt 加按键，或 Esc、F1～F12）'),
                                  const SizedBox(height: 16),
                                  Text(picked ?? shortcuts.bindings[id]!,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge),
                                ]))),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('取消')),
                      FilledButton(
                          onPressed: picked == null
                              ? null
                              : () => Navigator.pop(context, picked),
                          child: const Text('保存'))
                    ],
                  )));
      if (result != null && mounted) save({...shortcuts.bindings, id: result});
    } finally {
      focus.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => Card(
      child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                  child: Text('课表快捷键',
                      style: Theme.of(context).textTheme.titleMedium)),
              TextButton(
                  onPressed: () => save(agendaShortcutDefaults),
                  child: const Text('恢复默认'))
            ]),
            const Text(
                '周视图：Ctrl＋左键选择辅导课，Alt＋左键选择学校课或其他任务，可按住拖框多选。复制后点击目标空白时间格或日期，再粘贴。输入文字时快捷键不接管。'),
            const SizedBox(height: 8),
            for (final id in agendaShortcutLabels.keys)
              ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(agendaShortcutLabels[id]!),
                  trailing: OutlinedButton(
                      onPressed: () => change(id),
                      child: Text(shortcuts.bindings[id]!))),
            const Divider(),
            const Text(
                '拖动：长按左键约半秒后移动；按 5 分钟吸附。移到左边缘停留 0.9 秒切到上一周，右边缘切到下一周。已记课与鸽子课的时间仍锁定；复制会生成新的待办/待上课次。'),
          ])));
}
