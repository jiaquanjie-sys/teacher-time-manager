import 'package:flutter/material.dart';

import 'package:teacher_time_manager/app/routes.dart';

class ModulePlaceholderPage extends StatelessWidget {
  const ModulePlaceholderPage({super.key, required this.section});

  final AppSection section;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(section.label, style: theme.textTheme.headlineMedium),
              const SizedBox(height: 12),
              Text(section.placeholderHint, style: theme.textTheme.bodyLarge),
            ],
          ),
        ),
      ),
    );
  }
}
