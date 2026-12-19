import 'dart:math';

import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/write_access.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_params.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';

/// 规则包在线分享（方案第八节第一部分，D4、D10、D12）。服务器只保存规则包本身；
/// 参数（单价等）、课时与学生资料从不离开本机。

/// 分享码：20 位 Crockford Base32，显示为 4 组、每组 5 位。输入忽略大小写、空白与连字符，
/// O 视为 0，I / L 视为 1；与服务端 `normalizeShareCode` 相同。
String? normalizeRuleShareCode(String input) {
  final code = input
      .toUpperCase()
      .replaceAll(RegExp(r'[\s-]'), '')
      .replaceAll('O', '0')
      .replaceAll(RegExp('[IL]'), '1');
  if (!RegExp(r'^[0-9A-HJKMNP-TV-Z]{20}$').hasMatch(code)) return null;
  return [for (var i = 0; i < 20; i += 5) code.substring(i, i + 5)].join('-');
}

/// 有效期：7 / 30 / 90 天、指定日期（北京时间当天结束）或长期有效（D10）。
class RuleShareExpiry {
  const RuleShareExpiry.days(int this.days) : date = null;
  const RuleShareExpiry.date(DateTime this.date) : days = null;
  const RuleShareExpiry.never()
      : days = null,
        date = null;

  final int? days;
  final DateTime? date;

  static const dayOptions = [7, 30, 90];

  Map<String, Object?> toJson() => days != null
      ? {'kind': 'days', 'days': days}
      : date != null
          ? {
              'kind': 'date',
              'date':
                  '${date!.year.toString().padLeft(4, '0')}-${date!.month.toString().padLeft(2, '0')}-${date!.day.toString().padLeft(2, '0')}'
            }
          : {'kind': 'never'};

  String get label => days != null
      ? '$days 天'
      : date != null
          ? '至 ${toJson()['date']}'
          : '长期有效';
}

DateTime? _ms(Object? value) =>
    value is int ? DateTime.fromMillisecondsSinceEpoch(value, isUtc: true) : null;

/// 北京时间日期（与服务端一致），用于显示有效期。
String ruleShareDate(DateTime at) {
  final b = at.toUtc().add(const Duration(hours: 8));
  return '${b.year}-${b.month.toString().padLeft(2, '0')}-${b.day.toString().padLeft(2, '0')}';
}

/// 有效期显示：服务器把「指定日期」存为北京时间次日 0 点，显示时减 1 毫秒落回当天。
String ruleShareExpiryText(DateTime? expiresAt) => expiresAt == null
    ? '长期有效'
    : '${ruleShareDate(expiresAt.subtract(const Duration(milliseconds: 1)))} 到期';

const ruleShareStatusLabels = {
  'active': '有效',
  'expired': '已过期',
  'revoked': '已撤销',
  'taken_down': '已被管理员下架',
  'missing': '分享码不存在',
};

/// 「我的分享」中的一行。
class RuleShareSummary {
  const RuleShareSummary({
    required this.code,
    required this.packageId,
    required this.version,
    required this.name,
    required this.status,
    required this.expiresAt,
    required this.importCount,
    required this.versions,
    this.takedownReason,
  });
  final String code;
  final String packageId;
  final String version;
  final String name;
  final String status;
  final DateTime? expiresAt;
  final int importCount;
  final int versions;
  final String? takedownReason;

  bool get closed => status == 'revoked' || status == 'taken_down';
  String get statusLabel => ruleShareStatusLabels[status] ?? status;

  static RuleShareSummary fromJson(Map json) => RuleShareSummary(
        code: json['code'] as String,
        packageId: json['packageId'] as String,
        version: json['version'] as String,
        name: json['name'] as String? ?? '',
        status: json['status'] as String,
        expiresAt: _ms(json['expiresAt']),
        importCount: json['importCount'] as int? ?? 0,
        versions: json['versions'] as int? ?? 1,
        takedownReason: json['takedownReason'] as String?,
      );
}

/// 按分享码读取到的规则包（不含分享者身份）。
class SharedRulePackage {
  const SharedRulePackage({
    required this.code,
    required this.packageId,
    required this.version,
    required this.name,
    required this.description,
    required this.expiresAt,
    required this.contentHash,
    required this.content,
    required this.own,
    required this.canRecord,
  });
  final String code;
  final String packageId;
  final String version;
  final String name;
  final String description;
  final DateTime? expiresAt;
  final String contentHash;
  final String content;
  final bool own;

  /// 服务器按会员状态给出；未开通会员可以导入和试算，但不能用于记课（D12）。
  final bool canRecord;

  static SharedRulePackage fromJson(Map json) => SharedRulePackage(
        code: json['code'] as String,
        packageId: json['packageId'] as String,
        version: json['version'] as String,
        name: json['name'] as String? ?? '',
        description: json['description'] as String? ?? '',
        expiresAt: _ms(json['expiresAt']),
        contentHash: json['contentHash'] as String,
        content: json['content'] as String,
        own: json['own'] == true,
        canRecord: json['canRecord'] != false,
      );
}

class RuleShareRemoteStatus {
  const RuleShareRemoteStatus(
      {required this.code, required this.status, this.packageId, this.version, this.expiresAt});
  final String code;
  final String status;
  final String? packageId;
  final String? version;
  final DateTime? expiresAt;

  static RuleShareRemoteStatus fromJson(Map json) => RuleShareRemoteStatus(
        code: json['code'] as String,
        status: json['status'] as String,
        packageId: json['packageId'] as String?,
        version: json['version'] as String?,
        expiresAt: _ms(json['expiresAt']),
      );
}

/// 分享接口不可用或被拒绝；界面直接显示 [message]。
class RuleShareFailure implements Exception {
  const RuleShareFailure(this.message, {this.status = 0, this.unsupported = false});
  final String message;
  final int status;

  /// 云端服务器没有分享接口（尚未升级）。
  final bool unsupported;
  @override
  String toString() => message;
}

const ruleShareUnsupportedReason = '云端服务暂不支持规则包分享，升级后可用';

/// 未开通会员：可以把分享的规则包加入「我的规则包」并试算，但不能绑定机构、不能记课（D12）。
const ruleShareMemberRecordingMessage = '开通会员后可用于记课';

/// 分享接口（必须登录，D12）。
class RuleShareClient {
  RuleShareClient(this.client);
  final CloudClient client;

  Future<Map<String, dynamic>> _call(String method, String path,
      [Map<String, dynamic>? payload]) async {
    if (client.token == null) {
      throw const RuleShareFailure('请登录云端账号后使用规则包分享');
    }
    try {
      return await client.request(method, path, payload);
    } on CloudFailure catch (e) {
      if (e.status == 404 && e.message == '接口不存在') {
        throw RuleShareFailure(ruleShareUnsupportedReason, status: 404, unsupported: true);
      }
      throw RuleShareFailure(
          switch (e.status) {
            401 => '登录已失效，请重新登录',
            _ => e.message,
          },
          status: e.status);
    }
  }

  static String _path(String code) =>
      '/v1/rule-shares/${Uri.encodeComponent(normalizeRuleShareCode(code) ?? code)}';

  Future<RuleShareSummary> create(String content, RuleShareExpiry expiry) async =>
      RuleShareSummary.fromJson(await _call(
          'POST', '/v1/rule-shares', {'content': content, 'expiry': expiry.toJson()}));

  Future<List<RuleShareSummary>> mine() async => [
        for (final r in ((await _call('GET', '/v1/rule-shares'))['rows'] as List? ?? const []))
          RuleShareSummary.fromJson(r as Map)
      ];

  Future<RuleShareSummary> setExpiry(String code, RuleShareExpiry expiry) async =>
      RuleShareSummary.fromJson(
          await _call('POST', '${_path(code)}/expiry', {'expiry': expiry.toJson()}));

  Future<RuleShareSummary> revoke(String code) async =>
      RuleShareSummary.fromJson(await _call('POST', '${_path(code)}/revoke', {}));

  Future<RuleShareSummary> newVersion(String code, String content) async =>
      RuleShareSummary.fromJson(
          await _call('POST', '${_path(code)}/versions', {'content': content}));

  Future<SharedRulePackage> read(String code) async {
    final json = await _call('GET', _path(code));
    if (json['format'] != 'ttm-rule-share-v1') {
      throw const RuleShareFailure('分享内容格式不受支持，请更新软件');
    }
    return SharedRulePackage.fromJson(json);
  }

  Future<void> confirmImport(String code, String version) =>
      _call('POST', '${_path(code)}/import', {'version': version});

  Future<Map<String, dynamic>> assignInstitutionCode(
          {required String requestId, required String name}) =>
      _call('POST', '/v1/institution-codes',
          {'requestId': requestId, 'name': name});

  Future<List<RuleShareRemoteStatus>> status(List<String> codes) async => codes.isEmpty
      ? const []
      : [
          for (final r in ((await _call('POST', '/v1/rule-shares/status', {'codes': codes}))['rows']
                  as List? ??
              const []))
            RuleShareRemoteStatus.fromJson(r as Map)
        ];
}

/// 本账号的一份自制或导入的规则包版本（user_rule_packages，随账号同步）。
class UserRulePackage {
  const UserRulePackage({
    required this.packageId,
    required this.version,
    required this.source,
    required this.shareCode,
    required this.contentHash,
    required this.content,
  });
  final String packageId;
  final String version;

  /// authored / file / share。
  final String source;
  final String? shareCode;
  final String contentHash;
  final String content;

  String get name {
    final n = rulePackageName(content);
    return n.isEmpty ? packageId : n;
  }

  String get sourceLabel => switch (source) {
        'share' => '分享 · 非官方',
        'file' => '导入 · 非官方',
        _ => '自制',
      };
}

/// 加入前的检查结果：用户模式四道把关（格式与静态检查、测试与覆盖、中文回译；试算另行进行）。
class RuleShareCheck {
  const RuleShareCheck(
      {required this.accepted, required this.aiText, required this.translation});
  final bool accepted;
  final String aiText;
  final List<String> translation;
}

class RuleShareImportResult {
  const RuleShareImportResult({required this.target, required this.action, required this.message});
  final RuleTarget target;

  /// 引擎导入身份：new / upgrade / duplicate / renamed（第七节，任务 05）。
  final String action;
  final String message;
}

/// 有新版本的已导入分享。
class RuleShareUpdate {
  const RuleShareUpdate(
      {required this.code,
      required this.packageId,
      required this.localVersion,
      required this.remoteVersion,
      required this.name});
  final String code;
  final String packageId;
  final String localVersion;
  final String remoteVersion;
  final String name;
}

/// 本机一侧：选择可分享的规则包、检查与试算分享内容、保存到 user_rule_packages、新版本提示。
class RuleSharingService {
  RuleSharingService(this.db, {DateTime Function()? now}) : _now = now ?? DateTime.now;
  final Database db;
  final DateTime Function() _now;

  /// D55：云端不支持规则框架时分享入口与规则机构入口一起停用，原因相同。
  static bool get supported => RulesInstitutionService.frameworkSupported;
  static String? get unsupportedReason => supported ? null : rulesUnsupportedReason;

  RulesInstitutionService get institutions => RulesInstitutionService(db, now: _now);
  bool get readOnly => institutions.readOnly;

  List<UserRulePackage> userPackages() => [
        for (final r in db.select(
            'SELECT package_id, version, source, share_code, content_hash, content FROM user_rule_packages '
            'WHERE hidden = 0 ORDER BY package_id, created_at, version'))
          UserRulePackage(
              packageId: r['package_id'] as String,
              version: r['version'] as String,
              source: r['source'] as String,
              shareCode: r['share_code'] as String?,
              contentHash: r['content_hash'] as String,
              content: r['content'] as String)
      ];

  UserRulePackage? userPackage(String packageId, String version) {
    for (final p in userPackages()) {
      if (p.packageId == packageId && p.version == version) return p;
    }
    return null;
  }

  /// 同一规则包 ID、版本更高的本机版本（用于给已有分享码发布新版本）。
  List<UserRulePackage> newerVersions(String packageId, String version) => [
        for (final p in userPackages())
          if (p.packageId == packageId && compareRuleVersions(p.version, version) > 0) p
      ]..sort((a, b) => compareRuleVersions(a.version, b.version));

  static String _engineMessage(Map<String, Object?> out) {
    final error = out['error'];
    if (error is Map) return (error['aiText'] ?? error['message'] ?? '规则包检查未通过').toString();
    return '规则包检查未通过';
  }

  /// 分享码导入渠道的四道把关（用户模式）：冒充官方的规则包在第一道被拒绝。
  RuleShareCheck check(String content) {
    final gate = localSalaryEngine({
      'op': 'gate',
      'package': content,
      'input': {'mode': 'user', 'channel': 'share'},
    });
    if (gate['ok'] != true) {
      return RuleShareCheck(accepted: false, aiText: _engineMessage(gate), translation: const []);
    }
    final report = gate['result'] as Map;
    final translation = [
      for (final g in (report['gates'] as List))
        if ((g as Map)['gate'] == 'translation')
          for (final l in (g['lines'] as List? ?? const [])) '$l'
    ];
    return RuleShareCheck(
        accepted: report['accepted'] == true,
        aiText: (report['aiText'] ?? '').toString(),
        translation: translation);
  }

  /// 第四道：用任意数据试算一节课（不写库，未开通会员也可以使用）。
  Map<String, Object?> trialSession(String content,
      {required Map<String, Object?> params,
      required String lessonType,
      required int minutes,
      String? gradeKey,
      bool noShow = false}) {
    final out = localSalaryEngine({
      'op': 'trial',
      'package': content,
      'params': params,
      'input': {
        'stage': 'session',
        'input': {
          'lesson': {'type': lessonType, 'minutes': minutes, if (noShow) 'noShow': true},
          if (gradeKey != null) 'grade': {'key': gradeKey},
        },
      },
    });
    if (out['ok'] != true) throw AppException(_engineMessage(out));
    return ((out['result'] as Map)['result'] as Map).cast<String, Object?>();
  }

  static String _hex(int bytes) {
    final random = Random.secure();
    return List.generate(bytes, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  /// 资料库只读时能否把分享的规则包存入「我的规则包」：只有只读原因是会员（服务器在读取分享时
  /// 给出 `canRecord = false`）才允许；同步异常、冲突等其他原因造成的只读一律不放行。
  bool canSaveShare(SharedRulePackage share) => !readOnly || !share.canRecord;

  /// 通过检查后存入 user_rule_packages（来源 share、记下分享码）。保留原 ID；与本账号已有的
  /// 同 ID 规则包冲突且不是它的新版本时改用新 ID（引擎 `identity`，任务 05）。
  /// 未开通会员也可以保存（D12），但不能绑定机构、不能记课（[requireRecording]）。
  RuleShareImportResult importShared(SharedRulePackage share) {
    if (!supported) throw const AppException(rulesUnsupportedReason);
    if (!canSaveShare(share)) throw const AppException(readOnlyDataMessage, code: 'READ_ONLY');
    final checked = check(share.content);
    if (!checked.accepted) throw AppException(checked.aiText);
    final identity = localSalaryEngine({
      'op': 'identity',
      'package': share.content,
      'input': {
        'channel': 'share',
        'existing': [
          for (final r in db.select('SELECT package_id, version, content_hash FROM user_rule_packages'))
            {'id': r['package_id'], 'version': r['version'], 'contentHash': r['content_hash']}
        ],
        'random': _hex(16),
      },
    });
    if (identity['ok'] != true) throw AppException(_engineMessage(identity));
    final id = identity['result'] as Map;
    final content = (id['content'] as String?) ??
        ((localSalaryEngine({'op': 'canonical', 'package': share.content})['result'] as Map)['canonical']
            as String);
    final target = RuleTarget(
        packageId: id['packageId'] as String,
        version: id['version'] as String,
        source: 'user',
        contentHash: id['contentHash'] as String,
        text: content,
        params: const {});
    final action = id['action'] as String;
    if (action != 'duplicate') {
      final now = _now().toUtc().toIso8601String();
      _insertSharedPackage(
          [target.packageId, target.version, target.contentHash, share.code, content, now, now]);
    }
    final message = switch (action) {
      'duplicate' => '你已经有这份规则包（${target.version}），没有重复加入',
      'upgrade' => '已加入新版本 ${target.version}；使用旧版本的机构需要在下方切换后才按新版本计算',
      'renamed' => (id['message'] as String?) ?? '已作为另一份规则包导入（新 ID ${target.packageId}），原有规则包不受影响',
      _ => '已加入我的规则包：${share.name} ${target.version}',
    };
    return RuleShareImportResult(
        target: target,
        action: action,
        message: readOnly ? '$message。$ruleShareMemberRecordingMessage' : message);
  }

  static const _insertSql =
      'INSERT INTO user_rule_packages (package_id, version, content_hash, source, share_code, content, hidden, created_at, updated_at) '
      "VALUES (?, ?, ?, 'share', ?, ?, 0, ?, ?)";

  /// user_rule_packages 上允许存在的触发器：迁移 050 的不可变保护（只拦 UPDATE / DELETE）
  /// 与 RecordSyncStore 的同步捕获（只写 sync_journal）。
  static const _allowedTriggers = {
    'guard_user_rule_packages_update',
    'guard_user_rule_packages_delete',
    'sync_user_rule_packages_insert',
    'sync_user_rule_packages_update',
    'sync_user_rule_packages_delete',
    'payroll_package_ai',
    'payroll_package_au',
    'payroll_package_ad',
  };

  int _count(String sql) => db.select(sql).first.values.first as int;

  /// 只读（query_only）时的唯一写入例外：在一个同步执行的保存点内临时解除只读，只插入这一行
  /// user_rule_packages（同步捕获触发器随之写入一条 sync_journal，会员开通后随队列推送），
  /// 核对本次改动的行数后立即恢复只读。期间不经过任何异步等待，其他代码无法插入写入；
  /// 出现计划外的触发器或行数不符时整体回滚。
  void _insertSharedPackage(List<Object?> values) {
    final queryOnly = readOnly;
    if (!queryOnly) {
      db.execute(_insertSql, values);
      return;
    }
    final triggers = {
      for (final r in db.select(
          "SELECT name FROM sqlite_master WHERE type = 'trigger' AND tbl_name = 'user_rule_packages'"))
        r['name'] as String
    };
    if (!_allowedTriggers.containsAll(triggers)) {
      throw const AppException('规则包表上有未知的触发器，只读期间不能保存');
    }
    final hasJournal = db
        .select("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'sync_journal'")
        .isNotEmpty;
    if (hasJournal &&
        db.select("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'sync_conflicts'").isNotEmpty &&
        _count('SELECT COUNT(*) FROM sync_conflicts') > 0) {
      throw const AppException(readOnlyDataMessage, code: 'READ_ONLY');
    }
    final changesBefore = _count('SELECT total_changes()');
    final journalBefore = hasJournal ? _count('SELECT COUNT(*) FROM sync_journal') : 0;
    db.execute('PRAGMA query_only = OFF');
    try {
      db.execute('SAVEPOINT shared_package_read_only');
      try {
        db.execute(_insertSql, values);
        final journal = (hasJournal ? _count('SELECT COUNT(*) FROM sync_journal') : 0) - journalBefore;
        final changes = _count('SELECT total_changes()') - changesBefore;
        final payrollWrites = triggers.contains('payroll_package_ai') ? 2 : 0;
        if (journal < 0 ||
            journal > 1 ||
            changes != 1 + journal + payrollWrites) {
          throw StateError('只读期间保存规则包时出现了计划外的写入（$changes 行）');
        }
        db.execute('RELEASE shared_package_read_only');
      } catch (_) {
        db.execute('ROLLBACK TO shared_package_read_only');
        db.execute('RELEASE shared_package_read_only');
        rethrow;
      }
    } finally {
      db.execute('PRAGMA query_only = ON');
    }
  }

  /// 用于记课（新建机构、切换机构版本）前的检查：会员到期、资料只读时不可用（D12）。
  void requireRecording() {
    if (readOnly) throw const AppException(ruleShareMemberRecordingMessage, code: 'READ_ONLY');
  }

  /// 用分享来的规则包新建规则模式机构，从本月 1 日起计薪。
  String createInstitution(
      {String? id,
      String? publicCode,
      required String name,
      required RuleTarget target,
      required List<({String key, String label})> grades}) {
    requireRecording();
    return institutions.createInstitution(
        id: id, publicCode: publicCode, name: name, target: target, grades: grades);
  }

  /// 通过分享码导入的规则包：每个分享码取本机最高版本。
  List<UserRulePackage> importedShares() {
    final best = <String, UserRulePackage>{};
    for (final p in userPackages()) {
      final code = p.shareCode;
      if (p.source != 'share' || code == null) continue;
      final key = normalizeRuleShareCode(code) ?? code;
      final current = best[key];
      if (current == null || compareRuleVersions(p.version, current.version) > 0) best[key] = p;
    }
    return best.values.toList();
  }

  /// 服务器状态 → 有新版本的已导入分享（由用户自行选择是否更新）。
  List<RuleShareUpdate> updatesFrom(List<RuleShareRemoteStatus> rows) {
    final remote = {
      for (final r in rows)
        if (r.status == 'active' && r.version != null) normalizeRuleShareCode(r.code) ?? r.code: r
    };
    return [
      for (final p in importedShares())
        if (remote[normalizeRuleShareCode(p.shareCode!) ?? p.shareCode] case final r?)
          if (compareRuleVersions(r.version!, p.version) > 0)
            RuleShareUpdate(
                code: r.code,
                packageId: p.packageId,
                localVersion: p.version,
                remoteVersion: r.version!,
                name: p.name)
    ];
  }

  Future<List<RuleShareUpdate>> checkUpdates(RuleShareClient client) async {
    final codes = [for (final p in importedShares()) p.shareCode!];
    if (codes.isEmpty) return const [];
    return updatesFrom(await client.status(codes));
  }

  /// 最近一条修订使用 [packageId] 的旧版本的规则模式机构（导入新版本后提示切换）。
  List<RuleBindingInfo> institutionsOnOlder(String packageId, String version) => [
        for (final b in institutions.bindings())
          if (!b.official && b.packageId == packageId && compareRuleVersions(b.version, version) < 0) b
      ];

  /// 把机构切换到新版本：沿用现有参数，新版本新增参数用规则包默认值，从本月 1 日起生效。
  RuleTarget switchTarget(RuleBindingInfo binding, RuleTarget next) {
    final decls = ruleParamDecls(next.text);
    return RuleTarget(
        packageId: next.packageId,
        version: next.version,
        source: 'user',
        contentHash: next.contentHash,
        text: next.text,
        params: ruleParamsForDecls(decls, ruleParamsWithDefaults(decls, binding.params)));
  }

  RulesChangePreview previewSwitch(RuleBindingInfo binding, RuleTarget next) => institutions.preview(
      institutionId: binding.institutionId,
      target: switchTarget(binding, next),
      choice: RuleEffectiveChoice.monthStart);

  String applySwitch(RuleBindingInfo binding, RuleTarget next) {
    requireRecording();
    return institutions.apply(
        institutionId: binding.institutionId,
        target: switchTarget(binding, next),
        choice: RuleEffectiveChoice.monthStart,
        reason: '更新分享的规则包到 ${next.version}');
  }
}
