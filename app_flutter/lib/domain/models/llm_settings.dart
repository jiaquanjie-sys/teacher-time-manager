import 'dart:convert';

class LlmSettings {
  const LlmSettings({
    this.baseUrl = '',
    this.model = '',
    this.apiKey = '',
    this.schedulePrompt = '',
    this.feedbackPrompt = '',
  });

  final String baseUrl;
  final String model;
  final String apiKey;

  /// 空则使用内置 `defaultAiScheduleSystemPrompt`。
  final String schedulePrompt;

  /// 空则使用内置 `defaultFeedbackAiSystemPrompt`。
  final String feedbackPrompt;

  static const empty = LlmSettings();

  bool get isConfigured =>
      baseUrl.trim().isNotEmpty &&
      model.trim().isNotEmpty &&
      apiKey.trim().isNotEmpty;

  LlmSettings copyWith({
    String? baseUrl,
    String? model,
    String? apiKey,
    String? schedulePrompt,
    String? feedbackPrompt,
    bool clearApiKey = false,
  }) {
    return LlmSettings(
      baseUrl: baseUrl ?? this.baseUrl,
      model: model ?? this.model,
      apiKey: clearApiKey ? '' : (apiKey ?? this.apiKey),
      schedulePrompt: schedulePrompt ?? this.schedulePrompt,
      feedbackPrompt: feedbackPrompt ?? this.feedbackPrompt,
    );
  }

  Map<String, Object?> toJson() => {
        'baseUrl': baseUrl,
        'model': model,
        'apiKey': apiKey,
        'schedulePrompt': schedulePrompt,
        'feedbackPrompt': feedbackPrompt,
      };

  Map<String, Object?> toExportJson() => {
        'baseUrl': baseUrl,
        'model': model,
        'apiKey': '',
        'schedulePrompt': schedulePrompt,
        'feedbackPrompt': feedbackPrompt,
      };

  String toJsonString() => jsonEncode(toJson());

  String toExportJsonString() => jsonEncode(toExportJson());

  static LlmSettings fromJsonString(String raw) {
    if (raw.trim().isEmpty) return empty;
    try {
      final json = jsonDecode(raw);
      if (json is! Map) return empty;
      return LlmSettings(
        baseUrl: _text(json['baseUrl']),
        model: _text(json['model']),
        apiKey: _text(json['apiKey']),
        schedulePrompt: _text(json['schedulePrompt']),
        feedbackPrompt: _text(json['feedbackPrompt']),
      );
    } catch (_) {
      return empty;
    }
  }
}

String normalizeChatCompletionsUrl(String raw) {
  var url = raw.trim();
  if (url.isEmpty) return '';
  if (url.endsWith('/')) url = url.substring(0, url.length - 1);
  if (url.endsWith('/chat/completions')) return url;
  if (url.endsWith('/v1')) return '$url/chat/completions';
  return '$url/v1/chat/completions';
}

String _text(Object? value) {
  if (value == null) return '';
  return value.toString().trim();
}
