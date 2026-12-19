import 'package:flutter/widgets.dart';
import '../core/platform/desktop_capability.dart';
import '../data/db/bootstrap.dart';
import 'account_session.dart';

class WorkspaceContext {
  const WorkspaceContext({required this.bootstrap, required this.account,
    required this.desktop});
  final BootstrapSuccess bootstrap;
  final AccountSession account;
  final DesktopCapability desktop;
}

abstract interface class WorkspaceComposition {
  Widget buildWorkspace(BuildContext context, WorkspaceContext workspace);
}
