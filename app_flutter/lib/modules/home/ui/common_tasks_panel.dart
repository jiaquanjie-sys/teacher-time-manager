import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/services/custom_task_service.dart';
import 'package:teacher_time_manager/modules/home/ui/app_color_picker_dialog.dart';
import 'package:teacher_time_manager/modules/home/ui/quick_card_style.dart';

/// 常用日常任务管理浮层：增删改模板，条目可拖到周视图。
class CommonTasksPanel extends StatefulWidget {
  const CommonTasksPanel({
    super.key,
    required this.service,
    required this.onClose,
    this.onChanged,
  });

  final CustomTaskService service;
  final VoidCallback onClose;
  final VoidCallback? onChanged;

  @override
  State<CommonTasksPanel> createState() => _CommonTasksPanelState();
}

class _CommonTasksPanelState extends State<CommonTasksPanel> {
  late List<CommonTaskTemplate> _templates = widget.service.listTemplates();
  String? _error;

  void _reload() {
    setState(() {
      _templates = widget.service.listTemplates();
      _error = null;
    });
    widget.onChanged?.call();
  }

  Future<void> _edit([CommonTaskTemplate? existing]) async {
    final result = await showDialog<CommonTaskTemplate>(
      context: context,
      builder: (context) => _TemplateEditorDialog(
        service: widget.service,
        existing: existing,
      ),
    );
    if (result == null) return;
    _reload();
  }

  void _delete(CommonTaskTemplate item) {
    widget.service.deleteTemplate(item.id);
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = QuickPalette(theme);
    final opaque = Color.alphaBlend(
      palette.card,
      theme.brightness == Brightness.dark
          ? const Color(0xFF1E293B)
          : const Color(0xFFFFFFFF),
    );
    return Card(
      margin: EdgeInsets.zero,
      elevation: 12,
      color: opaque,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: palette.border),
      ),
      child: ColoredBox(
        color: opaque,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 0),
              child: Row(
                children: [
                  Icon(Icons.bolt_outlined, size: 18, color: palette.accent),
                  const SizedBox(width: 6),
                  Text(
                    '常用日常任务',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: palette.ink,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: '关闭',
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: palette.border),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Text(_error!,
                    style: TextStyle(color: palette.error, fontSize: 12)),
              ),
            Expanded(
              child: _templates.isEmpty
                  ? Center(
                      child: Text(
                        '还没有常用任务',
                        style: TextStyle(color: palette.muted, fontSize: 13),
                      ),
                    )
                  : ScrollConfiguration(
                      // 鼠标拖拽交给下面的 Draggable。列表仍可用滚轮滚动。
                      behavior: ScrollConfiguration.of(context).copyWith(
                        dragDevices: const {
                          PointerDeviceKind.touch,
                          PointerDeviceKind.stylus,
                          PointerDeviceKind.trackpad,
                        },
                      ),
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                        itemCount: _templates.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (context, index) {
                          final item = _templates[index];
                          // 桌面鼠标长按容差只有 1px，按住时稍一晃就会取消，所以按下即拖。
                          return Draggable<CommonTaskTemplate>(
                            data: item,
                            rootOverlay: true,
                            dragAnchorStrategy: pointerDragAnchorStrategy,
                            // 卡片抬到光标上方，避免挡住格子上的时间虚影。
                            feedback: Transform.translate(
                              offset: const Offset(18, -76),
                              child: Material(
                                elevation: 6,
                                borderRadius: BorderRadius.circular(10),
                                child: SizedBox(
                                  width: 180,
                                  child: _TemplateTile(
                                    item: item,
                                    dragging: true,
                                  ),
                                ),
                              ),
                            ),
                            childWhenDragging: Opacity(
                              opacity: 0.35,
                              child: _TemplateTile(item: item),
                            ),
                            child: MouseRegion(
                              cursor: SystemMouseCursors.grab,
                              child: _TemplateTile(
                                item: item,
                                onEdit: () => _edit(item),
                                onDelete: () => _delete(item),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: FilledButton.icon(
                onPressed: () => _edit(),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('添加常用任务'),
                style: FilledButton.styleFrom(shape: const StadiumBorder()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TemplateTile extends StatelessWidget {
  const _TemplateTile({
    required this.item,
    this.onEdit,
    this.onDelete,
    this.dragging = false,
  });

  final CommonTaskTemplate item;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final bool dragging;

  Color _hex(String raw) {
    return Color(int.tryParse(raw.replaceFirst('#', '0xFF')) ?? 0xFF22C55E);
  }

  @override
  Widget build(BuildContext context) {
    final palette = QuickPalette(Theme.of(context));
    final fill = _hex(item.color);
    return Material(
      color: palette.fieldFill,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onEdit,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: palette.border),
          ),
          child: Row(
            children: [
              Container(
                width: 10,
                height: 36,
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: palette.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (item.typeLabel.trim().isNotEmpty)
                          item.typeLabel.trim(),
                        '${item.durationMinutes} 分钟',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: palette.muted),
                    ),
                  ],
                ),
              ),
              if (!dragging && onEdit != null)
                IconButton(
                  tooltip: '编辑',
                  visualDensity: VisualDensity.compact,
                  onPressed: onEdit,
                  icon:
                      Icon(Icons.edit_outlined, size: 16, color: palette.muted),
                ),
              if (!dragging && onDelete != null)
                IconButton(
                  tooltip: '删除',
                  visualDensity: VisualDensity.compact,
                  onPressed: onDelete,
                  icon: Icon(Icons.delete_outline,
                      size: 16, color: palette.error),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TemplateEditorDialog extends StatefulWidget {
  const _TemplateEditorDialog({
    required this.service,
    this.existing,
  });

  final CustomTaskService service;
  final CommonTaskTemplate? existing;

  @override
  State<_TemplateEditorDialog> createState() => _TemplateEditorDialogState();
}

class _TemplateEditorDialogState extends State<_TemplateEditorDialog> {
  late final TextEditingController _type;
  late final TextEditingController _title;
  late final TextEditingController _duration;
  late String _color;
  late List<CommonTaskType> _types;
  late List<CommonTaskColor> _colors;
  String? _error;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _types = widget.service.listCommonTypes();
    _colors = widget.service.listCommonColors();
    _type = TextEditingController(text: existing?.typeLabel ?? '');
    _title = TextEditingController(text: existing?.title ?? '');
    _duration = TextEditingController(
      text: '${existing?.durationMinutes ?? 60}',
    );
    _color = existing?.color ??
        (_colors.isNotEmpty
            ? _colors.first.color
            : customTaskColorPresets.first);
  }

  @override
  void dispose() {
    _type.dispose();
    _title.dispose();
    _duration.dispose();
    super.dispose();
  }

  Future<void> _pickColor() async {
    final picked = await showAppColorPicker(
      context: context,
      title: '选择任务颜色',
      initialHex: _color,
    );
    if (picked?.hex == null || picked!.hex!.isEmpty) return;
    setState(() => _color = picked.hex!);
  }

  void _save() {
    final minutes = int.tryParse(_duration.text.trim()) ?? 0;
    try {
      final saved = widget.service.upsertTemplate(
        id: widget.existing?.id,
        typeLabel: _type.text,
        title: _title.text,
        color: _color,
        durationMinutes: minutes,
      );
      Navigator.pop(context, saved);
    } catch (error) {
      setState(() => _error = '$error'.replaceFirst('AppException: ', ''));
    }
  }

  Color _hex(String raw) =>
      Color(int.tryParse(raw.replaceFirst('#', '0xFF')) ?? 0xFF22C55E);

  @override
  Widget build(BuildContext context) {
    final palette = QuickPalette(Theme.of(context));
    return AlertDialog(
      title: Text(widget.existing == null ? '添加常用任务' : '编辑常用任务'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(_error!, style: TextStyle(color: palette.error)),
                ),
              TextField(
                controller: _type,
                decoration: const InputDecoration(labelText: '类型'),
              ),
              if (_types.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final item in _types)
                      ActionChip(
                        label: Text(item.label),
                        onPressed: () =>
                            setState(() => _type.text = item.label),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: _title,
                decoration: const InputDecoration(labelText: '内容'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _duration,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '时长（分钟）'),
              ),
              const SizedBox(height: 10),
              Text('颜色',
                  style: TextStyle(
                      fontWeight: FontWeight.w600, color: palette.ink)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final item in _colors)
                    InkWell(
                      onTap: () => setState(() => _color = item.color),
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        width: 28,
                        height: 28,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _hex(item.color),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color:
                                _color.toLowerCase() == item.color.toLowerCase()
                                    ? palette.ink
                                    : Colors.transparent,
                            width: 1.5,
                          ),
                        ),
                        child: _color.toLowerCase() == item.color.toLowerCase()
                            ? const Icon(Icons.check,
                                size: 14, color: Colors.white)
                            : null,
                      ),
                    ),
                  Tooltip(
                    message: '调色盘',
                    child: InkWell(
                      onTap: _pickColor,
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        width: 28,
                        height: 28,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: palette.border),
                          gradient: const SweepGradient(
                            colors: [
                              Color(0xFFFF0000),
                              Color(0xFFFFFF00),
                              Color(0xFF00FF00),
                              Color(0xFF00FFFF),
                              Color(0xFF0000FF),
                              Color(0xFFFF00FF),
                              Color(0xFFFF0000),
                            ],
                          ),
                        ),
                        child: Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: palette.fieldFill,
                            shape: BoxShape.circle,
                            border: Border.all(color: palette.border),
                          ),
                          child: Icon(Icons.add, size: 10, color: palette.ink),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(onPressed: _save, child: const Text('保存')),
      ],
    );
  }
}
