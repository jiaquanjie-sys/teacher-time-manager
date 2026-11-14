import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/models/holiday_calendar.dart';

class HolidayCalendarClient {
  HolidayCalendarClient({
    HttpClient Function()? clientFactory,
    this.timeout = const Duration(seconds: 20),
    this.baseUrl = 'https://timor.tech/api/holiday/year',
  }) : _clientFactory = clientFactory ?? HttpClient.new;

  final HttpClient Function() _clientFactory;
  final Duration timeout;
  final String baseUrl;

  HolidayYearFetcher get fetcher => fetchYearJson;

  Future<String> fetchYearJson(int year) async {
    final uri = Uri.parse('$baseUrl/$year');
    final client = _clientFactory();
    client.connectionTimeout = timeout;
    try {
      final request = await client.getUrl(uri).timeout(timeout);
      request.headers.set(HttpHeaders.userAgentHeader, 'TeacherTimeManager');
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(timeout);
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw AppException('节假日接口请求失败（${response.statusCode}）');
      }
      return body;
    } on AppException {
      rethrow;
    } on SocketException {
      throw const AppException('无法连接节假日接口，请检查网络');
    } on TimeoutException {
      throw const AppException('节假日接口请求超时');
    } on HttpException {
      throw const AppException('节假日接口请求失败');
    } on HandshakeException {
      throw const AppException('节假日接口证书校验失败');
    } finally {
      client.close(force: true);
    }
  }
}
