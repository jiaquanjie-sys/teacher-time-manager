import 'package:flutter/material.dart';
import 'workspace_access.dart';

Future<bool> ensureWorkspaceCanWrite({
  required BuildContext context,
  required WorkspaceAccess access,
  Future<bool> Function(BuildContext)? onDenied,
}) async {
  if (access.canWrite) {
    access.assertCanWrite();
    return true;
  }
  if (onDenied != null) return onDenied(context);
  await showDialog<void>(context: context, builder: (context) => AlertDialog(
    title: const Text('暂时无法保存'),
    content: Text(access.denialMessage ?? '当前工作区只读'),
    actions: [TextButton(onPressed: () => Navigator.pop(context),
      child: const Text('知道了'))],
  ));
  return false;
}
