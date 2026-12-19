import 'package:flutter/material.dart';

import 'package:teacher_time_manager/domain/services/student_search.dart';
import 'package:teacher_time_manager/modules/home/ui/agenda_interaction.dart';

const homeToolbarTeal = Color(0xFF1F6B5A);
const homeToolbarTextStyle = TextStyle(
  fontSize: 13,
  height: 1.15,
  fontWeight: FontWeight.w600,
  color: homeToolbarTeal,
);

const _track = Color(0xFFDCE8E4);
const _chipBorder = Color(0xFFD5E3DE);

class HomeToolbarSizes {
  /// 严格冲突开关 + 隐藏金额开关 + 周/月切换（32+4+32+4+76）。
  static const controls = 184.0;
  static const stats = 220.0;
  static const period = 268.0;
  static const student = 128.0;
  static const nav = 152.0;
  static const switchWidth = 76.0;
}

double homeLayoutScale(double width, {double designWidth = 1280}) {
  return (width / designWidth).clamp(0.8, 1.12);
}

class AgendaUiScale extends InheritedWidget {
  const AgendaUiScale({
    super.key,
    required this.scale,
    required super.child,
  });

  final double scale;

  static double of(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<AgendaUiScale>()?.scale ??
        1.0;
  }

  @override
  bool updateShouldNotify(AgendaUiScale oldWidget) => oldWidget.scale != scale;
}

class HomeToolbarSlot extends StatelessWidget {
  const HomeToolbarSlot({
    super.key,
    required this.id,
    required this.width,
    required this.child,
    this.decorated = true,
    this.height = 40,
  });

  final String id;
  final double width;
  final double height;
  final Widget child;
  final bool decorated;

  HomeToolbarSlot scaled({required double width, required double height}) {
    return HomeToolbarSlot(
      id: id,
      width: width,
      height: height,
      decorated: decorated,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: decorated
            ? BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _chipBorder),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x14000000),
                    blurRadius: 6,
                    offset: Offset(0, 1),
                  ),
                ],
              )
            : const BoxDecoration(),
        child: Padding(
          padding: EdgeInsets.symmetric(
              horizontal: decorated ? 8 * (height / 40) : 0),
          child: child,
        ),
      ),
    );
  }
}

class SalaryVisibilityButton extends StatelessWidget {
  const SalaryVisibilityButton({
    super.key,
    required this.showSalary,
    required this.onChanged,
  });

  final bool showSalary;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: showSalary ? '隐藏金额' : '显示金额',
      child: InkWell(
        onTap: () => onChanged(!showSalary),
        borderRadius: BorderRadius.circular(8),
        child: Icon(
          showSalary ? Icons.toggle_on : Icons.toggle_off,
          size: 32 * AgendaUiScale.of(context),
          color: showSalary ? homeToolbarTeal : const Color(0xFF94A3B8),
        ),
      ),
    );
  }
}

class StrictConflictButton extends StatelessWidget {
  const StrictConflictButton({
    super.key,
    required this.strict,
    required this.onChanged,
  });

  final bool strict;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: strict ? '严格冲突：开（有冲突不允许排课）' : '严格冲突：关（有冲突可按规则排课）',
      child: InkWell(
        onTap: () => onChanged(!strict),
        borderRadius: BorderRadius.circular(8),
        child: Icon(
          strict ? Icons.toggle_on : Icons.toggle_off,
          size: 32 * AgendaUiScale.of(context),
          color: strict ? homeToolbarTeal : const Color(0xFF94A3B8),
        ),
      ),
    );
  }
}

class HomeUndoRedoButtons extends StatelessWidget {
  const HomeUndoRedoButtons({
    super.key,
    required this.canUndo,
    required this.canRedo,
    required this.undoLabel,
    required this.redoLabel,
    required this.onUndo,
    required this.onRedo,
  });

  final bool canUndo;
  final bool canRedo;
  final String? undoLabel;
  final String? redoLabel;
  final VoidCallback onUndo;
  final VoidCallback onRedo;

  @override
  Widget build(BuildContext context) {
    final scale = AgendaUiScale.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: canUndo ? '回撤：${undoLabel ?? '上一步'}' : '回撤（暂无操作）',
          child: InkWell(
            onTap: canUndo ? onUndo : null,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: 4 * scale, vertical: 2 * scale),
              child: Icon(
                Icons.undo,
                size: 22 * scale,
                color: canUndo ? homeToolbarTeal : const Color(0xFF94A3B8),
              ),
            ),
          ),
        ),
        Tooltip(
          message: canRedo ? '下一步：${redoLabel ?? '恢复'}' : '下一步（暂无可恢复）',
          child: InkWell(
            onTap: canRedo ? onRedo : null,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: 4 * scale, vertical: 2 * scale),
              child: Icon(
                Icons.redo,
                size: 22 * scale,
                color: canRedo ? homeToolbarTeal : const Color(0xFF94A3B8),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class WeekMonthSwitch extends StatelessWidget {
  const WeekMonthSwitch({
    super.key,
    required this.mode,
    required this.onChanged,
  });

  final String mode;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = AgendaUiScale.of(context);
    final week = mode == 'week';
    return SizedBox(
      width: HomeToolbarSizes.switchWidth * s,
      height: 28 * s,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _track,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Stack(
          children: [
            AnimatedAlign(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              alignment: week ? Alignment.centerLeft : Alignment.centerRight,
              child: FractionallySizedBox(
                widthFactor: 0.5,
                heightFactor: 1,
                child: Container(
                  margin: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: homeToolbarTeal,
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged('week'),
                    child: Center(
                      child: Text(
                        '周',
                        style: homeToolbarTextStyle.copyWith(
                          fontSize: 13 * s,
                          color: week ? Colors.white : homeToolbarTeal,
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged('month'),
                    child: Center(
                      child: Text(
                        '月',
                        style: homeToolbarTextStyle.copyWith(
                          fontSize: 13 * s,
                          color: week ? homeToolbarTeal : Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class HomeAgendaToolbar extends StatefulWidget {
  const HomeAgendaToolbar({
    super.key,
    required this.slots,
    this.scale = 1,
    this.leading,
    this.onReorder,
    this.onResetOrder,
    this.showResetOrder = false,
  });

  final List<HomeToolbarSlot> slots;
  final double scale;
  final Widget? leading;
  final ValueChanged<List<String>>? onReorder;
  final VoidCallback? onResetOrder;
  final bool showResetOrder;

  @override
  State<HomeAgendaToolbar> createState() => _HomeAgendaToolbarState();
}

class _HomeAgendaToolbarState extends State<HomeAgendaToolbar> {
  final _scroll = ScrollController();
  var _didJumpToEnd = false;
  var _wasNeedsScroll = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _scheduleScrollSync(bool needsScroll) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!needsScroll) {
        _didJumpToEnd = false;
        _wasNeedsScroll = false;
        return;
      }
      if (!_scroll.hasClients) return;
      final max = _scroll.position.maxScrollExtent;
      if (max <= 0) return;
      final justEntered = !_wasNeedsScroll;
      _wasNeedsScroll = true;
      // 刚进入溢出：滚到末端，保证「下一周」可见。
      if (justEntered || !_didJumpToEnd) {
        _scroll.jumpTo(max);
        _didJumpToEnd = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scale = widget.scale;
    final gap = 8.0 * scale;
    final height = 40.0 * scale;
    final slots = widget.slots;
    final widths = [for (final slot in slots) slot.width * scale];
    final oneLine = widths.fold<double>(0, (sum, item) => sum + item) +
        gap * (slots.length - 1).clamp(0, 100);
    // 给滚动条留一点纵向空间，避免挡住芯片底边。
    const scrollbarGap = 10.0;

    Widget buildReorderable({
      required bool needsScroll,
      required double listHeight,
    }) {
      return ReorderableListView.builder(
        scrollDirection: Axis.horizontal,
        scrollController: needsScroll ? _scroll : null,
        shrinkWrap: !needsScroll,
        buildDefaultDragHandles: false,
        physics: needsScroll
            ? const ClampingScrollPhysics()
            : const NeverScrollableScrollPhysics(),
        proxyDecorator: (child, index, animation) {
          return Material(
            elevation: 6,
            color: Colors.transparent,
            shadowColor: const Color(0x33000000),
            borderRadius: BorderRadius.circular(10),
            child: child,
          );
        },
        onReorderItem: (oldIndex, newIndex) {
          if (widget.onReorder == null) return;
          final order = [for (final slot in slots) slot.id];
          final moved = order.removeAt(oldIndex);
          order.insert(newIndex, moved);
          widget.onReorder!(order);
        },
        itemCount: slots.length,
        itemBuilder: (context, index) {
          final slot = slots[index].scaled(
            width: widths[index],
            height: height,
          );
          return Padding(
            key: ValueKey(slot.id),
            padding: EdgeInsets.only(left: index == 0 ? 0 : gap),
            child: ReorderableDelayedDragStartListener(
              index: index,
              child: Tooltip(
                message: '长按拖动调整位置',
                waitDuration: const Duration(milliseconds: 600),
                child: SizedBox(height: listHeight, child: slot),
              ),
            ),
          );
        },
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(8 * scale, 4 * scale, 8 * scale, 8 * scale),
      child: AgendaUiScale(
        scale: scale,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.leading != null) ...[
              SizedBox(
                height: height,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    widget.leading!,
                    if (widget.showResetOrder && widget.onResetOrder != null)
                      Tooltip(
                        message: '恢复工具栏默认顺序',
                        child: InkWell(
                          onTap: widget.onResetOrder,
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 4 * scale,
                              vertical: 2 * scale,
                            ),
                            child: Icon(
                              Icons.restart_alt,
                              size: 20 * scale,
                              color: homeToolbarTeal,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(width: gap),
            ],
            Expanded(
              // 在 Expanded 内再量宽，避免用估算 leading 宽度误判「够放」。
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final baseWidth = slots.fold<double>(
                      0, (sum, slot) => sum + slot.width * scale);
                  final availableWidth = constraints.maxWidth -
                      gap * (slots.length - 1).clamp(0, 100);
                  final stretch = availableWidth > baseWidth
                      ? availableWidth / baseWidth
                      : 1.0;
                  for (var i = 0; i < slots.length; i++) {
                    widths[i] = slots[i].width * scale * stretch;
                  }
                  final fittedWidth =
                      widths.fold<double>(0, (sum, width) => sum + width) +
                          gap * (slots.length - 1).clamp(0, 100);
                  final needsScroll = oneLine > constraints.maxWidth + 0.5;
                  _scheduleScrollSync(needsScroll);

                  if (!needsScroll) {
                    return Align(
                      alignment: Alignment.centerRight,
                      child: SizedBox(
                        width: fittedWidth,
                        height: height,
                        child: buildReorderable(
                          needsScroll: false,
                          listHeight: height,
                        ),
                      ),
                    );
                  }

                  return SizedBox(
                    height: height + scrollbarGap,
                    child: Scrollbar(
                      controller: _scroll,
                      thumbVisibility: true,
                      trackVisibility: true,
                      thickness: 6,
                      radius: const Radius.circular(3),
                      scrollbarOrientation: ScrollbarOrientation.bottom,
                      child: buildReorderable(
                        needsScroll: true,
                        listHeight: height,
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ToolbarEllipsisText extends StatelessWidget {
  const ToolbarEllipsisText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        text,
        maxLines: 2,
        style: homeToolbarTextStyle.copyWith(
          fontSize: 13 * AgendaUiScale.of(context),
        ),
      ),
    );
  }
}

class StudentFilterChip extends StatefulWidget {
  const StudentFilterChip({
    super.key,
    required this.students,
    required this.value,
    required this.onChanged,
  });

  final List<({String id, String name, String subject})> students;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  State<StudentFilterChip> createState() => _StudentFilterChipState();
}

class _StudentFilterChipState extends State<StudentFilterChip> {
  final _portal = OverlayPortalController();
  final _link = LayerLink();
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  late final AgendaInterruptObserver _interrupt;

  @override
  void initState() {
    super.initState();
    _interrupt = AgendaInterruptObserver(_hideMenu);
    WidgetsBinding.instance.addObserver(_interrupt);
  }

  void _hideMenu() {
    if (_portal.isShowing) _portal.hide();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(_interrupt);
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  String get _label {
    if (widget.value.isEmpty) return '全部学生';
    for (final item in widget.students) {
      if (item.id == widget.value) return item.name;
    }
    return '全部学生';
  }

  List<({String id, String name, String subject})> get _filtered {
    return [
      for (final item in widget.students)
        if (studentMatchesKeyword(
          name: item.name,
          subject: item.subject,
          query: _search.text,
        ))
          item,
    ];
  }

  void _select(String id) {
    widget.onChanged(id);
    _search.clear();
    _portal.hide();
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: (context) {
          final filtered = _filtered;
          return Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _portal.hide,
                  child: const SizedBox.expand(),
                ),
              ),
              CompositedTransformFollower(
                link: _link,
                showWhenUnlinked: false,
                targetAnchor: Alignment.bottomRight,
                followerAnchor: Alignment.topRight,
                offset: const Offset(0, 4),
                child: Material(
                  color: Colors.white,
                  elevation: 8,
                  borderRadius: BorderRadius.circular(10),
                  clipBehavior: Clip.antiAlias,
                  child: SizedBox(
                    width: 240,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                          child: TextField(
                            controller: _search,
                            focusNode: _searchFocus,
                            autofocus: true,
                            style: homeToolbarTextStyle.copyWith(
                              fontWeight: FontWeight.w500,
                            ),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: '搜索姓名 / 科目 / 拼音',
                              hintStyle: homeToolbarTextStyle.copyWith(
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF94A3B8),
                              ),
                              prefixIcon: IconButton(
                                tooltip: '搜索',
                                onPressed: () => _searchFocus.requestFocus(),
                                icon: const Icon(
                                  Icons.search,
                                  size: 18,
                                  color: homeToolbarTeal,
                                ),
                              ),
                              prefixIconConstraints: const BoxConstraints(
                                minWidth: 36,
                                minHeight: 32,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 8,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide:
                                    const BorderSide(color: _chipBorder),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide:
                                    const BorderSide(color: _chipBorder),
                              ),
                              focusedBorder: const OutlineInputBorder(
                                borderRadius:
                                    BorderRadius.all(Radius.circular(8)),
                                borderSide: BorderSide(color: homeToolbarTeal),
                              ),
                            ),
                            onChanged: (_) => setState(() {}),
                            onSubmitted: (_) {
                              final items = _filtered;
                              if (items.length == 1) {
                                _select(items.first.id);
                              }
                            },
                          ),
                        ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 240),
                          child: ListView(
                            shrinkWrap: true,
                            padding: const EdgeInsets.only(bottom: 6),
                            children: [
                              _menuTile(
                                id: '',
                                title: '全部学生',
                                selected: widget.value.isEmpty,
                              ),
                              if (filtered.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  child: Text(
                                    '无匹配学生',
                                    textAlign: TextAlign.center,
                                    style: homeToolbarTextStyle,
                                  ),
                                )
                              else
                                for (final item in filtered)
                                  _menuTile(
                                    id: item.id,
                                    title: item.name,
                                    selected: widget.value == item.id,
                                  ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
        child: InkWell(
          onTap: () {
            if (_portal.isShowing) {
              _portal.hide();
              return;
            }
            _search.clear();
            _portal.show();
          },
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: homeToolbarTextStyle.copyWith(
                    fontSize: 13 * AgendaUiScale.of(context),
                  ),
                ),
              ),
              Icon(
                Icons.arrow_drop_down,
                size: 20 * AgendaUiScale.of(context),
                color: homeToolbarTeal,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _menuTile({
    required String id,
    required String title,
    required bool selected,
  }) {
    return InkWell(
      onTap: () => _select(id),
      child: ColoredBox(
        color: selected ? const Color(0xFFECF5F2) : Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: homeToolbarTextStyle,
          ),
        ),
      ),
    );
  }
}
