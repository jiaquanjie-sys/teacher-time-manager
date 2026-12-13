import 'home_appearance_preview.dart';
import 'package:teacher_time_manager/modules/settings/ui/managed_wallpaper_picker.dart';
import 'package:flutter/material.dart';

import 'package:teacher_time_manager/app/appearance_scope.dart';
import 'package:teacher_time_manager/domain/models/appearance.dart';
import 'package:teacher_time_manager/domain/services/student_block_colors.dart';
import 'package:teacher_time_manager/modules/home/ui/app_color_picker_dialog.dart';

class AppearancePanel extends StatefulWidget {
  const AppearancePanel({super.key});

  @override
  State<AppearancePanel> createState() => _AppearancePanelState();
}

class _AppearancePanelState extends State<AppearancePanel> {
  AppearanceSkin? draft;
  @override
  Widget build(BuildContext context) {
    final controller = AppearanceScope.of(context);
    final skin = draft ?? controller.skin;
    final wallpaper = resolveSkinImage(controller.dataDir, skin.wallpaperImage);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('背景风格', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final id in appearanceStyleIds)
              ChoiceChip(
                label: Text(appearanceStyleLabel(id)),
                selected: controller.styleId == id,
                avatar: CircleAvatar(
                    radius: 7, backgroundColor: presetForStyle(id).seed),
                labelStyle: TextStyle(
                  color: controller.styleId == id
                      ? Theme.of(context).colorScheme.onSecondaryContainer
                      : null,
                  fontWeight: FontWeight.w600,
                ),
                onSelected: (_) {
                  setState(() => draft = null);
                  controller.setStyle(id);
                },
              ),
          ],
        ),
        const SizedBox(height: 16),
        const Text('整页壁纸', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (wallpaper != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.file(
                  wallpaper,
                  width: 120,
                  height: 72,
                  fit: BoxFit.cover,
                ),
              ),
            const ManagedWallpaperPicker(),
            if (skin.wallpaperImage != null)
              TextButton(
                onPressed: () {
                  setState(() => draft = null);
                  controller.clearWallpaper();
                },
                child: const Text('清除壁纸'),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (skin.wallpaperImage != null)
          Row(children: [
            SizedBox(
                width: 140,
                child: Text(
                    '背景图片透明度 ' +
                        ((1 - skin.wallpaperOpacity) * 100).round().toString() +
                        '%',
                    style: const TextStyle(fontSize: 12))),
            Expanded(
                child: Slider(
              value: (1 - skin.wallpaperOpacity).clamp(0.0, 1.0),
              divisions: 100,
              label:
                  ((1 - skin.wallpaperOpacity) * 100).round().toString() + '%',
              onChanged: (value) => setState(
                  () => draft = skin.copyWith(wallpaperOpacity: 1 - value)),
              onChangeEnd: (value) =>
                  commit(skin.copyWith(wallpaperOpacity: 1 - value)),
            )),
          ]),
        const Text('区域透明', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        LayoutBuilder(builder: (context, constraints) {
          final controls = Column(children: [
            _SkinSlot(
              title: '课表底图',
              subtitle: '周视图格子与月视图日历后面',
              enabled: skin.coverAgenda,
              opacity: skin.agendaOpacity,
              onPreview: (value) =>
                  setState(() => draft = skin.copyWith(agendaOpacity: value)),
              colorHex: skin.agendaColor,
              onEnabled: (value) => commit(skin.copyWith(coverAgenda: value)),
              onOpacity: (value) => commit(skin.copyWith(agendaOpacity: value)),
              onPickColor: () => _pickColor(
                context,
                title: '课表罩色',
                current: skin.agendaColor,
                onPicked: (hex) => commit(
                  hex == null
                      ? skin.copyWith(clearAgendaColor: true)
                      : skin.copyWith(agendaColor: hex),
                ),
              ),
            ),
            _SkinSlot(
              title: '空白区域',
              subtitle: '没有功能卡片的页面底',
              enabled: skin.coverBlank,
              opacity: skin.blankOpacity,
              onPreview: (value) =>
                  setState(() => draft = skin.copyWith(blankOpacity: value)),
              colorHex: skin.blankColor,
              onEnabled: (value) => commit(skin.copyWith(coverBlank: value)),
              onOpacity: (value) => commit(skin.copyWith(blankOpacity: value)),
              onPickColor: () => _pickColor(
                context,
                title: '空白区罩色',
                current: skin.blankColor,
                onPicked: (hex) => commit(
                  hex == null
                      ? skin.copyWith(clearBlankColor: true)
                      : skin.copyWith(blankColor: hex),
                ),
              ),
            ),
            _SkinSlot(
              title: '有块区域',
              subtitle: '侧栏 / 设置等卡片，以及课块底色氛围',
              enabled: skin.coverBlocks,
              opacity: skin.blockOpacity,
              onPreview: (value) =>
                  setState(() => draft = skin.copyWith(blockOpacity: value)),
              colorHex: skin.blockColor,
              onEnabled: (value) => commit(skin.copyWith(coverBlocks: value)),
              onOpacity: (value) => commit(skin.copyWith(blockOpacity: value)),
              onPickColor: () => _pickColor(
                context,
                title: '卡片与课块罩色',
                current: skin.blockColor,
                onPicked: (hex) => commit(
                  hex == null
                      ? skin.copyWith(clearBlockColor: true)
                      : skin.copyWith(blockColor: hex),
                ),
              ),
            ),
          ]);
          final preview = HomeAppearancePreview(
              appearance: resolveAppearance(
                  styleId: controller.styleId,
                  skin: skin,
                  dataDir: controller.dataDir));
          return constraints.maxWidth >= 760
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 5, child: controls),
                  const SizedBox(width: 28),
                  Expanded(flex: 6, child: preview)
                ])
              : Column(
                  children: [preview, const SizedBox(height: 18), controls]);
        }),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () {
              setState(() => draft = null);
              controller.reset();
            },
            child: const Text('还原默认外观'),
          ),
        ),
      ],
    );
  }

  void commit(AppearanceSkin skin) {
    AppearanceScope.of(context).setSkin(skin);
    setState(() => draft = null);
  }
}

class _SkinSlot extends StatefulWidget {
  const _SkinSlot({
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.opacity,
    required this.colorHex,
    required this.onEnabled,
    required this.onOpacity,
    required this.onPreview,
    required this.onPickColor,
  });

  final String title;
  final String subtitle;
  final bool enabled;
  final double opacity;
  final String? colorHex;
  final ValueChanged<bool> onEnabled;
  final ValueChanged<double> onOpacity;
  final ValueChanged<double> onPreview;
  final VoidCallback onPickColor;

  @override
  State<_SkinSlot> createState() => _SkinSlotState();
}

class _SkinSlotState extends State<_SkinSlot> {
  late double _opacity = widget.opacity;

  @override
  void didUpdateWidget(covariant _SkinSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.opacity != widget.opacity) {
      _opacity = widget.opacity;
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = parseHexColor(widget.colorHex);
    final percent = (_opacity.clamp(0.0, 1.0) * 100).round();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(widget.title),
            subtitle: Text(widget.subtitle),
            value: widget.enabled,
            onChanged: widget.onEnabled,
          ),
          if (widget.enabled) ...[
            Row(
              children: [
                SizedBox(
                  width: 108,
                  child: Text(
                    '不透明度 $percent%',
                    style:
                        const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                  ),
                ),
                Expanded(
                  child: Slider(
                    value: _opacity.clamp(0.0, 1.0),
                    onChanged: (value) {
                      setState(() => _opacity = value);
                      widget.onPreview(value);
                    },
                    onChangeEnd: widget.onOpacity,
                  ),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: widget.onPickColor,
                icon: Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: color ?? const Color(0xFFE2E8F0),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: const Color(0xFFCBD5E1)),
                  ),
                ),
                label: Text(widget.colorHex ?? '选择罩色'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

const _swatches = [
  Color(0xFFF4F7F6),
  Color(0xFFFFFFFF),
  Color(0xFFF1F5F9),
  Color(0xFFF7F1E8),
  Color(0xFFFFF8F0),
  Color(0xFFE0F2FE),
  Color(0xFFF5F3FF),
  Color(0xFF1E293B),
  Color(0xFF0F172A),
];

Future<void> _pickColor(
  BuildContext context, {
  required String title,
  required String? current,
  required ValueChanged<String?> onPicked,
}) async {
  final picked = await showAppColorPicker(
    context: context,
    title: title,
    initialHex: current,
    swatches: _swatches,
    allowClear: true,
    clearLabel: '清除颜色',
    fallback: const Color(0xFFF4F7F6),
  );
  if (picked == null) return;
  onPicked(picked.hex);
}
