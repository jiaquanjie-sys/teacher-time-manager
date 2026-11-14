import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:flutter/material.dart';

import 'package:teacher_time_manager/domain/models/curriculum.dart';
import 'package:teacher_time_manager/domain/services/curriculum_service.dart';

class CurriculumLibraryPage extends StatefulWidget {
  const CurriculumLibraryPage({
    super.key,
    required this.service,
    required this.onBack,
  });

  final CurriculumService service;
  final VoidCallback onBack;

  @override
  State<CurriculumLibraryPage> createState() => _CurriculumLibraryPageState();
}

class _CurriculumLibraryPageState extends State<CurriculumLibraryPage> {
  String? _editionId;
  String? _bookId;
  final _chapterTitle = TextEditingController();
  final _topicLabel = TextEditingController();
  final _subject = TextEditingController();
  final _version = TextEditingController(text: '人教版');
  final _bookName = TextEditingController();
  var _stage = CurriculumStage.junior;
  String? _error;
  String _toast = '';

  CurriculumService get _service => widget.service;

  @override
  void initState() {
    super.initState();
    final editions = _service.listVisibleEditions();
    _editionId = editions.isEmpty ? null : editions.first.id;
    _bookId = editions.isEmpty ? null : editions.first.books.firstOrNull?.id;
  }

  @override
  void dispose() {
    _chapterTitle.dispose();
    _topicLabel.dispose();
    _subject.dispose();
    _version.dispose();
    _bookName.dispose();
    super.dispose();
  }

  void _show(String message, {String? error}) {
    setState(() {
      _toast = message;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final editions = _service.listVisibleEditions();
    final selected = editions.where((item) => item.id == _editionId);
    final edition = selected.isEmpty ? null : selected.first;
    final books = edition?.books ?? const <CurriculumBook>[];
    final book = books.where((item) => item.id == _bookId);
    final currentBook = book.isEmpty ? (books.isEmpty ? null : books.first) : book.first;
    final topics = _service.load().customTopics;
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconButton(onPressed: widget.onBack, icon: const Icon(Icons.arrow_back)),
              Expanded(
                child: Text('教材知识点库', style: theme.textTheme.headlineSmall),
              ),
              OutlinedButton(
                onPressed: () {
                  _service.resetToSeed();
                  setState(() {});
                  _show('已重置教材知识点库');
                },
                child: const Text('重置为内置种子'),
              ),
            ],
          ),
          if (_error != null) Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C))),
          if (_toast.isNotEmpty) Text(_toast),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(
              children: [
                DropdownButtonFormField<String>(
                  value: edition?.id,
                  decoration: const InputDecoration(labelText: '教材版本'),
                  items: [
                    for (final item in editions)
                      DropdownMenuItem(
                        value: item.id,
                        child: Text(
                          '${curriculumStageLabels[item.stage]} · ${item.subject} · ${item.version}',
                        ),
                      ),
                  ],
                  onChanged: (value) {
                    setState(() {
                      _editionId = value;
                      final hit = editions.where((item) => item.id == value);
                      _bookId = hit.isEmpty
                          ? null
                          : hit.first.books.firstOrNull?.id;
                    });
                  },
                ),
                if (edition != null)
                  DropdownButtonFormField<String>(
                    value: currentBook?.id,
                    decoration: const InputDecoration(labelText: '册次'),
                    items: [
                      for (final item in books)
                        DropdownMenuItem(value: item.id, child: Text(item.name)),
                    ],
                    onChanged: (value) => setState(() => _bookId = value),
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _chapterTitle,
                        decoration: const InputDecoration(labelText: '新章节标题'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () {
                        try {
                          _service.addChapter(
                            editionId: _editionId ?? '',
                            bookId: currentBook?.id ?? '',
                            title: _chapterTitle.text,
                          );
                          _chapterTitle.clear();
                          setState(() {});
                          _show('章节已添加');
                        } catch (error) {
                          _show(
                            '',
                            error: userErrorMessage(error),
                          );
                        }
                      },
                      child: const Text('添加章节'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (currentBook == null)
                  const Text('请选择册次')
                else
                  for (final chapter in currentBook.chapters)
                    ListTile(
                      title: Text(chapter.title),
                      subtitle: chapter.sections.isEmpty
                          ? null
                          : Text(chapter.sections.join('、')),
                      trailing: TextButton(
                        onPressed: () {
                          _service.hidePath(
                            '${edition!.id}/${currentBook.id}/${chapter.id}',
                          );
                          setState(() {});
                          _show('章节已隐藏');
                        },
                        child: const Text('隐藏'),
                      ),
                    ),
                const Divider(),
                Text('新增教材版本', style: theme.textTheme.titleMedium),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('初中'),
                      selected: _stage == CurriculumStage.junior,
                      onSelected: (_) =>
                          setState(() => _stage = CurriculumStage.junior),
                    ),
                    ChoiceChip(
                      label: const Text('高中'),
                      selected: _stage == CurriculumStage.senior,
                      onSelected: (_) =>
                          setState(() => _stage = CurriculumStage.senior),
                    ),
                  ],
                ),
                TextField(
                  controller: _subject,
                  decoration: const InputDecoration(labelText: '科目'),
                ),
                TextField(
                  controller: _version,
                  decoration: const InputDecoration(labelText: '版本'),
                ),
                TextField(
                  controller: _bookName,
                  decoration: const InputDecoration(labelText: '册次名称'),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonal(
                    onPressed: () {
                      try {
                        final edition = _service.addUserEdition(
                          stage: _stage,
                          subject: _subject.text,
                          version: _version.text,
                          bookName: _bookName.text,
                        );
                        _subject.clear();
                        _bookName.clear();
                        setState(() {
                          _editionId = edition.id;
                          _bookId = edition.books.first.id;
                        });
                        _show('教材版本已添加');
                      } catch (error) {
                        _show(
                          '',
                          error: userErrorMessage(error),
                        );
                      }
                    },
                    child: const Text('添加版本'),
                  ),
                ),
                const Divider(),
                Text('自定义专题', style: theme.textTheme.titleMedium),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _topicLabel,
                        decoration: const InputDecoration(labelText: '专题名称'),
                      ),
                    ),
                    FilledButton(
                      onPressed: () {
                        try {
                          _service.upsertCustomTopic(_topicLabel.text);
                          _topicLabel.clear();
                          setState(() {});
                          _show('自定义专题已添加');
                        } catch (error) {
                          _show(
                            '',
                            error: userErrorMessage(error),
                          );
                        }
                      },
                      child: const Text('添加'),
                    ),
                  ],
                ),
                for (final topic in topics)
                  ListTile(
                    title: Text(topic.label),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () {
                        _service.deleteCustomTopic(topic.id);
                        setState(() {});
                      },
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
