import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/lesson_duration_field.dart';

void main() {
  testWidgets('实心课时选项跟随主题色，并用勾标出选中项', (tester) async {
    const seed = Color(0xFF2563EB);
    final theme = ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: seed),
      useMaterial3: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: LessonDurationField(
            appearance: LessonDurationAppearance.solid,
            showLabel: false,
            presets: const [40, 60],
            valueMinutes: 60,
            onChanged: (_) {},
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
    expect(find.text('自定义'), findsOneWidget);

    final materials = tester.widgetList<Material>(find.byType(Material));
    expect(materials.any((item) => item.color == theme.colorScheme.primary), isTrue);
    expect(materials.any((item) => item.color == const Color(0xFF1F6B5A)), isFalse);
    expect(materials.any((item) => item.color == const Color(0xFFE6F4EF)), isFalse);
  });

  testWidgets('深色主题下实心课时选项仍能标出选中项', (tester) async {
    final theme = ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF5EEAD4),
        brightness: Brightness.dark,
      ),
      useMaterial3: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: LessonDurationField(
            appearance: LessonDurationAppearance.solid,
            showLabel: false,
            presets: const [40, 90],
            valueMinutes: 40,
            onChanged: (_) {},
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.check), findsOneWidget);
    final materials = tester.widgetList<Material>(find.byType(Material));
    expect(materials.any((item) => item.color == theme.colorScheme.primary), isTrue);
  });
}
