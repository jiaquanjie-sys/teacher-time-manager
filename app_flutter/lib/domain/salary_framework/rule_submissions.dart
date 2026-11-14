import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_sharing.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';

/// 规则包投稿（方案第八节第一部分「投稿」、第十四节）：把自己的规则包申请转为官方规则包。
/// 只上传规则包本身、说明和对应机构；参数（单价等）、课时与学生资料从不离开本机。
/// 采纳后由管理员以新的官方 ID 重新发布，本机的规则包不变。

const ruleSubmissionUnsupportedReason = '云端服务暂不支持规则包投稿，升级后可用';

const ruleSubmissionStatusLabels = {
  'submitted': '已提交，等待审核',
  'in_review': '正在审核',
  'rejected': '未通过',
  'accepted': '已采纳为官方规则包',
  'withdrawn': '已撤回',
};

DateTime? _ms(Object? value) =>
    value is int ? DateTime.fromMillisecondsSinceEpoch(value, isUtc: true) : null;

class RuleSubmissionInstitution {
  const RuleSubmissionInstitution({required this.id, required this.name});
  final String id;
  final String name;
}

/// 「我的投稿」中的一行。
class RuleSubmissionSummary {
  const RuleSubmissionSummary({
    required this.id,
    required this.packageId,
    required this.version,
    required this.name,
    required this.contentHash,
    required this.status,
    required this.description,
    required this.institution,
    required this.proposedInstitution,
    required this.created,
    required this.decidedAt,
    required this.unseen,
    this.rejectReason,
    this.officialPackageId,
    this.officialVersion,
  });
  final String id;
  final String packageId;
  final String version;
  final String name;
  final String contentHash;
  final String status;
  final String description;
  final RuleSubmissionInstitution? institution;
  final String? proposedInstitution;
  final DateTime? created;
  final DateTime? decidedAt;

  /// 审核已有结果、投稿者还没有看过。
  final bool unseen;
  final String? rejectReason;
  final String? officialPackageId;
  final String? officialVersion;

  bool get open => status == 'submitted' || status == 'in_review';
  String get statusLabel => ruleSubmissionStatusLabels[status] ?? status;
  String get targetLabel =>
      institution != null ? institution!.name : '建议新增机构「${proposedInstitution ?? ''}」';

  /// 结果通知文字（只在软件内显示，没有邮件）。
  String get resultText => switch (status) {
        'accepted' => '你的投稿「$name」$version 已被采纳，管理员已发布为官方规则包 $officialPackageId $officialVersion',
        'rejected' => '你的投稿「$name」$version 未通过：${rejectReason ?? ''}',
        _ => '你的投稿「$name」$version $statusLabel',
      };

  static RuleSubmissionSummary fromJson(Map json) {
    final inst = json['institution'];
    final official = json['officialPackage'];
    return RuleSubmissionSummary(
      id: json['id'] as String,
      packageId: json['packageId'] as String,
      version: json['version'] as String,
      name: json['name'] as String? ?? '',
      contentHash: json['contentHash'] as String? ?? '',
      status: json['status'] as String,
      description: json['description'] as String? ?? '',
      institution: inst is Map
          ? RuleSubmissionInstitution(id: inst['id'] as String, name: inst['name'] as String? ?? '')
          : null,
      proposedInstitution: json['proposedInstitution'] as String?,
      created: _ms(json['created']),
      decidedAt: _ms(json['decidedAt']),
      unseen: json['unseen'] == true,
      rejectReason: json['rejectReason'] as String?,
      officialPackageId: official is Map ? official['id'] as String? : null,
      officialVersion: official is Map ? official['version'] as String? : null,
    );
  }
}

class RuleSubmissionList {
  const RuleSubmissionList({required this.rows, required this.institutions, required this.pendingLimit});
  final List<RuleSubmissionSummary> rows;

  /// 可选择的官方机构（启用中）。
  final List<RuleSubmissionInstitution> institutions;
  final int pendingLimit;

  List<RuleSubmissionSummary> get unseen => [for (final r in rows) if (r.unseen) r];
}

/// 投稿接口不可用或被拒绝；界面直接显示 [message]。
class RuleSubmissionFailure implements Exception {
  const RuleSubmissionFailure(this.message, {this.status = 0, this.unsupported = false});
  final String message;
  final int status;

  /// 云端服务器没有投稿接口（尚未升级）。
  final bool unsupported;
  @override
  String toString() => message;
}

/// 投稿接口（必须登录）。
class RuleSubmissionClient {
  RuleSubmissionClient(this.client);
  final CloudClient client;

  Future<Map<String, dynamic>> _call(String method, String path,
      [Map<String, dynamic>? payload]) async {
    if (client.token == null) {
      throw const RuleSubmissionFailure('请登录云端账号后使用规则包投稿');
    }
    try {
      return await client.request(method, path, payload);
    } on CloudFailure catch (e) {
      if (e.status == 404 && e.message == '接口不存在') {
        throw const RuleSubmissionFailure(ruleSubmissionUnsupportedReason, status: 404, unsupported: true);
      }
      throw RuleSubmissionFailure(e.status == 401 ? '登录已失效，请重新登录' : e.message, status: e.status);
    }
  }

  Future<RuleSubmissionList> mine() async {
    final json = await _call('GET', '/v1/rule-submissions');
    if (json['format'] != 'ttm-rule-submissions-v1') {
      throw const RuleSubmissionFailure('投稿列表格式不受支持，请更新软件');
    }
    return RuleSubmissionList(
      rows: [
        for (final r in (json['rows'] as List? ?? const [])) RuleSubmissionSummary.fromJson(r as Map)
      ],
      institutions: [
        for (final i in (json['institutions'] as List? ?? const []))
          RuleSubmissionInstitution(id: (i as Map)['id'] as String, name: i['name'] as String? ?? '')
      ],
      pendingLimit: ((json['limits'] as Map?)?['pending'] as int?) ?? 0,
    );
  }

  /// 投稿：对应已有官方机构（[officialInstitutionId]）或建议新增机构（[proposedInstitution]），二选一。
  Future<RuleSubmissionSummary> submit(
          {required String content,
          required String description,
          String? officialInstitutionId,
          String? proposedInstitution}) async =>
      RuleSubmissionSummary.fromJson(await _call('POST', '/v1/rule-submissions', {
        'content': content,
        'description': description,
        if (officialInstitutionId != null) 'officialInstitutionId': officialInstitutionId,
        if (proposedInstitution != null) 'proposedInstitution': proposedInstitution,
      }));

  Future<RuleSubmissionSummary> markSeen(String id) async => RuleSubmissionSummary.fromJson(
      await _call('POST', '/v1/rule-submissions/${Uri.encodeComponent(id)}/seen', {}));

  /// 撤回待审核或审核中的投稿（结案后不能撤回），腾出同时待审核的名额。
  Future<RuleSubmissionSummary> withdraw(String id) async => RuleSubmissionSummary.fromJson(
      await _call('POST', '/v1/rule-submissions/${Uri.encodeComponent(id)}/withdraw', {}));
}

/// 投稿前的本机检查：与服务器相同的投稿模式把关（格式、测试与覆盖、中文回译、平台语义测试集，
/// 必须提供 semanticParams；D47）。
class RuleSubmissionCheck {
  const RuleSubmissionCheck(
      {required this.accepted, required this.aiText, required this.translation, required this.problems});
  final bool accepted;
  final String aiText;
  final List<String> translation;
  final List<String> problems;
}

class RuleSubmissionService {
  RuleSubmissionService(this.db);
  final Database db;

  /// D55：云端不支持规则框架时投稿入口与规则机构入口一起停用，原因相同。
  static bool get supported => RulesInstitutionService.frameworkSupported;
  static String? get unsupportedReason => supported ? null : rulesUnsupportedReason;

  /// 可投稿的规则包：「我的规则包」中的自制、导入与分享来的版本。
  List<UserRulePackage> packages() => RuleSharingService(db).userPackages();

  RuleSubmissionCheck check(String content) {
    final gate = localSalaryEngine({
      'op': 'gate',
      'package': content,
      'input': {'mode': 'submission', 'channel': 'share'},
    });
    if (gate['ok'] != true) {
      final error = gate['error'];
      final text = error is Map ? (error['aiText'] ?? error['message'] ?? '规则包检查未通过').toString() : '规则包检查未通过';
      return RuleSubmissionCheck(accepted: false, aiText: text, translation: const [], problems: [text]);
    }
    final report = gate['result'] as Map;
    return RuleSubmissionCheck(
      accepted: report['accepted'] == true,
      aiText: (report['aiText'] ?? '').toString(),
      translation: [
        for (final g in (report['gates'] as List))
          if ((g as Map)['gate'] == 'translation')
            for (final l in (g['lines'] as List? ?? const [])) '$l'
      ],
      problems: [for (final p in (report['problems'] as List? ?? const [])) '${(p as Map)['message']}'],
    );
  }

  /// 本机这份规则包已经投稿过的记录（按内容摘要对应）。
  List<RuleSubmissionSummary> submissionsOf(UserRulePackage pkg, List<RuleSubmissionSummary> rows) =>
      [for (final r in rows) if (r.contentHash == pkg.contentHash) r];

  /// 投稿被采纳后，仍在使用投稿规则包（同一规则包 ID，任意版本）的非官方规则机构。
  /// 只用于提示用户改用官方规则包，不自动更改。
  List<RuleBindingInfo> switchCandidates(RuleSubmissionSummary submission) {
    if (submission.status != 'accepted' || submission.officialPackageId == null) return const [];
    return [
      for (final b in RulesInstitutionService(db).bindings())
        if (!b.official && b.packageId == submission.packageId) b
    ];
  }

  /// 改用官方规则包沿用官方更新流程（可选更新：比较回译、沿用参数、预览后确认）。
  /// 取目录中该官方规则包的最新版本；目录中还没有时返回 null。
  RuleUpdateOffer? switchOffer(
      RuleBindingInfo binding, RuleSubmissionSummary submission, OfficialCatalog catalog) {
    final id = submission.officialPackageId;
    final entry = id == null ? null : catalog.latest(id);
    if (entry == null) return null;
    return RuleUpdateOffer(binding: binding, entry: entry, required: false, effectiveMonth: null);
  }
}
