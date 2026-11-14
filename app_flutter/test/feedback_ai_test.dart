import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/models/lesson_feedback.dart';
import 'package:teacher_time_manager/domain/models/llm_settings.dart';
import 'package:teacher_time_manager/domain/services/feedback_ai.dart';
import 'package:teacher_time_manager/domain/services/openai_compatible_client.dart';

void main() {
  test('llm settings json roundtrip and export strips key', () {
    const settings = LlmSettings(
      baseUrl: 'https://example.com/v1',
      model: 'my-model',
      apiKey: 'sk-secret',
    );
    final parsed = LlmSettings.fromJsonString(settings.toJsonString());
    expect(parsed.baseUrl, 'https://example.com/v1');
    expect(parsed.model, 'my-model');
    expect(parsed.apiKey, 'sk-secret');
    expect(parsed.isConfigured, isTrue);
    expect(parsed.schedulePrompt, '');
    expect(parsed.feedbackPrompt, '');
    expect(LlmSettings.fromJsonString(settings.toExportJsonString()).apiKey, '');
    const withPrompt = LlmSettings(
      baseUrl: 'https://example.com/v1',
      model: 'my-model',
      apiKey: 'sk-secret',
      schedulePrompt: '自定义排课提示',
      feedbackPrompt: '自定义反馈提示',
    );
    expect(
      LlmSettings.fromJsonString(withPrompt.toJsonString()).schedulePrompt,
      '自定义排课提示',
    );
    expect(
      LlmSettings.fromJsonString(withPrompt.toJsonString()).feedbackPrompt,
      '自定义反馈提示',
    );
    expect(
      LlmSettings.fromJsonString(withPrompt.toExportJsonString()).schedulePrompt,
      '自定义排课提示',
    );
    expect(
      LlmSettings.fromJsonString(withPrompt.toExportJsonString()).feedbackPrompt,
      '自定义反馈提示',
    );
    expect(LlmSettings.fromJsonString(withPrompt.toExportJsonString()).apiKey, '');
  });

  test('chat completions url stays custom and does not pin a vendor', () {
    expect(
      normalizeChatCompletionsUrl('https://my.proxy.local'),
      'https://my.proxy.local/v1/chat/completions',
    );
    expect(
      normalizeChatCompletionsUrl('https://my.proxy.local/v1/'),
      'https://my.proxy.local/v1/chat/completions',
    );
    expect(
      normalizeChatCompletionsUrl('https://my.proxy.local/v1/chat/completions'),
      'https://my.proxy.local/v1/chat/completions',
    );
  });

  test('parseChatCompletionContent reads OpenAI-compatible payload', () {
    const body = '''
{"choices":[{"message":{"content":"李四家长您好，今天课堂专注。"}}]}
''';
    expect(parseChatCompletionContent(body), contains('课堂专注'));
  });

  test('parseChatCompletionContent falls back to reasoning_content', () {
    const body = '''
{"choices":[{"message":{"content":"","reasoning_content":"{\\"kind\\":\\"ask\\",\\"reply\\":\\"还要点时间\\"}"}}]}
''';
    expect(parseChatCompletionContent(body), contains('还要点时间'));
  });

  test('feedback prompt uses chips and keywords, rejects empty hints', () {
    expect(
      () => buildFeedbackAiUserPrompt(
        const FeedbackAiDraftInput(
          studentName: '李四',
          subject: '数学',
          fieldValues: {},
          selectedVocab: [],
        ),
      ),
      throwsA(isA<AppException>()),
    );

    final prompt = buildFeedbackAiUserPrompt(
      const FeedbackAiDraftInput(
        studentName: '李四',
        subject: '数学',
        fieldValues: {
          'topic': '二次函数',
          'keywords': '开口方向、计算慢',
          'masteryScore': '7',
          'homework': '练习册 P12',
        },
        selectedVocab: [
          LessonFeedbackVocab(
            id: 'p1',
            groupKey: 'performance',
            label: '听讲认真',
            sortOrder: 1,
            isActive: true,
          ),
        ],
        signature: '王老师',
        dateLabel: '2026-08-16',
      ),
    );
    expect(prompt, contains('二次函数'));
    expect(prompt, contains('开口方向、计算慢'));
    expect(prompt, contains('听讲认真'));
    expect(prompt, contains('练习册 P12'));
    expect(feedbackAiSystemPrompt, contains('只输出有内容的栏目'));
    expect(feedbackAiSystemPrompt, contains('禁止用顿号把标签原文串成一句'));
    expect(buildFeedbackAiMessages(
      const FeedbackAiDraftInput(
        studentName: '李四',
        subject: '数学',
        fieldValues: {'keywords': '订正'},
        selectedVocab: [],
      ),
    ).first['role'], 'system');

    final noteOnly = buildFeedbackAiUserPrompt(
      const FeedbackAiDraftInput(
        studentName: '李四',
        subject: '数学',
        fieldValues: {'performanceNote': '今天主动举手两次'},
        selectedVocab: [],
      ),
    );
    expect(noteOnly, contains('课堂表现补充：今天主动举手两次'));
  });

  test('resolveFeedbackAiSystemPrompt uses custom when set', () {
    expect(
      resolveFeedbackAiSystemPrompt(LlmSettings.empty),
      defaultFeedbackAiSystemPrompt,
    );
    const custom = LlmSettings(feedbackPrompt: '只写课堂表现');
    expect(resolveFeedbackAiSystemPrompt(custom), '只写课堂表现');
    expect(
      buildFeedbackAiMessages(
        const FeedbackAiDraftInput(
          studentName: '李四',
          subject: '数学',
          fieldValues: {'keywords': '订正'},
          selectedVocab: [],
        ),
        systemPrompt: '自定义系统提示',
      ).first['content'],
      '自定义系统提示',
    );
  });

  test('group note merges with selected chips in ai prompt', () {
    final prompt = buildFeedbackAiUserPrompt(
      FeedbackAiDraftInput(
        studentName: '李四',
        subject: '数学',
        fieldValues: const {
          'performanceNote': '板书跟写完整',
          'attitudeNote': '愿意订正',
          'suggestionNote': '每天练 3 道变式',
        },
        selectedVocab: const [
          LessonFeedbackVocab(
            id: 'p1',
            groupKey: 'performance',
            label: '认真听讲',
            sortOrder: 1,
            isActive: true,
          ),
          LessonFeedbackVocab(
            id: 's1',
            groupKey: 'suggestion',
            label: '多复习错题',
            sortOrder: 1,
            isActive: true,
          ),
        ],
      ),
    );
    expect(prompt, contains('课堂表现线索：认真听讲'));
    expect(prompt, contains('课堂表现补充：板书跟写完整'));
    expect(prompt, contains('学习态度补充：愿意订正'));
    expect(prompt, contains('建议线索：多复习错题'));
    expect(prompt, contains('建议补充：每天练 3 道变式'));
    expect(prompt, isNot(contains('课堂表现：认真听讲；板书跟写完整')));
  });

  test('ai prompt omits empty fields and detects prompt dumps', () {
    final prompt = buildFeedbackAiUserPrompt(
      const FeedbackAiDraftInput(
        studentName: '李四',
        subject: '数学',
        fieldValues: {
          'keywords': '开口方向',
          'homework': '',
        },
        selectedVocab: [],
      ),
    );
    expect(prompt, contains('课堂重点线索：开口方向'));
    expect(prompt, isNot(contains('课后作业')));
    expect(prompt, isNot(contains('（未填）')));
    expect(prompt, contains('线索不是成稿'));
    expect(buildFeedbackAiMessages(
      const FeedbackAiDraftInput(
        studentName: '李四',
        subject: '数学',
        fieldValues: {'keywords': '开口方向'},
        selectedVocab: [],
      ),
    ), hasLength(3));
    expect(
      looksLikeFeedbackAiPrompt(
        '只输出有内容的栏目；未填的栏目整段省略，不要写空。\n学生：陈擎宇\n课后作业：（未填）',
      ),
      isTrue,
    );
    expect(
      looksLikeFeedbackAiPrompt(
        '根据下列课堂线索写家长可见的课后反馈。线索不是成稿，必须改写成连贯句子。',
      ),
      isTrue,
    );
    expect(
      looksLikeFeedbackAiPrompt('陈擎宇家长您好，今天的《物理》反馈：\n\n【课堂表现】\n认真听讲。'),
      isFalse,
    );
  });
}
