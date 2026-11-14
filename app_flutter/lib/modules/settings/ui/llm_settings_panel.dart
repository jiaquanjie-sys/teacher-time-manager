import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:flutter/material.dart';

import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/llm_settings.dart';
import 'package:teacher_time_manager/domain/models/user_preferences.dart';
import 'package:teacher_time_manager/domain/services/ai_schedule_prompts.dart';
import 'package:teacher_time_manager/domain/services/feedback_ai.dart';
import 'package:teacher_time_manager/domain/services/openai_compatible_client.dart';

class LlmSettingsPanel extends StatefulWidget {
  const LlmSettingsPanel({super.key, required this.repo});

  final UserSettingsRepository repo;

  @override
  State<LlmSettingsPanel> createState() => _LlmSettingsPanelState();
}

class _LlmSettingsPanelState extends State<LlmSettingsPanel> {
  final _baseUrl = TextEditingController();
  final _model = TextEditingController();
  final _apiKey = TextEditingController();
  final _schedulePrompt = TextEditingController();
  final _feedbackPrompt = TextEditingController();
  var _obscureKey = true;
  var _saving = false;
  var _testing = false;
  String? _message;
  var _messageError = false;

  @override
  void initState() {
    super.initState();
    final settings = LlmSettings.fromJsonString(
      widget.repo.getPreferences().llmSettingsJson,
    );
    _baseUrl.text = settings.baseUrl;
    _model.text = settings.model;
    _apiKey.text = settings.apiKey;
    _schedulePrompt.text = settings.schedulePrompt.trim().isEmpty
        ? defaultAiScheduleSystemPrompt
        : settings.schedulePrompt;
    _feedbackPrompt.text = settings.feedbackPrompt.trim().isEmpty
        ? defaultFeedbackAiSystemPrompt
        : settings.feedbackPrompt;
  }

  @override
  void dispose() {
    _baseUrl.dispose();
    _model.dispose();
    _apiKey.dispose();
    _schedulePrompt.dispose();
    _feedbackPrompt.dispose();
    super.dispose();
  }

  LlmSettings get _draft => LlmSettings(
        baseUrl: _baseUrl.text.trim(),
        model: _model.text.trim(),
        apiKey: _apiKey.text.trim(),
        schedulePrompt: _schedulePromptToSave,
        feedbackPrompt: _feedbackPromptToSave,
      );

  String get _schedulePromptToSave {
    final text = _schedulePrompt.text.trim();
    if (text.isEmpty || text == defaultAiScheduleSystemPrompt.trim()) {
      return '';
    }
    return _schedulePrompt.text;
  }

  String get _feedbackPromptToSave {
    final text = _feedbackPrompt.text.trim();
    if (text.isEmpty || text == defaultFeedbackAiSystemPrompt.trim()) {
      return '';
    }
    return _feedbackPrompt.text;
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      widget.repo.updatePreferences(
        UpdatePreferencesInput(llmSettingsJson: _draft.toJsonString()),
      );
      if (!mounted) return;
      setState(() {
        _saving = false;
        _messageError = false;
        _message = '大模型接口已保存。不预置任何厂商，请填写你自己的兼容接口。';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _messageError = true;
        _message = userErrorMessage(error);
      });
    }
  }

  Future<void> _test() async {
    setState(() {
      _testing = true;
      _message = null;
    });
    try {
      await OpenAiCompatibleClient().testConnection(_draft);
      if (!mounted) return;
      setState(() {
        _testing = false;
        _messageError = false;
        _message = '接口可用。';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _testing = false;
        _messageError = true;
        _message = userErrorMessage(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '课后反馈与 AI 排课共用此接口。请自行填写 OpenAI 兼容接口，不默认对接任何一家。'
          'Key 只存在本机；导出数据包时会去掉 Key。',
          style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _baseUrl,
          decoration: const InputDecoration(
            labelText: '接口地址',
            hintText: 'https://你的域名 或 https://你的域名/v1',
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _model,
          decoration: const InputDecoration(
            labelText: '模型名',
            hintText: '填写服务商控制台里的模型 ID',
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _apiKey,
          obscureText: _obscureKey,
          decoration: InputDecoration(
            labelText: 'API Key',
            suffixIcon: IconButton(
              onPressed: () => setState(() => _obscureKey = !_obscureKey),
              icon: Icon(_obscureKey ? Icons.visibility : Icons.visibility_off),
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'AI 排课提示词',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        const Text(
          '内置模板：模型先按 need_slots 要课表，本地回已排和完整空档。可随时改；与内置相同则仍跟版本走。',
          style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _schedulePrompt,
          minLines: 8,
          maxLines: 16,
          decoration: const InputDecoration(
            isDense: true,
            alignLabelWithHint: true,
            labelText: '系统提示词',
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () {
              setState(() {
                _schedulePrompt.text = defaultAiScheduleSystemPrompt;
              });
            },
            child: const Text('恢复内置'),
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          '课后反馈提示词',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        const Text(
          '内置要求：把勾选词条当成线索改写成家长话，不要用顿号原样串标签。可随时改；与内置相同则仍跟版本走。',
          style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _feedbackPrompt,
          minLines: 8,
          maxLines: 16,
          decoration: const InputDecoration(
            isDense: true,
            alignLabelWithHint: true,
            labelText: '系统提示词',
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () {
              setState(() {
                _feedbackPrompt.text = defaultFeedbackAiSystemPrompt;
              });
            },
            child: const Text('恢复内置'),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? '保存中…' : '保存接口'),
            ),
            OutlinedButton(
              onPressed: _testing ? null : _test,
              child: Text(_testing ? '测试中…' : '测试连通'),
            ),
          ],
        ),
        if (_message != null) ...[
          const SizedBox(height: 8),
          Text(
            _message!,
            style: TextStyle(
              color: _messageError ? const Color(0xFFB91C1C) : const Color(0xFF166534),
            ),
          ),
        ],
      ],
    );
  }
}
