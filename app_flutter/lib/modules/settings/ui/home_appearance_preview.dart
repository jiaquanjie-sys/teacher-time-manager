import 'package:teacher_time_manager/app/appearance_backdrop.dart';
import 'package:flutter/material.dart';
import 'package:teacher_time_manager/app/animated_sidebar.dart';
import 'package:teacher_time_manager/app/theme.dart';
import 'package:teacher_time_manager/domain/models/appearance.dart';

/// Side-effect-free miniature: shared theme, wallpaper and surface resolution.
class HomeAppearancePreview extends StatelessWidget {
  const HomeAppearancePreview({super.key, required this.appearance});
  final ResolvedAppearance appearance;
  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('首页外观预览', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        const Text('示意布局 · 拖动滑块即时预览', style: TextStyle(fontSize: 12)),
        if (!appearance.hasWallpaper)
          const Text('设置壁纸后，区域透明度才会生效。', style: TextStyle(fontSize: 12)),
        const SizedBox(height: 12),
        ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AspectRatio(
                aspectRatio: 960 / 640,
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: SizedBox(
                      width: 960,
                      height: 640,
                      child: Theme(
                          data: buildAppTheme(appearance),
                          child: Builder(builder: (context) {
                            final ink = readableInkOn(appearance.cardColor);
                            Widget panel(String title, Widget child,
                                    {Color? color}) =>
                                Container(
                                    padding: const EdgeInsets.all(22),
                                    decoration: BoxDecoration(
                                        color: color ?? appearance.cardColor,
                                        borderRadius:
                                            BorderRadius.circular(18)),
                                    child: DefaultTextStyle(
                                        style:
                                            TextStyle(color: ink, fontSize: 18),
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(title,
                                                  style: const TextStyle(
                                                      fontSize: 22,
                                                      fontWeight:
                                                          FontWeight.w600)),
                                              const SizedBox(height: 20),
                                              Expanded(child: child)
                                            ])));
                            return Material(
                                color: appearance.preset.scaffold,
                                child: WorkspaceBackdrop(
                                    appearance: appearance,
                                    child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          Row(children: [
                                            SizedBox(
                                                width: sidebarWidth,
                                                child: IgnorePointer(
                                                    child: AnimatedSidebar(
                                                        selectedIndex: 0,
                                                        onSelected: (_) {}))),
                                            Expanded(
                                                child: ColoredBox(
                                                    color: appearance
                                                                .hasWallpaper &&
                                                            !appearance
                                                                .skin.coverBlank
                                                        ? Colors.transparent
                                                        : appearance
                                                            .scaffoldColor,
                                                    child: Padding(
                                                        padding:
                                                            const EdgeInsets
                                                                .all(24),
                                                        child: Column(
                                                            children: [
                                                              Row(children: [
                                                                Text('我的工作台',
                                                                    style: TextStyle(
                                                                        fontSize:
                                                                            27,
                                                                        color: readableInkOn(
                                                                            appearance.scaffoldColor))),
                                                                const Spacer(),
                                                                const Icon(Icons
                                                                    .refresh)
                                                              ]),
                                                              const SizedBox(
                                                                  height: 20),
                                                              Expanded(
                                                                  child: Row(
                                                                      crossAxisAlignment:
                                                                          CrossAxisAlignment
                                                                              .stretch,
                                                                      children: [
                                                                    Expanded(
                                                                        flex: 3,
                                                                        child: panel(
                                                                            '本周安排',
                                                                            Column(children: [
                                                                              Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                                                                                for (final day in [
                                                                                  '一',
                                                                                  '二',
                                                                                  '三',
                                                                                  '四',
                                                                                  '五'
                                                                                ])
                                                                                  Text('周$day')
                                                                              ]),
                                                                              const SizedBox(height: 18),
                                                                              Expanded(
                                                                                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                                                                for (var i = 0; i < 5; i++)
                                                                                  Expanded(
                                                                                      child: Container(
                                                                                          margin: const EdgeInsets.all(5),
                                                                                          decoration: BoxDecoration(border: Border(left: BorderSide(color: ink.withValues(alpha: .1)))),
                                                                                          child: Column(children: [
                                                                                            SizedBox(height: i.isEven ? 25 : 95),
                                                                                            Container(height: 100, padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: Color.alphaBlend(appearance.blockTint ?? Colors.transparent, Theme.of(context).colorScheme.secondaryContainer), borderRadius: BorderRadius.circular(9)), child: const Text('课程\n安排'))
                                                                                          ]))),
                                                                              ])),
                                                                            ]),
                                                                            color: appearance.agendaColor)),
                                                                    const SizedBox(
                                                                        width:
                                                                            18),
                                                                    Expanded(
                                                                        flex: 2,
                                                                        child: Column(
                                                                            children: [
                                                                              Expanded(
                                                                                  child: panel(
                                                                                      '辅导统计',
                                                                                      const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                                                                        Text('月总薪资        月总课时'),
                                                                                        SizedBox(height: 18),
                                                                                        Text('已上薪资        已上课时')
                                                                                      ]))),
                                                                              const SizedBox(height: 18),
                                                                              Expanded(child: panel('待办事项', const Text('查看与安排今日任务'))),
                                                                            ])),
                                                                  ])),
                                                            ])))),
                                          ]),
                                        ])));
                          }))),
                ))),
      ]);
}
