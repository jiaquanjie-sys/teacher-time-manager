import 'dart:async';
import 'package:flutter/material.dart';
import 'package:teacher_time_manager/app/routes.dart';
import 'package:teacher_time_manager/official/cloud_workspace.dart';

const sidebarWidth = 60.0;

/// Compact icon navigation with an animated hover label outside the rail.
class AnimatedSidebar extends StatelessWidget {
  const AnimatedSidebar(
      {super.key,
      required this.selectedIndex,
      required this.onSelected,
      this.leading});
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    Widget item(AppSection section) => _RailButton(
        key: ValueKey(section),
        section: section,
        selected: selectedIndex == section.index,
        onTap: () => onSelected(section.index));
    return Material(
        color: Theme.of(context).navigationRailTheme.backgroundColor,
        child: SafeArea(
            child: Column(children: [
          const SizedBox(height: 12),
          if (leading != null) leading!,
          Expanded(
              child: SingleChildScrollView(
                  child: Column(children: [
            item(AppSection.home),
            item(AppSection.tutoring),
            item(AppSection.reviews),
            item(AppSection.stats),
            const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Divider(height: 1)),
            item(AppSection.schedule),
            item(AppSection.importTasks),
            const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Divider(height: 1)),
            item(AppSection.notifications),
          ]))),
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: PopupMenuButton<String>(
                tooltip: '账号与设置',
                offset: const Offset(52, -180),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
                popUpAnimationStyle: AnimationStyle(
                    duration: const Duration(milliseconds: 180),
                    reverseDuration: const Duration(milliseconds: 120)),
                onSelected: (value) {
                  if (value == 'settings') {
                    onSelected(AppSection.settings.index);
                    return;
                  }
                  final scope = CloudAccountScope.connectionOf(context);
                  if (value == 'diagnostics') {
                    scope?.openDiagnostics?.call();
                    return;
                  }
                  showDialog<void>(
                      context: context,
                      builder: (dialogContext) => AlertDialog(
                              title:
                                  Text(value == 'account' ? '账号与同步' : '关于与更新'),
                              content: SizedBox(
                                  width: 640,
                                  child: SingleChildScrollView(
                                      child: value == 'account'
                                          ? Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                  scope?.profilePanel ??
                                                      const Text('当前为本机模式'),
                                                  if (scope != null) ...[
                                                    const SizedBox(height: 16),
                                                    Text(scope.connectionOffline
                                                        ? '当前离线或正在校验，仅可查看'
                                                        : '已连接云端'),
                                                    TextButton.icon(
                                                        onPressed:
                                                            scope.reconnect ==
                                                                    null
                                                                ? null
                                                                : () {
                                                                    Navigator.pop(
                                                                        dialogContext);
                                                                    scope
                                                                        .reconnect!();
                                                                  },
                                                        icon: const Icon(
                                                            Icons.sync),
                                                        label: const Text(
                                                            '连接与同步')),
                                                  ],
                                                ])
                                          : (scope?.updatePanel ??
                                              const Text('请在设置中查看版本信息')))),
                              actions: [
                                TextButton(
                                    onPressed: () =>
                                        Navigator.pop(dialogContext),
                                    child: const Text('关闭'))
                              ]));
                },
                itemBuilder: (context) => [
                  if (CloudAccountScope.connectionOf(context)
                          ?.openDiagnostics !=
                      null)
                    const PopupMenuItem(
                        value: 'diagnostics',
                        child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.troubleshoot),
                            title: Text('用户问题排查'))),
                  const PopupMenuItem(
                      value: 'account',
                      child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.person_outline),
                          title: Text('账号与同步'))),
                  const PopupMenuDivider(),
                  const PopupMenuItem(
                      value: 'settings',
                      child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.settings_outlined),
                          title: Text('设置'))),
                  const PopupMenuItem(
                      value: 'updates',
                      child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.system_update_alt),
                          title: Text('关于与更新'))),
                ],
                child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                                color:
                                    selectedIndex == AppSection.settings.index
                                        ? Theme.of(context).colorScheme.primary
                                        : Colors.transparent)),
                        child: CircleAvatar(
                            radius: 15,
                            backgroundColor: Theme.of(context)
                                .colorScheme
                                .secondaryContainer,
                            foregroundColor: Theme.of(context)
                                .colorScheme
                                .onSecondaryContainer,
                            child:
                                const Icon(Icons.person_rounded, size: 19)))),
              )),
          const SizedBox(height: 8),
        ])));
  }
}

class _RailButton extends StatefulWidget {
  const _RailButton(
      {super.key,
      required this.section,
      required this.selected,
      required this.onTap});
  final AppSection section;
  final bool selected;
  final VoidCallback onTap;
  @override
  State<_RailButton> createState() => _RailButtonState();
}

class _RailButtonState extends State<_RailButton>
    with SingleTickerProviderStateMixin {
  final _portal = OverlayPortalController();
  final _link = LayerLink();
  late final AnimationController _motion = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 150),
      reverseDuration: const Duration(milliseconds: 100));
  Timer? _delay;
  bool _hover = false, _focus = false, _pressed = false;

  void _showLabel() {
    _delay?.cancel();
    _delay = Timer(const Duration(milliseconds: 180), () {
      if (!mounted || (!_hover && !_focus)) return;
      _portal.show();
      _motion.forward();
    });
  }

  void _hideLabel() {
    _delay?.cancel();
    _motion.reverse().whenComplete(() {
      if (mounted && !_hover && !_focus) _portal.hide();
    });
  }

  @override
  void dispose() {
    _delay?.cancel();
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = scheme.onSecondaryContainer;
    final muted = scheme.onSurfaceVariant;
    // Buttons stay solid; only the surrounding rail reveals the wallpaper.
    final base = scheme.surfaceContainerLow;
    final background = widget.selected
        ? scheme.secondaryContainer
        : (_hover || _focus)
            ? Color.alphaBlend(scheme.primary.withValues(alpha: .06), base)
            : base;
    final iconColor = widget.selected
        ? ink
        : (_hover || _focus)
            ? scheme.onSurface
            : muted;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final duration = Duration(milliseconds: reduced ? 0 : 220);
    final icon = widget.section == AppSection.home && widget.selected
        ? Icons.home_rounded
        : widget.section.icon;
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: CompositedTransformTarget(
            link: _link,
            child: OverlayPortal(
                controller: _portal,
                overlayChildBuilder: (context) => Positioned(
                    left: 0,
                    top: 0,
                    child: CompositedTransformFollower(
                        link: _link,
                        showWhenUnlinked: false,
                        targetAnchor: Alignment.centerRight,
                        followerAnchor: Alignment.centerLeft,
                        offset: const Offset(10, 0),
                        child: IgnorePointer(
                            child: FadeTransition(
                                opacity: reduced
                                    ? const AlwaysStoppedAnimation(1)
                                    : _motion,
                                child: SlideTransition(
                                    position: reduced
                                        ? const AlwaysStoppedAnimation(
                                            Offset.zero)
                                        : Tween(begin: const Offset(-0.08, 0), end: Offset.zero)
                                            .animate(CurvedAnimation(
                                                parent: _motion,
                                                curve: Curves.easeOutCubic)),
                                    child: Material(
                                        color: const Color(0xFF191C1E),
                                        elevation: 5,
                                        shadowColor: Colors.black26,
                                        borderRadius: BorderRadius.circular(15),
                                        child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 16, vertical: 11),
                                            child: Text(widget.section.label,
                                                style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500))))))))),
                child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    onEnter: (_) {
                      setState(() => _hover = true);
                      _showLabel();
                    },
                    onExit: (_) {
                      setState(() {
                        _hover = false;
                        _pressed = false;
                      });
                      if (!_focus) _hideLabel();
                    },
                    child: AnimatedPadding(
                        duration: duration,
                        curve: Curves.easeOutCubic,
                        padding: EdgeInsets.symmetric(vertical: _hover && !reduced ? 4 : 0),
                        child: Semantics(
                            label: widget.section.label,
                            selected: widget.selected,
                            button: true,
                            child: AnimatedScale(
                                scale: _pressed ? 0.94 : (_hover && !reduced ? 1.10 : 1),
                                duration: duration,
                                curve: Curves.easeOutCubic,
                                child: AnimatedContainer(
                                    duration: duration,
                                    curve: Curves.easeInOutCubic,
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(22), border: Border.all(color: _focus ? scheme.primary : Colors.transparent)),
                                    child: InkWell(
                                        borderRadius: BorderRadius.circular(22),
                                        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
                                        hoverColor: Colors.transparent,
                                        focusColor: Colors.transparent,
                                        onFocusChange: (v) {
                                          setState(() => _focus = v);
                                          if (v) {
                                            _showLabel();
                                          } else if (!_hover) {
                                            _hideLabel();
                                          }
                                        },
                                        onHighlightChanged: (v) => setState(() => _pressed = v),
                                        onTap: widget.onTap,
                                        splashColor: Colors.transparent,
                                        highlightColor: Colors.transparent,
                                        child: Stack(alignment: Alignment.center, children: [
                                          TweenAnimationBuilder<Color?>(
                                              duration: duration,
                                              curve: Curves.easeInOutCubic,
                                              tween: ColorTween(end: iconColor),
                                              builder: (context, color, _) =>
                                                  Icon(icon,
                                                      size: 22, color: color)),
                                          Positioned(
                                              right: 7,
                                              top: 7,
                                              child: AnimatedScale(
                                                  scale:
                                                      widget.selected ? 1 : 0,
                                                  duration: duration,
                                                  curve: Curves.easeOutCubic,
                                                  child: Container(
                                                      width: 5,
                                                      height: 5,
                                                      decoration: BoxDecoration(
                                                          color: scheme.primary,
                                                          shape: BoxShape
                                                              .circle)))),
                                        ]))))))))));
  }
}

