import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/review_media.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/review_feed.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/services/student_search.dart';

class SharedReviewsPage extends StatefulWidget {
  const SharedReviewsPage(
      {super.key, required this.database, required this.client});
  final Database database;
  final CloudClient client;
  @override
  State<SharedReviewsPage> createState() => _SharedReviewsPageState();
}

class _SharedReviewsPageState extends State<SharedReviewsPage> {
  List<Map<String, dynamic>> institutions = [];
  String? selectedName;
  String role = 'consultant', query = '';
  String? expandedId;
  int feedRevision = 0;
  final expandedRow = GlobalKey();
  final search = TextEditingController();
  Map<String, dynamic>? data;
  String? error;
  bool loading = true;
  int requestVersion = 0;
  bool get writable =>
      widget.database.select('PRAGMA query_only').first['query_only'] == 0;
  String get roleName => role == 'consultant' ? '课程顾问' : '班主任';
  Map<String, dynamic>? get selected =>
      institutions.where((i) => i['name'] == selectedName).firstOrNull;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  String reviewsPath(String institutionId, String reviewRole,
          {String? staffId, int page = 1}) =>
      '/v1/reviews?${Uri(queryParameters: {
            'institutionId': institutionId,
            'role': reviewRole,
            'page': '$page',
            if (staffId != null) 'staffId': staffId
          }).query}';
  Future<void> load({bool catalog = true}) async {
    final version = ++requestVersion;
    setState(() {
      loading = true;
      error = null;
      data = null;
    });
    try {
      if (catalog) {
        final result =
            await widget.client.request('GET', '/v1/review-institutions');
        if (!mounted || version != requestVersion) return;
        institutions = (result['rows'] as List)
            .map((r) => Map<String, dynamic>.from(r as Map))
            .toList();
        if (!institutions.any((i) => i['name'] == selectedName)) {
          selectedName = institutions.firstOrNull?['name'] as String?;
        }
      }
      final current = selected;
      final result = current == null
          ? <String, dynamic>{}
          : await widget.client
              .request('GET', reviewsPath(current['id'] as String, role));
      if (mounted && version == requestVersion) {
        setState(() {
          data = result;
          loading = false;
        });
      }
    } catch (e) {
      if (mounted && version == requestVersion) {
        setState(() {
          error = userErrorMessage(e);
          loading = false;
        });
      }
    }
  }

  void changeSelection({String? institution, String? newRole}) {
    if (institution != null) selectedName = institution;
    if (newRole != null) role = newRole;
    expandedId = null;
    search.clear();
    query = '';
    load(catalog: false);
  }

  Future<void> addStaff({String? initialName}) async {
    if (selected == null || !writable) return;
    final institution = selectedName!, reviewRole = role;
    final name = TextEditingController(text: initialName ?? '');
    bool saving = false, saved = false;
    String? dialogError, status;
    final route = DialogRoute<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => StatefulBuilder(
            builder: (_, update) => AlertDialog(
                  title:
                      Text('添加${reviewRole == 'consultant' ? '课程顾问' : '班主任'}'),
                  content: SizedBox(
                      width: 420,
                      child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(institution),
                            TextField(
                                controller: name,
                                enabled: !saving,
                                maxLength: 80,
                                autofocus: true,
                                decoration:
                                    const InputDecoration(labelText: '人员姓名')),
                            const Text('提交后待管理员审核，通过后可在人员列表找到并评价。'),
                            if (dialogError != null)
                              Text(dialogError!,
                                  style: TextStyle(
                                      color: Theme.of(ctx).colorScheme.error)),
                          ])),
                  actions: [
                    TextButton(
                        onPressed: saving ? null : () => Navigator.pop(ctx),
                        child: const Text('取消')),
                    FilledButton(
                        onPressed: saving
                            ? null
                            : () async {
                                if (name.text.trim().isEmpty) {
                                  update(() => dialogError = '请输入人员姓名');
                                  return;
                                }
                                update(() {
                                  saving = true;
                                  dialogError = null;
                                });
                                try {
                                  final result = await widget.client.request(
                                      'POST', '/v1/review-staff', {
                                    'institutionName': institution,
                                    'role': reviewRole,
                                    'name': name.text.trim()
                                  });
                                  status = result['status'] as String?;
                                  saved = true;
                                  if (ctx.mounted) Navigator.pop(ctx);
                                } catch (e) {
                                  if (ctx.mounted) {
                                    update(() {
                                      saving = false;
                                      dialogError = userErrorMessage(e);
                                    });
                                  }
                                }
                              },
                        child: Text(saving ? '提交中…' : '提交审核'))
                  ],
                )));
    try {
      await Navigator.of(context).push(route);
      await route.completed;
    } finally {
      name.dispose();
    }
    if (saved && mounted) {
      await load();
      message(status == 'approved' ? '该人员已存在，请在列表中点击资料卡评价' : '已提交人员审核，通过后可评价');
    }
  }

  Future<void> openPerson(Map<String, dynamic> person) async {
    final institution = selected, reviewRole = role;
    if (institution == null) return;
    final institutionName = institution['name'] as String,
        institutionId = institution['id'] as String,
        staffId = person['id'] as String;
    try {
      final details = await widget.client.request(
          'GET', reviewsPath(institutionId, reviewRole, staffId: staffId));
      if (!mounted) return;
      if (!writable) return;
      final mine = details['mine'] as Map?;
      final comment =
          TextEditingController(text: mine?['comment'] as String? ?? '');
      final images = List<String>.from(mine?['images'] as List? ?? []);
      int? rating = mine?['rating'] as int?;
      bool saving = false, saved = false;
      String? dialogError;
      final route = DialogRoute<void>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => StatefulBuilder(
              builder: (_, update) => AlertDialog(
                    title: Text(mine == null ? '发表匿名评价' : '修改我的评价'),
                    content: SizedBox(
                        width: 480,
                        child: SingleChildScrollView(
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: avatar(person['name'] as String),
                                  title: Text(person['name'] as String),
                                  subtitle: Text(
                                      '$institutionName · ${reviewRole == 'consultant' ? '课程顾问' : '班主任'}')),
                              Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: List.generate(
                                      10,
                                      (i) => ChoiceChip(
                                          label: Text('${i + 1}分'),
                                          selected: rating == i + 1,
                                          onSelected: saving
                                              ? null
                                              : (_) => update(
                                                  () => rating = i + 1)))),
                              TextField(
                                  controller: comment,
                                  enabled: !saving,
                                  maxLength: 2000,
                                  minLines: 3,
                                  maxLines: 6,
                                  decoration: const InputDecoration(
                                      labelText: '文字点评（选填）')),
                              Wrap(spacing: 8, runSpacing: 8, children: [
                                for (final source in images)
                                  Stack(children: [
                                    ReviewImage(
                                        key: ValueKey(source),
                                        source: source,
                                        client: widget.client,
                                        size: 72),
                                    Positioned(
                                        right: 0,
                                        top: 0,
                                        child: IconButton(
                                            tooltip: '移除图片',
                                            onPressed: saving
                                                ? null
                                                : () => update(() =>
                                                    images.remove(source)),
                                            icon: const Icon(Icons.close,
                                                size: 18)))
                                  ])
                              ]),
                              Wrap(children: [
                                TextButton.icon(
                                    onPressed: saving
                                        ? null
                                        : () async {
                                            try {
                                              final added =
                                                  await pickReviewImages();
                                              if (!ctx.mounted) return;
                                              if (images.length + added.length >
                                                  6) {
                                                throw Exception('最多6张图片');
                                              }
                                              update(
                                                  () => images.addAll(added));
                                            } catch (e) {
                                              if (ctx.mounted) {
                                                update(
                                                    () => dialogError = userErrorMessage(e));
                                              }
                                            }
                                          },
                                    icon: const Icon(Icons.image_outlined),
                                    label: const Text('上传图片')),
                                TextButton.icon(
                                    onPressed: saving
                                        ? null
                                        : () async {
                                            final emoji =
                                                await chooseReviewExpression(
                                                    ctx);
                                            if (ctx.mounted && emoji != null) {
                                              insertReviewExpression(
                                                  comment, emoji);
                                            }
                                          },
                                    icon: const Icon(
                                        Icons.emoji_emotions_outlined),
                                    label: const Text('表情')),
                                TextButton.icon(
                                    onPressed: saving
                                        ? null
                                        : () async {
                                            if (images.length >= 6) {
                                              update(
                                                  () => dialogError = '最多6张图片');
                                              return;
                                            }
                                            final sticker =
                                                await chooseReviewExpression(
                                                    ctx,
                                                    sticker: true);
                                            if (ctx.mounted &&
                                                sticker != null) {
                                              update(() => images.add(sticker));
                                            }
                                          },
                                    icon: const Icon(Icons.gif_box_outlined),
                                    label: const Text('表情包')),
                              ]),
                              const Text('评价会匿名发布'),
                              if (dialogError != null)
                                Text(dialogError!,
                                    style: TextStyle(
                                        color:
                                            Theme.of(ctx).colorScheme.error)),
                            ]))),
                    actions: [
                      if (mine != null)
                        TextButton(
                            onPressed: saving
                                ? null
                                : () async {
                                    final yes = await showDialog<bool>(
                                        context: ctx,
                                        builder: (c) => AlertDialog(
                                                title: const Text('撤回我的评价'),
                                                actions: [
                                                  TextButton(
                                                      onPressed: () =>
                                                          Navigator.pop(
                                                              c, false),
                                                      child: const Text('取消')),
                                                  FilledButton(
                                                      onPressed: () =>
                                                          Navigator.pop(
                                                              c, true),
                                                      child: const Text('撤回'))
                                                ]));
                                    if (yes != true || !ctx.mounted) return;
                                    update(() => saving = true);
                                    try {
                                      await widget.client.request('DELETE',
                                          '/v1/reviews/${mine['id']}');
                                      saved = true;
                                      if (ctx.mounted) Navigator.pop(ctx);
                                    } catch (e) {
                                      if (ctx.mounted) {
                                        update(() {
                                          saving = false;
                                          dialogError = userErrorMessage(e);
                                        });
                                      }
                                    }
                                  },
                            child: const Text('撤回我的评价')),
                      TextButton(
                          onPressed: saving ? null : () => Navigator.pop(ctx),
                          child: const Text('取消')),
                      FilledButton(
                          onPressed: saving
                              ? null
                              : () async {
                                  if (rating == null) {
                                    update(() => dialogError = '请选择评分');
                                    return;
                                  }
                                  update(() {
                                    saving = true;
                                    dialogError = null;
                                  });
                                  try {
                                    await widget.client
                                        .request('POST', '/v1/reviews', {
                                      'institutionName': institutionName,
                                      'name': person['name'],
                                      'staffId': staffId,
                                      'role': reviewRole,
                                      'rating': rating,
                                      'scoreScale': 10,
                                      'images': images,
                                      'comment': comment.text,
                                      if (mine != null) 'id': mine['id']
                                    });
                                    saved = true;
                                    if (ctx.mounted) Navigator.pop(ctx);
                                  } catch (e) {
                                    if (ctx.mounted) {
                                      update(() {
                                        saving = false;
                                        dialogError = userErrorMessage(e);
                                      });
                                    }
                                  }
                                },
                          child: Text(saving ? '提交中…' : '确认发布')),
                    ],
                  )));
      try {
        await Navigator.of(context).push(route);
        await route.completed;
      } finally {
        comment.dispose();
      }
      if (saved && mounted) {
        feedRevision++;
        await load();
        message('评价已更新');
      }
    } catch (e) {
      message(userErrorMessage(e));
    }
  }

  List<Widget> rosterSlivers(
      List<Map<String, dynamic>> matches, double width, double height) {
    final columns = math.max(1, (width / 260).floor());
    final tileWidth = math.min(250.0, (width - (columns - 1) * 8) / columns);
    final slivers = <Widget>[];
    for (var offset = 0; offset < matches.length; offset += columns) {
      final row = matches.skip(offset).take(columns).toList();
      final person = row.where((p) => p['id'] == expandedId).firstOrNull;
      slivers.add(SliverToBoxAdapter(
          child: Column(key: person == null ? null : expandedRow, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final p in row)
            Padding(
                padding:
                    EdgeInsets.only(right: p == row.last ? 0 : 8, bottom: 8),
                child: SizedBox(
                    width: tileWidth,
                    height: 76,
                    child: Card(
                        color: p['id'] == expandedId
                            ? Theme.of(context).colorScheme.primaryContainer
                            : null,
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                            onTap: () {
                              setState(() => expandedId = expandedId == p['id']
                                  ? null
                                  : p['id'] as String);
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (mounted &&
                                    expandedRow.currentContext != null) {
                                  Scrollable.ensureVisible(
                                      expandedRow.currentContext!,
                                      alignment: 0,
                                      duration:
                                          const Duration(milliseconds: 200));
                                }
                              });
                            },
                            child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Row(children: [
                                  CircleAvatar(
                                      radius: 17,
                                      child: Text((p['name'] as String)
                                          .characters
                                          .first)),
                                  const SizedBox(width: 10),
                                  Expanded(
                                      child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                        Text(p['name'] as String,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis),
                                        Text(
                                            '平均分 ${p['average'] ?? '暂无评分'}${p['average'] == null ? '' : '/10'} · ${p['count']}条',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall)
                                      ]))
                                ]))))))
        ]),
        if (person != null)
          SizedBox(
              height: math.max(100, math.min(420, height - 168)),
              child: ReviewFeed(
                  key: ValueKey('${person['id']}-$feedRevision'),
                  client: widget.client,
                  institutionId: selected!['id'] as String,
                  role: role,
                  person: person,
                  writable: writable,
                  onReview: () => openPerson(person),
                  onClose: () => setState(() => expandedId = null))),
      ])));
    }
    return slivers;
  }

  Widget avatar(String name) =>
      CircleAvatar(child: Text(name.characters.first));
  @override
  Widget build(BuildContext context) {
    final staff = (data?['staff'] as List? ?? [])
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList();
    final matches = staff
        .where((s) => studentMatchesKeyword(
            name: s['name'] as String, subject: '', query: query))
        .toList();
    final applications = data?['applications'] as List? ?? [];
    final pending = data?['pending'] as List? ?? [];
    return Padding(
        padding: const EdgeInsets.all(24),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
                child: Text('机构人员评价',
                    style: Theme.of(context).textTheme.headlineSmall)),
            IconButton(
                tooltip: '刷新人员',
                onPressed: () => load(),
                icon: const Icon(Icons.refresh))
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 10, runSpacing: 8, children: [
            for (final i in institutions)
              ChoiceChip(
                  label: Text(i['name'] as String),
                  selected: selectedName == i['name'],
                  onSelected: (_) =>
                      changeSelection(institution: i['name'] as String))
          ]),
          const SizedBox(height: 12),
          Row(children: [
            for (final value in ['consultant', 'head_teacher'])
              Expanded(
                  child: TextButton.icon(
                      onPressed: () => changeSelection(newRole: value),
                      style: TextButton.styleFrom(
                          backgroundColor: role == value
                              ? Theme.of(context).colorScheme.primaryContainer
                              : null),
                      icon: Icon(value == 'consultant'
                          ? Icons.support_agent
                          : Icons.supervisor_account_outlined),
                      label: Text(value == 'consultant' ? '课程顾问' : '班主任')))
          ]),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: search,
                    onChanged: (v) => setState(() => query = v),
                    decoration: InputDecoration(
                        hintText: '搜索姓名、拼音、首字母或单字',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: query.isEmpty
                            ? null
                            : IconButton(
                                tooltip: '清空搜索',
                                onPressed: () {
                                  search.clear();
                                  setState(() => query = '');
                                },
                                icon: const Icon(Icons.close)),
                        border: const OutlineInputBorder()))),
            const SizedBox(width: 12),
            FilledButton.icon(
                onPressed: writable && selected != null && !loading
                    ? () => addStaff()
                    : null,
                icon: const Icon(Icons.person_add_alt_1),
                label: Text('添加$roleName'))
          ]),
          const SizedBox(height: 12),
          if (error != null)
            Text(error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (loading) const LinearProgressIndicator(),
          Expanded(
              child: LayoutBuilder(
                  builder: (context, constraints) => CustomScrollView(slivers: [
                        if (!loading && matches.isEmpty)
                          SliverToBoxAdapter(
                              child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Column(children: [
                                    Text(
                                        query.isEmpty ? '暂无已审核人员' : '没有找到匹配人员'),
                                    if (writable && selected != null)
                                      TextButton(
                                          onPressed: () => addStaff(),
                                          child: const Text('添加人员，审核通过后评价'))
                                  ]))),
                        ...rosterSlivers(matches, constraints.maxWidth,
                            constraints.maxHeight),
                        if (applications.isNotEmpty)
                          const SliverToBoxAdapter(
                              child: Padding(
                                  padding: EdgeInsets.only(top: 20, bottom: 8),
                                  child: Text('我的人员申请'))),
                        SliverList.list(children: [
                          for (final a in applications)
                            ListTile(
                                leading: const Icon(Icons.pending_actions),
                                title: Text(
                                    '${a['name']} · ${a['status'] == 'rejected' ? '审核未通过' : '待审核'}'),
                                subtitle: Text(a['note'] as String? ?? ''),
                                trailing: a['status'] == 'rejected' && writable
                                    ? TextButton(
                                        onPressed: () => addStaff(
                                            initialName: a['name'] as String),
                                        child: const Text('重新提交'))
                                    : null)
                        ]),
                        if (pending.isNotEmpty)
                          const SliverToBoxAdapter(
                              child: Padding(
                                  padding: EdgeInsets.only(top: 20, bottom: 8),
                                  child: Text('我的待审评价'))),
                        SliverList.list(children: [
                          for (final r in pending)
                            ListTile(
                                title: Text(
                                    '${r['name']} · ${r['rating']}/10分 · ${r['status'] == 'rejected' ? '审核未通过' : '待审核'}'),
                                subtitle:
                                    Text('${r['comment']}\n${r['note'] ?? ''}'),
                                onTap: () {
                                  final person = staff
                                      .where((s) => s['name'] == r['name'])
                                      .firstOrNull;
                                  if (person != null) openPerson(person);
                                })
                        ]),
                      ]))),
        ]));
  }
}
