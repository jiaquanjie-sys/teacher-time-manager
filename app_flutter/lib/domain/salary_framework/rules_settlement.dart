import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';

/// 规则计薪的结算与调整确认：由服务器用权威资料复算后执行，客户端不提交金额（D33）。
/// 结果以服务器来源的同步记录下发，本机下一次同步后显示为「已结算」。
class RulesSettlementClient {
  RulesSettlementClient(this.client);

  final CloudClient client;

  Future<Map<String, dynamic>> settleSession(String sessionId) =>
      _post('/v2/salary/settle', {'kind': 'session', 'sessionId': sessionId});

  /// 一笔延迟权益兑现（`<权益ID>@<触发事件ID>`）：规则包声明 `settlement: per_lesson` 时可单独结算。
  Future<Map<String, dynamic>> settleRedemption(String sourceId) =>
      _post('/v2/salary/settle', {'kind': 'obligation', 'sourceId': sourceId});

  Future<Map<String, dynamic>> settlePeriod({
    required String institutionId,
    required String periodKey,
    required String lineId,
  }) =>
      _post('/v2/salary/settle', {
        'kind': 'period',
        'institutionId': institutionId,
        'periodKey': periodKey,
        'lineId': lineId,
      });

  Future<Map<String, dynamic>> confirmCorrection(String suggestionId) =>
      _post('/v2/salary/corrections/confirm', {'suggestionId': suggestionId});

  /// 服务器确认修订号、结果哈希与待确认的调整建议。
  Future<Map<String, dynamic>> status() => _call('GET', '/v2/salary/status');

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) =>
      _call('POST', path, body);

  Future<Map<String, dynamic>> _call(String method, String path,
      [Map<String, dynamic>? body]) async {
    try {
      return await client.request(method, path, body);
    } on CloudFailure catch (error) {
      if (error.status == 404) {
        throw const AppException('云端服务器尚未支持规则计薪的结算，金额暂按「待同步确认」显示');
      }
      throw AppException(error.message);
    }
  }
}
