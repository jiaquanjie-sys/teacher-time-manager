import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/data/repositories/lesson_feedback_repository.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/lesson_feedback.dart';
import 'package:teacher_time_manager/domain/models/llm_settings.dart';
import 'package:teacher_time_manager/domain/services/curriculum_service.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/feedback_ai.dart';
import 'package:teacher_time_manager/domain/services/feedback_render.dart';
import 'package:teacher_time_manager/domain/services/openai_compatible_client.dart';

Future<void> showLessonFeedbackDialog({
  required BuildContext context,
  required LessonFeedbackRepository repo,
  required UserSettingsRepository settings,
  required CurriculumService curriculum,
  required LessonFeedbackComposeContext compose,
  AppClock clock = const SystemAppClock(),
  OpenAiCompatibleClient? llmClient,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => LessonFeedbackDialog(
      repo: repo,
      settings: settings,
      curriculum: curriculum,
      compose: compose,
      clock: clock,
      llmClient: llmClient,
    ),
  );
}

class LessonFeedbackDialog extends StatefulWidget {
  const LessonFeedbackDialog({
    super.key,
    required this.repo,
    required this.settings,
    required this.curriculum,
    required this.compose,
    this.clock = const SystemAppClock(),
    this.llmClient,
  });

  final LessonFeedbackRepository repo;
  final UserSettingsRepository settings;
  final CurriculumService curriculum;
  final LessonFeedbackComposeContext compose;
  final AppClock clock;
  final OpenAiCompatibleClient? llmClient;

  @override
  State<LessonFeedbackDialog> createState() => _LessonFeedbackDialogState();
}

class _LessonFeedbackDialogState extends State<LessonFeedbackDialog> {
  late final List<LessonFeedbackTemplate> _templates;
  late List<LessonFeedbackVocab> _vocab;
  LessonFeedbackTemplate? _template;
  final _topic = TextEditingController();
  final _keywords = TextEditingController();
  final _homework = TextEditingController();
  final _nextLesson = TextEditingController();
  final _signature = TextEditingController();
  final _preview = TextEditingController();
  final _groupNotes = <String, TextEditingController>{
    'performance': TextEditingController(),
    'attitude': TextEditingController(),
    'suggestion': TextEditingController(),
  };
  var _mastery = 7;
  String _masteryPhrase = '';
  final _selected = <String>{};
  String? _error;
  var _writing = false;

  @override
  void initState() {
    super.initState();
    _templates = widget.repo.listTemplates();
    _vocab = widget.repo.listVocab();
    _template = _templates.where((item) => item.id == 'tpl-builtin-regular').firstOrNull ??
        (_templates.isEmpty ? null : _templates.first);
    final existing = widget.repo.getBySession(widget.compose.sessionId);
    if (existing != null) {
      final fields = decodeFieldValues(existing.fieldValuesJson);
      _topic.text = fields['topic'] ?? '';
      _keywords.text = fields['keywords'] ?? '';
      _homework.text = fields['homework'] ?? '';
      _nextLesson.text = fields['nextLesson'] ?? '';
      _groupNotes['performance']!.text = fields['performanceNote'] ?? '';
      _groupNotes['attitude']!.text = fields['attitudeNote'] ?? '';
      _groupNotes['suggestion']!.text = fields['suggestionNote'] ?? '';
      _mastery = int.tryParse(fields['masteryScore'] ?? '') ?? 7;
      _masteryPhrase = fields['masteryPhrase'] ?? '';
      _signature.text = existing.teacherSignature;
      _selected.addAll(decodeStringList(existing.selectedVocabIdsJson));
      _preview.text = existing.generatedText;
    } else {
      _masteryPhrase = pickMasteryPhrase(_mastery);
      final resolved = resolveStudentCurriculum(
        curriculum: widget.curriculum,
        subject: widget.compose.subject,
        gradeLevel: widget.compose.gradeLevel,
        gradeLabel: widget.compose.gradeLabel,
        textbookVersion: widget.compose.textbookVersion,
        textbookEditionId: widget.compose.textbookEditionId,
      );
      if (resolved != null) {
        _topic.text = '${resolved.subject} · ${resolved.version}';
      }
    }
  }

  @override
  void dispose() {
    _topic.dispose();
    _keywords.dispose();
    _homework.dispose();
    _nextLesson.dispose();
    _signature.dispose();
    _preview.dispose();
    for (final controller in _groupNotes.values) {
      controller.dispose();
    }
    super.dispose();
  }

  static const _groupNoteKeys = {
    'performance': 'performanceNote',
    'attitude': 'attitudeNote',
    'suggestion': 'suggestionNote',
  };

  static const _groupNoteHints = {
    'performance': '例如：板书跟写完整、主动举手回答',
    'attitude': '例如：愿意订正、课后主动多问一句',
    'suggestion': '例如：每天练 3 道变式、整理错因标签',
  };

  Map<String, String> get _fields => {
        'classTime': widget.compose.classTime,
        'topic': _topic.text,
        'keywords': _keywords.text,
        'homework': _homework.text,
        'nextLesson': _nextLesson.text,
        'masteryScore': '$_mastery',
        'masteryPhrase': _masteryPhrase,
        for (final entry in _groupNoteKeys.entries)
          entry.value: _groupNotes[entry.key]!.text,
      };

  List<LessonFeedbackVocab> get _picked => [
        for (final item in _vocab)
          if (_selected.contains(item.id)) item,
      ];

  FeedbackAiDraftInput get _draftInput => FeedbackAiDraftInput(
        studentName: widget.compose.studentName,
        subject: widget.compose.subject,
        fieldValues: _fields,
        selectedVocab: _picked,
        signature: _signature.text,
        dateLabel: toLocalDateString(widget.clock.now()),
      );

  void _fillTemplate() {
    setState(() {
      _error = null;
      _preview.text = renderFeedbackText(
        studentName: widget.compose.studentName,
        subject: widget.compose.subject,
        fieldValues: _fields,
        selectedVocab: _picked,
        signature: _signature.text,
        dateLabel: toLocalDateString(widget.clock.now()),
      );
    });
  }

  Future<void> _writeWithAi() async {
    setState(() {
      _writing = true;
      _error = null;
    });
    try {
      final settings = LlmSettings.fromJsonString(
        widget.settings.getPreferences().llmSettingsJson,
      );
      final client = widget.llmClient ?? OpenAiCompatibleClient();
      final text = await client.completeChat(
        settings: settings,
        messages: buildFeedbackAiMessages(
          _draftInput,
          systemPrompt: resolveFeedbackAiSystemPrompt(settings),
        ),
        maxTokens: 900,
        temperature: 0.7,
      );
      if (!mounted) return;
      if (looksLikeFeedbackAiPrompt(text)) {
        setState(() {
          _writing = false;
          _error =
              '模型把提示词原样返回了，没有写成家长反馈。请再点一次「AI 撰写」，或到设置里调整反馈提示词。';
        });
        return;
      }
      setState(() {
        _preview.text = text;
        _writing = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _writing = false;
        _error = userErrorMessage(error);
      });
    }
  }

  Future<void> _save() async {
    try {
      widget.repo.upsertRecord(
        sessionId: widget.compose.sessionId,
        classId: widget.compose.classId,
        studentName: widget.compose.studentName,
        templateId: _template?.id,
        fieldValues: _fields,
        selectedVocabIds: _selected.toList(),
        generatedText: _preview.text.trim(),
        teacherSignature: _signature.text.trim(),
        nowIso: widget.clock.now().toUtc().toIso8601String(),
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      setState(() {
        _error = userErrorMessage(error);
      });
    }
  }

  Future<void> _openVocabEditor(String groupKey) async {
    await showDialog<void>(
      context: context,
      builder: (context) => _VocabEditorDialog(
        repo: widget.repo,
        groupKey: groupKey,
        nowIso: () => widget.clock.now().toUtc().toIso8601String(),
      ),
    );
    if (!mounted) return;
    setState(() {
      _vocab = widget.repo.listVocab();
      _selected.removeWhere((id) => _vocab.every((item) => item.id != id));
    });
  }

  @override
  Widget build(BuildContext context) {
    const groups = ['performance', 'attitude', 'suggestion'];
    return AlertDialog(
      title: Text('课后反馈 · ${widget.compose.studentName}'),
      content: SizedBox(
        width: 720,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null)
                Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C))),
              const Text(
                '勾选词条，或写下关键词，再点「AI 撰写」。词条只是线索，模型应改写成家长话。写好后可直接改预览。',
                style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 8),
              if (widget.compose.classTime.trim().isNotEmpty) ...[
                Text('上课时间：${widget.compose.classTime}'),
                const SizedBox(height: 8),
              ],
              TextField(
                controller: _topic,
                decoration: const InputDecoration(labelText: '上课内容（知识点/章节）'),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Text('掌握程度'),
                  Expanded(
                    child: Slider(
                      value: _mastery.toDouble(),
                      min: 1,
                      max: 10,
                      divisions: 9,
                      label: '$_mastery',
                      onChanged: (value) {
                        setState(() {
                          _mastery = value.round();
                          _masteryPhrase = pickMasteryPhrase(_mastery);
                        });
                      },
                    ),
                  ),
                ],
              ),
              Text(_masteryPhrase),
              const SizedBox(height: 12),
              const Text(
                '课堂评价',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF334155),
                ),
              ),
              const SizedBox(height: 8),
              for (final group in groups)
                _FeedbackVocabSection(
                  title: vocabGroupLabels[group] ?? group,
                  noteHint: _groupNoteHints[group] ?? '补充说明',
                  items: [
                    for (final item in _vocab.where((v) => v.groupKey == group))
                      item,
                  ],
                  selectedIds: _selected,
                  noteController: _groupNotes[group]!,
                  onToggle: (id, selected) {
                    setState(() {
                      if (selected) {
                        _selected.add(id);
                      } else {
                        _selected.remove(id);
                      }
                    });
                  },
                  onEdit: _writing ? null : () => _openVocabEditor(group),
                ),
              const SizedBox(height: 4),
              TextField(
                controller: _keywords,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: '课堂重点',
                  hintText: '例如：二次函数开口、易错点、需反复强调的步骤',
                ),
              ),
              TextField(
                controller: _homework,
                decoration: const InputDecoration(labelText: '课后作业'),
              ),
              TextField(
                controller: _nextLesson,
                decoration: const InputDecoration(labelText: '下节预告'),
              ),
              TextField(
                controller: _signature,
                decoration: const InputDecoration(labelText: '教师署名'),
              ),
              const SizedBox(height: 12),
              const Text('预览（可改）'),
              TextField(
                controller: _preview,
                minLines: 6,
                maxLines: 12,
                decoration: const InputDecoration(
                  hintText: '勾选或填写要点后，用 AI 撰写或按模板生成',
                  filled: true,
                  fillColor: Color(0xFFF8FAFC),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _writing ? null : _fillTemplate,
          child: const Text('按模板生成'),
        ),
        TextButton(
          onPressed: _writing ? null : _writeWithAi,
          child: Text(_writing ? '正在撰写…' : 'AI 撰写'),
        ),
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: _preview.text));
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('已复制反馈文案')),
            );
          },
          child: const Text('复制'),
        ),
        TextButton(
          onPressed: _writing ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _writing ? null : _save, child: const Text('保存')),
      ],
    );
  }
}

class _FeedbackVocabSection extends StatelessWidget {
  const _FeedbackVocabSection({
    required this.title,
    required this.noteHint,
    required this.items,
    required this.selectedIds,
    required this.noteController,
    required this.onToggle,
    this.onEdit,
  });

  final String title;
  final String noteHint;
  final List<LessonFeedbackVocab> items;
  final Set<String> selectedIds;
  final TextEditingController noteController;
  final void Function(String id, bool selected) onToggle;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final selectedCount =
        items.where((item) => selectedIds.contains(item.id)).length;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            color: const Color(0xFFF8FAFC),
            child: Row(
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF0F172A),
                  ),
                ),
                if (selectedCount > 0) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE0F2FE),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '已选 $selectedCount',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF0369A1),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                TextButton.icon(
                  onPressed: onEdit,
                  icon: const Icon(Icons.tune, size: 16),
                  label: const Text('编辑词条'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: items.isEmpty
                ? Text(
                    '暂无词条，点「编辑词条」添加常用描述。',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade600,
                    ),
                  )
                : Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final item in items)
                        _VocabChip(
                          label: item.label,
                          selected: selectedIds.contains(item.id),
                          onSelected: (value) => onToggle(item.id, value),
                        ),
                    ],
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: TextField(
              controller: noteController,
              minLines: 1,
              maxLines: 3,
              style: const TextStyle(fontSize: 13),
              decoration: InputDecoration(
                labelText: '补充说明',
                hintText: noteHint,
                hintStyle: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFF94A3B8),
                ),
                filled: true,
                fillColor: const Color(0xFFFCFDFF),
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: Color(0xFF0EA5E9)),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VocabChip extends StatelessWidget {
  const _VocabChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final ValueChanged<bool> onSelected;

  @override
  Widget build(BuildContext context) {
    final bg = selected ? const Color(0xFFECFEFF) : Colors.white;
    final border = selected ? const Color(0xFF06B6D4) : const Color(0xFFE2E8F0);
    final text = selected ? const Color(0xFF0E7490) : const Color(0xFF475569);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => onSelected(!selected),
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: border),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              height: 1.2,
              color: text,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }
}

class _VocabEditorDialog extends StatefulWidget {
  const _VocabEditorDialog({
    required this.repo,
    required this.groupKey,
    required this.nowIso,
  });

  final LessonFeedbackRepository repo;
  final String groupKey;
  final String Function() nowIso;

  @override
  State<_VocabEditorDialog> createState() => _VocabEditorDialogState();
}

class _VocabEditorDialogState extends State<_VocabEditorDialog> {
  final _add = TextEditingController();
  late List<LessonFeedbackVocab> _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _add.dispose();
    super.dispose();
  }

  void _reload() {
    _items = widget.repo
        .listVocab()
        .where((item) => item.groupKey == widget.groupKey)
        .toList();
  }

  String get _title {
    final label = vocabGroupLabels[widget.groupKey] ?? widget.groupKey;
    return '编辑$label词条';
  }

  Future<void> _addItem() async {
    try {
      widget.repo.upsertVocab(
        groupKey: widget.groupKey,
        label: _add.text,
        nowIso: widget.nowIso(),
      );
      _add.clear();
      setState(() {
        _error = null;
        _reload();
      });
    } catch (error) {
      setState(() {
        _error = userErrorMessage(error);
      });
    }
  }

  Future<void> _rename(LessonFeedbackVocab item) async {
    final controller = TextEditingController(text: item.label);
    final next = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('修改词条'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: '词条文字'),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (next == null || !mounted) return;
    try {
      widget.repo.upsertVocab(
        id: item.id,
        groupKey: widget.groupKey,
        label: next,
        nowIso: widget.nowIso(),
      );
      setState(() {
        _error = null;
        _reload();
      });
    } catch (error) {
      setState(() {
        _error = userErrorMessage(error);
      });
    }
  }

  Future<void> _delete(LessonFeedbackVocab item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除词条'),
        content: Text('确认删除「${item.label}」？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      widget.repo.deleteVocab(item.id);
      setState(() {
        _error = null;
        _reload();
      });
    } catch (error) {
      setState(() {
        _error = userErrorMessage(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_title),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Color(0xFFB91C1C)),
                ),
              ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: _items.isEmpty
                  ? const Text(
                      '还没有词条，可在下方添加。',
                      style: TextStyle(color: Color(0xFF64748B)),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: _items.length,
                      itemBuilder: (context, index) {
                        final item = _items[index];
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(item.label),
                          trailing: Wrap(
                            spacing: 0,
                            children: [
                              TextButton(
                                onPressed: () => _rename(item),
                                child: const Text('改'),
                              ),
                              TextButton(
                                onPressed: () => _delete(item),
                                child: const Text('删'),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _add,
                    decoration: const InputDecoration(
                      hintText: '新词条',
                      isDense: true,
                    ),
                    onSubmitted: (_) => _addItem(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _addItem,
                  child: const Text('添加'),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('完成'),
        ),
      ],
    );
  }
}
