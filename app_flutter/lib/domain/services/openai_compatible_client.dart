import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/models/llm_settings.dart';

class OpenAiCompatibleClient {
  OpenAiCompatibleClient({
    HttpClient Function()? clientFactory,
    this.timeout = const Duration(seconds: 60),
  }) : _clientFactory = clientFactory ?? HttpClient.new;

  final HttpClient Function() _clientFactory;
  final Duration timeout;

  Future<String> completeChat({
    required LlmSettings settings,
    required List<Map<String, String>> messages,
    int maxTokens = 600,
    double temperature = 0.6,
    Map<String, Object?> extraBody = const {},
  }) async {
    if (!settings.isConfigured) {
      throw const AppException('请先在设置里填写接口地址、模型名和 API Key');
    }
    final url = normalizeChatCompletionsUrl(settings.baseUrl);
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw const AppException('接口地址无效');
    }
    final client = _clientFactory();
    client.connectionTimeout = const Duration(seconds: 20);
    try {
      Future<({int status, String body})> post(
          Map<String, Object?> payload) async {
        final request = await client.postUrl(uri).timeout(timeout);
        request.headers
            .set(HttpHeaders.authorizationHeader, 'Bearer ${settings.apiKey}');
        request.headers.contentType = ContentType.json;
        request.headers.set(HttpHeaders.acceptHeader, 'application/json');
        request.add(utf8.encode(jsonEncode(payload)));
        final response = await request.close().timeout(timeout);
        final bytes = await response.fold<List<int>>(<int>[], (bytes, chunk) {
          if (bytes.length + chunk.length > 4 * 1024 * 1024) {
            throw const AppException('接口返回内容过大，请减少生成内容后重试');
          }
          return bytes..addAll(chunk);
        }).timeout(timeout);
        final body = utf8.decode(bytes);
        return (status: response.statusCode, body: body);
      }

      final basePayload = <String, Object?>{
        'model': settings.model.trim(),
        'messages': messages,
        'temperature': temperature,
        'max_tokens': maxTokens,
        ...extraBody,
      };
      var result = await post(basePayload);
      if (result.status == 400 && extraBody.isNotEmpty) {
        result = await post({
          'model': settings.model.trim(),
          'messages': messages,
          'temperature': temperature,
          'max_tokens': maxTokens,
        });
      }
      if (result.status < 200 || result.status >= 300) {
        throw AppException(_errorMessage(result.body, result.status));
      }
      return parseChatCompletionContent(result.body);
    } on AppException {
      rethrow;
    } on TimeoutException {
      throw const AppException('接口响应超时，请稍后重试');
    } on SocketException {
      throw const AppException('无法连接接口，请检查地址或网络');
    } on HttpException {
      throw const AppException('接口请求失败');
    } on FormatException {
      throw const AppException('接口返回的不是有效 JSON');
    } finally {
      client.close(force: true);
    }
  }

  Future<void> testConnection(LlmSettings settings) async {
    final text = await completeChat(
      settings: settings,
      messages: const [
        {'role': 'user', 'content': '只回复ok'},
      ],
      maxTokens: 16,
      temperature: 0,
    );
    if (text.trim().isEmpty) {
      throw const AppException('接口已通，但没有返回内容');
    }
  }
}

String parseChatCompletionContent(String body) {
  final decoded = jsonDecode(body);
  if (decoded is! Map) {
    throw const AppException('接口返回格式无法识别');
  }
  final error = decoded['error'];
  if (error is Map) {
    final message = error['message']?.toString().trim() ?? '';
    throw AppException(message.isEmpty ? '接口返回错误' : message);
  }
  final choices = decoded['choices'];
  if (choices is! List || choices.isEmpty) {
    throw const AppException('接口没有返回生成结果');
  }
  final first = choices.first;
  if (first is! Map) {
    throw const AppException('接口返回格式无法识别');
  }
  final message = first['message'];
  final text = _messageText(message is Map ? message : first).trim();
  if (text.isEmpty) {
    throw const AppException('模型没有写出内容，请再试一次；推理模型可把思维关掉，或换一个对话模型');
  }
  return text;
}

String _messageText(Map<dynamic, dynamic> message) {
  return [
    _contentToText(message['content']),
    _contentToText(message['reasoning_content']),
    _contentToText(message['reasoning']),
    _contentToText(message['text']),
  ].firstWhere((item) => item.trim().isNotEmpty, orElse: () => '');
}

String _contentToText(Object? content) {
  if (content == null) return '';
  if (content is String) return content;
  if (content is List) {
    return [
      for (final part in content)
        if (part is String)
          part
        else if (part is Map)
          '${part['text'] ?? part['content'] ?? ''}',
    ].join();
  }
  return content.toString();
}

String _errorMessage(String body, int statusCode) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map) {
      final error = decoded['error'];
      if (error is Map && error['message'] != null) {
        return error['message'].toString();
      }
      if (decoded['message'] != null) {
        return decoded['message'].toString();
      }
    }
  } catch (_) {}
  return '接口返回 $statusCode';
}
