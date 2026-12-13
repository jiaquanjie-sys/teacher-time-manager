import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'mobile_calendar.dart';
import 'mobile_event.dart';

class CourseDetailPage extends StatefulWidget {
  const CourseDetailPage({
    super.key,
    required this.event,
    required this.hidePay,
    required this.leadMinutes,
    required this.remindersOn,
    required this.onToggleHide,
  });

  final MobileEvent event;
  final bool hidePay;
  final int leadMinutes;
  final bool remindersOn;
  final VoidCallback onToggleHide;

  @override
  State<CourseDetailPage> createState() => _CourseDetailPageState();
}

class _CourseDetailPageState extends State<CourseDetailPage> {
  late bool hidePay = widget.hidePay;

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final school = event.kind == MobileKind.school;
    final tutoring = event.kind == MobileKind.tutoring;
    final rows = <(String, String)>[
      if (school || tutoring)
        (school ? '上课班级' : '班级 / 学生', _text(event.className)),
      ('上课地点', _text(event.location)),
      if (event.institution.isNotEmpty) ('机构', event.institution),
      if (event.periodLabel.isNotEmpty) ('课程节次', '第 ${event.periodLabel} 节'),
      if (event.semesterName.isNotEmpty)
        ('当前学期', event.semesterName),
      if (event.teachingWeek != null) ('教学周次', '第 ${event.teachingWeek} 周'),
      if (event.rescheduled || statusLabel(event).isNotEmpty)
        ('课程状态', statusLabel(event).isEmpty ? '已调课' : statusLabel(event)),
      if (event.durationMinutes != null)
        (tutoring ? '计费时长' : '时长', '${event.durationMinutes} 分钟'),
      (
        '课前提醒',
        widget.remindersOn ? '提前 ${widget.leadMinutes} 分钟' : '未开启'
      ),
    ];
    return Scaffold(
        appBar: AppBar(title: const Text('课程详情')),
        body: ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 32), children: [
          Text(event.kindLabel,
              style: TextStyle(
                  color: _kindColor(event.kind), fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(event.title, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(
              '${DateFormat('y年M月d日 EEEE', 'zh_CN').format(event.start)}  ${DateFormat('HH:mm').format(event.start)}–${DateFormat('HH:mm').format(event.end)}'),
          const SizedBox(height: 16),
          for (final row in rows)
            Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 96, child: Text(row.$1)),
                      Expanded(child: Text(row.$2)),
                    ])),
          if (event.notes.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text('备注'),
            const SizedBox(height: 4),
            SelectableText(event.notes),
          ],
          if (school || tutoring) ...[
            const SizedBox(height: 20),
            _pay(context),
          ],
          const SizedBox(height: 16),
          const Text('来自电脑端资料。手机只查看，修改请在电脑同步后更新。',
              style: TextStyle(fontSize: 12, color: Color(0xff607570))),
        ]));
  }

  Widget _pay(BuildContext context) {
    final event = widget.event;
    final trust = event.payTrust;
    final amount = hidePay
        ? '已隐藏'
        : trust == PayTrust.lesson && event.payFen != null
            ? formatFen(event.payFen!)
            : '待核算';
    return Material(
        color: const Color(0xffedf3fc),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Expanded(child: Text('本次预计课酬')),
                IconButton(
                    tooltip: hidePay ? '显示金额' : '隐藏金额',
                    onPressed: () {
                      setState(() => hidePay = !hidePay);
                      widget.onToggleHide();
                    },
                    icon: Icon(hidePay
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined)),
              ]),
              Text(amount,
                  style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 6),
              Text(hidePay ? '金额已隐藏' : (event.paySummary.isEmpty ? '待核算' : event.paySummary)),
              if (!hidePay && event.settled && event.payFen != null)
                Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('已结算 ${formatFen(event.payFen!)}')),
            ])));
  }
}

String _text(String value) => value.trim().isEmpty ? '未填写' : value.trim();

Color _kindColor(MobileKind kind) => switch (kind) {
      MobileKind.school => const Color(0xff386cc6),
      MobileKind.tutoring => const Color(0xff1f8a4c),
      MobileKind.other => const Color(0xff607570),
    };
