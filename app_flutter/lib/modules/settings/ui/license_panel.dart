import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/models/license.dart';
import 'package:teacher_time_manager/domain/services/license_service.dart';
import 'package:teacher_time_manager/domain/services/cloud_membership.dart';

Future<bool> ensureLicenseCanWrite({
  required BuildContext context,
  required LicenseService license,
}) async {
  try {
    license.assertCanWriteSchedule();
    return true;
  } on AppException {
    return showLicenseWriteGate(context: context, license: license);
  }
}

Future<bool> showLicenseWriteGate({
  required BuildContext context,
  required LicenseService license,
}) async {
  final status = license.getStatus();
  if (license.isCloud) {
    await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('需要有效会员'),
                content: Text('${status.message}\n请通过顶部“兑换授权码”开通或续费。'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('知道了'))
                ]));
    return false;
  }
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => _LicenseWriteDialog(license: license, status: status),
  );
  return result == true;
}

class _LicenseWriteDialog extends StatefulWidget {
  const _LicenseWriteDialog({required this.license, required this.status});

  final LicenseService license;
  final LicenseStatus status;

  @override
  State<_LicenseWriteDialog> createState() => _LicenseWriteDialogState();
}

class _LicenseWriteDialogState extends State<_LicenseWriteDialog> {
  String? _error;
  var _importing = false;

  Future<void> _import() async {
    setState(() {
      _importing = true;
      _error = null;
    });
    try {
      final path = await FilePicker.pickFiles(
        dialogTitle: '导入授权文件',
        type: FileType.custom,
        allowedExtensions: ['ttmlic', 'json'],
      );
      final filePath = path?.files.single.path;
      if (filePath == null) {
        setState(() => _importing = false);
        return;
      }
      final next = await widget.license.importFromPath(filePath);
      if (next.canWriteSchedule) {
        if (mounted) Navigator.pop(context, true);
        return;
      }
      setState(() {
        _importing = false;
        _error = next.message;
      });
    } catch (error) {
      setState(() {
        _importing = false;
        _error = userErrorMessage(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('需要授权才能保存排课'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('当前未获有效授权，排课数据无法保存或修改。可继续查看与删除。'),
          const SizedBox(height: 8),
          Text(widget.status.message),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C))),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _importing ? null : _import,
          child: Text(_importing ? '导入中…' : '导入授权文件'),
        ),
      ],
    );
  }
}

class LicenseStatusPanel extends StatelessWidget {
  const LicenseStatusPanel({
    super.key,
    required this.license,
    required this.status,
    required this.onChanged,
  });

  final LicenseService license;
  final LicenseStatus status;
  final VoidCallback onChanged;

  Future<void> _import(BuildContext context) async {
    try {
      final picked = await FilePicker.pickFiles(
        dialogTitle: '导入授权文件',
        type: FileType.custom,
        allowedExtensions: ['ttmlic', 'json'],
      );
      final path = picked?.files.single.path;
      if (path == null) return;
      await license.importFromPath(path);
      onChanged();
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:
              Text(userErrorMessage(error)),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final licenseView = status.license;
    if (license.isCloud) {
      final member = (license as CloudLicenseService).membership;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(status.message),
        const Text('会员绑定当前登录账号。换设备后登录同一账号即可使用。'),
        Wrap(spacing: 8, children: [
          FilledButton(
              onPressed: member.openRedeem, child: const Text('兑换授权码 / 续费')),
          OutlinedButton(onPressed: member.refresh, child: const Text('刷新会员')),
          if (member.trialEligible)
            OutlinedButton(
                onPressed: member.activateTrial,
                child: const Text('激活1个月免费会员')),
        ]),
      ]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('状态：${licenseStateLabel(status.state)}'),
        Text('排课写入：${status.canWriteSchedule ? '允许' : '禁止（可查看/删除）'}'),
        Text('授权对象：${licenseView?.issuedTo ?? '—'}'),
        Text(
            '范围：${licenseView == null ? '—' : licenseScopeLabel(licenseView.scopeType)}'),
        Text('到期：${licenseView?.expiresAt ?? '—'}'),
        Text(
          status.state == LicenseState.grace
              ? '宽限 ${status.graceDaysRemaining} 天'
              : '剩余 ${status.daysRemaining} 天',
        ),
        if (status.message.isNotEmpty) Text(status.message),
        if (status.deviceWarning != null)
          Text(status.deviceWarning!,
              style: const TextStyle(color: Color(0xFF9A3412))),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: () => _import(context),
              child: const Text('导入授权文件'),
            ),
            OutlinedButton(
              onPressed: () {
                license.clear();
                onChanged();
              },
              child: const Text('清除本地授权'),
            ),
          ],
        ),
      ],
    );
  }
}
