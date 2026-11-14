import 'package:flutter/material.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/review_media.dart';

class ReviewFeed extends StatefulWidget {
  const ReviewFeed(
      {super.key,
      required this.client,
      required this.institutionId,
      required this.role,
      required this.person,
      required this.writable,
      required this.onReview,
      required this.onClose});
  final CloudClient client;
  final String institutionId, role;
  final Map<String, dynamic> person;
  final bool writable;
  final VoidCallback onReview, onClose;
  @override
  State<ReviewFeed> createState() => _ReviewFeedState();
}

class _ReviewFeedState extends State<ReviewFeed> {
  final scroll = ScrollController();
  String sort = 'likes';
  int page = 1, version = 0;
  Map<String, dynamic>? data;
  bool busy = true;
  String? error;
  @override
  void initState() {
    super.initState();
    scroll.addListener(() {
      if (scroll.hasClients && scroll.position.extentAfter < 120) loadMore();
    });
    load();
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void loadMore() {
    if (busy ||
        (data?['rows'] as List? ?? []).length >=
            (data?['summary']?['count'] as int? ?? 0)) {
      return;
    }
    page++;
    load(more: true);
  }

  Future<void> load({bool more = false}) async {
    if (!more) page = 1;
    final current = ++version;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.client.request(
          'GET',
          '/v1/reviews?${Uri(queryParameters: {
                'institutionId': widget.institutionId,
                'role': widget.role,
                'staffId': widget.person['id'] as String,
                'sort': sort,
                'page': '$page'
              }).query}');
      if (mounted && current == version) {
        setState(() => data = more
            ? {
                ...result,
                'rows': [
                  ...(data?['rows'] as List? ?? []),
                  ...(result['rows'] as List)
                ]
              }
            : result);
      }
    } catch (e) {
      if (mounted && current == version) {
        setState(() {
          error = userErrorMessage(e);
          if (more) page--;
        });
      }
    } finally {
      if (mounted && current == version) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Padding(
          padding: const EdgeInsets.all(12),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                  child: Text(
                      '${widget.person['name']} · ${data?['summary']?['count'] ?? widget.person['count']}条评价')),
              DropdownButton<String>(
                  value: sort,
                  items: const [
                    DropdownMenuItem(value: 'likes', child: Text('高赞优先')),
                    DropdownMenuItem(value: 'latest', child: Text('最新优先'))
                  ],
                  onChanged: (v) {
                    sort = v!;
                    page = 1;
                    load();
                  }),
              if (widget.writable)
                TextButton(
                    onPressed: widget.onReview, child: const Text('写评价')),
              IconButton(
                  tooltip: '收起评价',
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.expand_less))
            ]),
            if (busy) const LinearProgressIndicator(),
            if (error != null) Text(error!),
            Expanded(
                child: ListView(controller: scroll, children: [
              if (!busy && (data?['rows'] as List? ?? []).isEmpty)
                const Padding(
                    padding: EdgeInsets.all(16), child: Text('暂无公开评价')),
              for (final r in data?['rows'] as List? ?? [])
                Card(
                    child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('匿名用户 · ${r['rating']}/10分 · ${r['day']}'),
                              if ((r['comment'] as String).isNotEmpty)
                                SelectableText(r['comment'] as String),
                              if ((r['images'] as List? ?? []).isNotEmpty)
                                Wrap(spacing: 8, runSpacing: 8, children: [
                                  for (final id in r['images'] as List)
                                    ReviewImage(
                                        key: ValueKey(id),
                                        source: id as String,
                                        client: widget.client)
                                ]),
                              Row(children: [
                                TextButton.icon(
                                    onPressed: () async {
                                      try {
                                        final result = await widget.client
                                            .request(
                                                'POST',
                                                '/v1/reviews/${r['id']}/likes',
                                                {'liked': r['liked'] != true});
                                        if (mounted) {
                                          setState(() {
                                            r['liked'] = result['liked'];
                                            r['likes'] = result['likes'];
                                          });
                                          if (sort == 'likes') await load();
                                        }
                                      } catch (e) {
                                        if (mounted) {
                                          setState(() => error = userErrorMessage(e));
                                        }
                                      }
                                    },
                                    icon: Icon(
                                        r['liked'] == true
                                            ? Icons.thumb_up
                                            : Icons.thumb_up_outlined,
                                        size: 18),
                                    label: Text('${r['likes'] ?? 0}')),
                                Text('评论 ${r['comments'] ?? 0}')
                              ]),
                              ReviewDiscussion(
                                  key: ValueKey(r['id']),
                                  client: widget.client,
                                  reviewId: r['id'] as String,
                                  writable: widget.writable,
                                  onChanged: load),
                            ]))),
              if ((data?['rows'] as List? ?? []).length <
                  (data?['summary']?['count'] as int? ?? 0))
                TextButton(
                    onPressed: busy ? null : loadMore,
                    child: const Text('加载更多评价')),
            ])),
          ])));
}

class ReviewDiscussion extends StatefulWidget {
  const ReviewDiscussion(
      {super.key,
      required this.client,
      required this.reviewId,
      required this.writable,
      required this.onChanged});
  final CloudClient client;
  final String reviewId;
  final bool writable;
  final VoidCallback onChanged;
  @override
  State<ReviewDiscussion> createState() => _ReviewDiscussionState();
}

class _ReviewDiscussionState extends State<ReviewDiscussion> {
  final input = TextEditingController();
  List<dynamic> rows = [];
  bool opened = false, busy = false;
  int page = 1, total = 0;
  String? parent, error;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() => busy = true);
    try {
      final result = await widget.client
          .request('GET', '/v1/reviews/${widget.reviewId}/comments?page=$page');
      if (mounted) {
        setState(() {
          rows = result['rows'] as List;
          total = result['total'] as int;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = userErrorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextButton(
            onPressed: () {
              setState(() => opened = !opened);
              if (opened) load();
            },
            child: Text(opened ? '收起评论' : '展开评论 / 回复')),
        if (opened) ...[
          if (busy) const LinearProgressIndicator(),
          if (error != null) Text(error!),
          for (final r in rows)
            Padding(
                padding: EdgeInsets.only(left: r['parentId'] == null ? 0 : 16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          '${r['parentId'] == null ? '匿名用户' : '匿名回复'}：${r['content']}'),
                      Row(children: [
                        if (widget.writable)
                          TextButton(
                              onPressed: () =>
                                  setState(() => parent = r['id'] as String),
                              child: const Text('回复')),
                        if (r['isMine'] == true)
                          TextButton(
                              onPressed: () async {
                                try {
                                  await widget.client.request('DELETE',
                                      '/v1/review-comments/${r['id']}');
                                  await load();
                                  widget.onChanged();
                                } catch (e) {
                                  if (mounted) setState(() => error = userErrorMessage(e));
                                }
                              },
                              child: const Text('删除'))
                      ])
                    ])),
          if (total > 30)
            Row(children: [
              TextButton(
                  onPressed: page > 1 && !busy
                      ? () {
                          page--;
                          load();
                        }
                      : null,
                  child: const Text('上一页评论')),
              TextButton(
                  onPressed: page * 30 < total && !busy
                      ? () {
                          page++;
                          load();
                        }
                      : null,
                  child: const Text('下一页评论'))
            ]),
          if (widget.writable) ...[
            if (parent != null)
              Row(children: [
                const Text('回复所选评论'),
                TextButton(
                    onPressed: () => setState(() => parent = null),
                    child: const Text('取消回复'))
              ]),
            TextField(
                controller: input,
                minLines: 1,
                maxLines: 3,
                maxLength: 1000,
                decoration: const InputDecoration(hintText: '匿名评论…')),
            Row(children: [
              IconButton(
                  tooltip: '评论表情',
                  onPressed: () async {
                    final emoji = await chooseReviewExpression(context);
                    if (mounted && emoji != null) {
                      insertReviewExpression(input, emoji);
                    }
                  },
                  icon: const Icon(Icons.emoji_emotions_outlined)),
              FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          if (input.text.trim().isEmpty) return;
                          setState(() => busy = true);
                          try {
                            await widget.client.request(
                                'POST',
                                '/v1/reviews/${widget.reviewId}/comments',
                                {'content': input.text, 'parentId': parent});
                            input.clear();
                            parent = null;
                            page = 1;
                            await load();
                            widget.onChanged();
                          } catch (e) {
                            if (mounted) {
                              setState(() {
                                error = userErrorMessage(e);
                                busy = false;
                              });
                            }
                          }
                        },
                  child: const Text('发表评论'))
            ]),
          ],
        ],
      ]);
}
