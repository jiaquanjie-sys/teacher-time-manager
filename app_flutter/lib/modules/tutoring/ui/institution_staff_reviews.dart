import 'package:flutter/material.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;
import 'package:teacher_time_manager/data/db/write_access.dart';
import 'package:teacher_time_manager/data/repositories/institution_staff_review_repository.dart';

Future<void> showInstitutionStaffReviews(BuildContext context, Database db,
        String institutionId, String institutionName) =>
    showDialog<void>(
      context: context,
      builder: (_) => InstitutionStaffReviewsPanel(
          db: db, institutionId: institutionId, name: institutionName),
    );

class InstitutionStaffReviewsPanel extends StatefulWidget {
  const InstitutionStaffReviewsPanel(
      {super.key,
      required this.db,
      required this.institutionId,
      required this.name,
      this.role,
      this.embedded = false});
  final Database db;
  final String institutionId, name;
  final String? role;
  final bool embedded;
  @override
  State<InstitutionStaffReviewsPanel> createState() => _StaffReviewsState();
}

class _StaffReviewsState extends State<InstitutionStaffReviewsPanel> {
  late final repo = InstitutionStaffReviewRepository(widget.db);
  String filter = 'all';
  String roleLabel(String role) => role == 'consultant' ? '课程顾问' : '班主任';

  Future<void> edit([Map<String, Object?>? review]) async {
    try {
      assertDatabaseWritable(widget.db);
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(userErrorMessage(e))));
      return;
    }
    final name =
        TextEditingController(text: review?['staff_name'] as String? ?? '');
    final comment =
        TextEditingController(text: review?['comment'] as String? ?? '');
    var role = widget.role ?? review?['role'] as String? ?? 'consultant';
    var rating = review?['rating'] as int?;
    String? error;
    try {
      final route = DialogRoute<void>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => StatefulBuilder(
              builder: (_, update) => AlertDialog(
                    title: Text(review == null ? '新增人员评价' : '修改人员评价'),
                    content: SizedBox(
                        width: 480,
                        child: SingleChildScrollView(
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                              Text(widget.name),
                              if (widget.role == null)
                                DropdownButtonFormField<String>(
                                    initialValue: role,
                                    decoration: const InputDecoration(
                                        labelText: '评价对象'),
                                    items: const [
                                      DropdownMenuItem(
                                          value: 'consultant',
                                          child: Text('课程顾问')),
                                      DropdownMenuItem(
                                          value: 'head_teacher',
                                          child: Text('班主任'))
                                    ],
                                    onChanged: (v) => update(() => role = v!)),
                              if (widget.role != null)
                                Text(roleLabel(widget.role!)),
                              TextField(
                                  controller: name,
                                  maxLength: 80,
                                  decoration:
                                      const InputDecoration(labelText: '人员姓名')),
                              const Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text('评分（必选）')),
                              Row(
                                  children: List.generate(
                                      5,
                                      (i) => IconButton(
                                          tooltip: '${i + 1}星',
                                          onPressed: () =>
                                              update(() => rating = i + 1),
                                          icon: Icon(
                                              rating != null && i < rating!
                                                  ? Icons.star
                                                  : Icons.star_border,
                                              color: Colors.amber.shade800)))),
                              Text(rating == null
                                  ? '请选择1至5星'
                                  : '$rating星 · ${[
                                      '很不满意',
                                      '不满意',
                                      '一般',
                                      '满意',
                                      '非常满意'
                                    ][rating! - 1]}'),
                              TextField(
                                  controller: comment,
                                  maxLength: 2000,
                                  minLines: 3,
                                  maxLines: 6,
                                  decoration: const InputDecoration(
                                      labelText: '文字点评（选填）',
                                      hintText: '可记录沟通响应、排课配合、跟进情况等实际体验')),
                              if (error != null)
                                Text(error!,
                                    style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .error)),
                            ]))),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(dialogContext),
                          child: const Text('取消')),
                      FilledButton(
                          onPressed: () {
                            if (rating == null) {
                              update(() => error = '请选择评分');
                              return;
                            }
                            try {
                              repo.save(
                                  id: review?['id'] as String?,
                                  institutionId: widget.institutionId,
                                  name: name.text,
                                  role: role,
                                  rating: rating!,
                                  comment: comment.text);
                              Navigator.pop(dialogContext);
                            } catch (e) {
                              update(() => error = userErrorMessage(e));
                            }
                          },
                          child: const Text('保存评价'))
                    ],
                  )));
      await Navigator.of(context).push(route);
      await route.completed;
      if (mounted) setState(() {});
    } finally {
      name.dispose();
      comment.dispose();
    }
  }

  Future<void> remove(Map<String, Object?> review) async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('删除评价'),
                content: Text('确认删除对${review['staff_name']}的这条评价？'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('取消')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('删除'))
                ]));
    if (confirmed != true || !mounted) return;
    try {
      repo.delete(review['id'] as String, widget.institutionId);
      setState(() {});
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(userErrorMessage(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = repo
        .list(widget.institutionId)
        .where((r) => widget.role != null
            ? r['role'] == widget.role
            : filter == 'all' || r['role'] == filter)
        .toList();
    final summaries = <String, List<int>>{};
    for (final r in rows) {
      summaries
          .putIfAbsent('${roleLabel(r['role'] as String)} · ${r['staff_name']}',
              () => [])
          .add(r['rating'] as int);
    }
    final writable =
        widget.db.select('PRAGMA query_only').first['query_only'] == 0;
    final content =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('个人点评记录，随账号同步。评分范围1～5星。'),
      const SizedBox(height: 12),
      if (widget.role == null)
        Wrap(spacing: 8, children: [
          for (final value in ['all', 'consultant', 'head_teacher'])
            ChoiceChip(
                label: Text(value == 'all' ? '全部' : roleLabel(value)),
                selected: filter == value,
                onSelected: (_) => setState(() => filter = value))
        ]),
      const SizedBox(height: 12),
      if (rows.isNotEmpty)
        Text(
            '共${rows.length}条 · 平均 ${(rows.fold<int>(0, (sum, r) => sum + (r['rating'] as int)) / rows.length).toStringAsFixed(1)}星'),
      Expanded(
          child: ListView(children: [
        if (rows.isEmpty)
          const Padding(
              padding: EdgeInsets.all(24),
              child: Text('还没有评价，点击“新增评价”记录合作体验。')),
        for (final entry in summaries.entries)
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                  '${entry.key}：${(entry.value.reduce((a, b) => a + b) / entry.value.length).toStringAsFixed(1)}星（${entry.value.length}条）')),
        for (final r in rows)
          Card(
              child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Expanded(
                              child: Text(
                                  '${r['staff_name']} · ${roleLabel(r['role'] as String)}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold))),
                          Text('${'★' * (r['rating'] as int)} ${r['rating']}星'),
                          if (writable) ...[
                            IconButton(
                                tooltip: '修改评价',
                                onPressed: () => edit(r),
                                icon: const Icon(Icons.edit_outlined)),
                            IconButton(
                                tooltip: '删除评价',
                                onPressed: () => remove(r),
                                icon: const Icon(Icons.delete_outline))
                          ]
                        ]),
                        if ((r['comment'] as String).isNotEmpty)
                          SelectableText(r['comment'] as String),
                        Text(
                            '更新于 ${DateTime.parse(r['updated_at'] as String).toLocal().toString().split('.').first}',
                            style: Theme.of(context).textTheme.bodySmall),
                      ]))),
      ])),
    ]);
    final addButton = FilledButton.icon(
        onPressed: writable ? edit : null,
        icon: const Icon(Icons.add),
        label: Text(
            widget.role == null ? '新增评价' : '评价${roleLabel(widget.role!)}'));
    if (widget.embedded) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
              child: Text('${widget.name} · ${roleLabel(widget.role!)}',
                  style: Theme.of(context).textTheme.titleMedium)),
          addButton
        ]),
        const SizedBox(height: 12),
        Expanded(child: content),
      ]);
    }
    return AlertDialog(
        title: Text('${widget.name} · 人员评价'),
        content: SizedBox(width: 720, height: 520, child: content),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('关闭')),
          addButton
        ]);
  }
}
