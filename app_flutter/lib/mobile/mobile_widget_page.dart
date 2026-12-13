import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'mobile_calendar.dart';
import 'mobile_store.dart';
import 'mobile_widget.dart';

const _channel = MethodChannel('top.teacherdesk/agenda_widgets');

class WidgetSettingsPage extends StatefulWidget {
  const WidgetSettingsPage({
    super.key,
    required this.view,
    required this.onRemember,
  });

  final MobileSnapshot view;
  final Future<void> Function(MobileSnapshot next) onRemember;

  @override
  State<WidgetSettingsPage> createState() => _WidgetSettingsPageState();
}

class _WidgetSettingsPageState extends State<WidgetSettingsPage> {
  List<int> _ids = const [];
  int? _selected;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!Platform.isAndroid) {
      setState(() => _error = '桌面卡片只在安卓桌面提供。');
      return;
    }
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('list');
      final ids = [for (final item in raw ?? const []) (item as num).toInt()];
      if (!mounted) return;
      setState(() {
        _ids = ids;
        _selected = ids.isEmpty ? null : (_selected != null && ids.contains(_selected) ? _selected : ids.first);
        _error = ids.isEmpty ? '还没有桌面卡片。在手机桌面长按空白处，选择小组件，添加“时间工作台”。' : null;
      });
      final known = widget.view.widgets.map((item) => item.id).toSet();
      final missing = [
        for (final id in ids)
          if (!known.contains(id)) WidgetConfig(id: id)
      ];
      if (missing.isNotEmpty) {
        await widget.onRemember(widget.view.copyWith(
            widgets: [...widget.view.widgets, ...missing]));
      }
    } catch (e) {
      if (mounted) setState(() => _error = '无法读取桌面卡片：$e');
    }
  }

  WidgetConfig _config() {
    final id = _selected;
    if (id == null) return const WidgetConfig(id: 0);
    for (final item in widget.view.widgets) {
      if (item.id == id) return item;
    }
    return WidgetConfig(id: id);
  }

  Future<void> _save(WidgetConfig next) async {
    if (_selected == null) return;
    await widget.onRemember(widget.view.copyWith(
        widgets: WidgetConfig.upsert(widget.view.widgets, next)));
  }

  @override
  Widget build(BuildContext context) {
    final config = _config();
    final preview = agendaWidgetDocument(
        signedIn: true,
        synced: widget.view.synced,
        coverageStart: widget.view.coverageStart,
        coverageEnd: widget.view.coverageEnd,
        events: widget.view.events,
        configs: [config],
        now: DateTime.now());
    final card = ((preview['widgets'] as Map)['${config.id}'] as Map?) ??
        (preview['widgets'] as Map)['default'] as Map? ??
        const {};
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('桌面卡片', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      const Text('每张卡片单独保存日/周、日期、时段、课程类型和金额显隐。金额默认隐藏。'),
      if (_error != null) ...[
        const SizedBox(height: 12),
        Text(_error!),
      ],
      if (_ids.length > 1)
        DropdownButton<int>(
            isExpanded: true,
            value: _selected,
            items: [
              for (final id in _ids)
                DropdownMenuItem(value: id, child: Text('卡片 $id'))
            ],
            onChanged: (value) => setState(() => _selected = value)),
      const SizedBox(height: 12),
      _preview(card),
      const SizedBox(height: 16),
      SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'day', label: Text('日视图')),
            ButtonSegment(value: 'week', label: Text('周视图')),
          ],
          selected: {config.mode},
          onSelectionChanged: (value) =>
              _save(config.copyWith(mode: value.first))),
      SwitchListTile(
          title: Text(config.week ? '跟随当前周' : '跟随今天'),
          value: config.follow,
          onChanged: (value) => _save(config.copyWith(follow: value))),
      if (!config.follow)
        ListTile(
            title: const Text('固定开始日期'),
            subtitle: Text(config.fixedStart.isEmpty ? '未选择' : config.fixedStart),
            onTap: () async {
              final picked = await showDatePicker(
                  context: context,
                  initialDate: DateTime.now(),
                  firstDate: DateTime.now().subtract(const Duration(days: 120)),
                  lastDate: DateTime.now().add(const Duration(days: 210)));
              if (picked == null) return;
              final iso =
                  '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
              await _save(config.copyWith(
                  fixedStart: iso,
                  fixedEnd: config.fixedEnd.isEmpty ? iso : config.fixedEnd));
            }),
      const SizedBox(height: 8),
      const Text('课程筛选'),
      const SizedBox(height: 8),
      Row(children: [
        for (final filter in CourseFilter.values)
          Expanded(
              child: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilledButton.tonal(
                      onPressed: () => _save(config.copyWith(
                          filter: courseFilterName(filter))),
                      child: Text(courseFilterLabel(filter))))),
      ]),
      SwitchListTile(
          title: const Text('显示预计课酬'),
          subtitle: const Text('默认关闭。关闭后预览和桌面都不出现金额。'),
          value: config.showPay,
          onChanged: (value) => _save(config.copyWith(showPay: value))),
      const SizedBox(height: 8),
      const Text('后台刷新受系统限制，不能保证每分钟更新。跨日、重启或同步成功后会更新。'),
    ]);
  }

  Widget _preview(Map card) {
    final days = (card['days'] as List?) ?? const [];
    final rows = (card['rows'] as List?) ?? const [];
    return Material(
        color: const Color(0xfff1f8f6),
        borderRadius: BorderRadius.circular(20),
        child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${card['title'] ?? '今日安排'}',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              Text('${card['subtitle'] ?? ''}',
                  style: const TextStyle(fontSize: 12, color: Color(0xff607570))),
              if (days.length == 7)
                Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(children: [
                      for (final day in days)
                        Expanded(
                            child: Text(
                                '${(day as Map)['label']}\n${day['date']}\n${day['compact']}',
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 11))),
                    ])),
              for (final row in rows)
                Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('${(row as Map)['text']}')),
              if (card['pay'] != null)
                Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text('预计课酬 ${card['pay']}',
                        style: const TextStyle(fontWeight: FontWeight.w700))),
              if (card['missing'] == true)
                const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('尚未缓存')),
            ])));
  }
}
