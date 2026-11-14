import 'package:flutter/material.dart';

import 'package:teacher_time_manager/data/db/bootstrap.dart';

class BootstrapErrorPage extends StatelessWidget {
  const BootstrapErrorPage(
      {super.key, required this.failure, this.retry, this.logout});

  final BootstrapFailure failure;
  final VoidCallback? retry;
  final VoidCallback? logout;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: const Color(0xFFF7F1EE),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('无法打开数据库', style: theme.textTheme.headlineMedium),
                const SizedBox(height: 16),
                Text(failure.message, style: theme.textTheme.bodyLarge),
                const SizedBox(height: 24),
                _InfoRow(label: '数据目录', value: failure.dataDir ?? '（未知）'),
                _InfoRow(label: '数据库', value: failure.dbPath ?? '（未知）'),
                _InfoRow(
                    label: '备份位置', value: failure.backupPath ?? '（本次未创建备份）'),
                const SizedBox(height: 16),
                Wrap(children: [
                  if (retry != null)
                    TextButton(onPressed: retry, child: const Text('重试打开数据库')),
                  if (logout != null)
                    TextButton(onPressed: logout, child: const Text('退出账号')),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SelectableText('$label：$value'),
    );
  }
}
