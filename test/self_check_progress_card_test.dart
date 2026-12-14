import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbat_core/core/self_check.dart';
import 'package:orbat_core/ui/self_check_progress_card.dart';
import 'package:orbat_core/ui/theme/onyx_theme.dart';

void main() {
  testWidgets('self-check card animates its progress ring', (tester) async {
    final progress = ValueNotifier<SelfCheckProgress>(
      const SelfCheckProgress(completed: 0, total: 10, label: '准备'),
    );
    addTearDown(progress.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildOnyxTheme(brightness: Brightness.dark),
        home: Scaffold(body: SelfCheckProgressCard(progress: progress)),
      ),
    );
    await tester.pump();
    expect(find.text('环境自检'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);

    progress.value = const SelfCheckProgress(
      completed: 4,
      total: 10,
      label: '检查渲染脚本',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('40%'), findsOneWidget);

    // Long smoke step: determinate ring + orbiting activity dot.
    progress.value = const SelfCheckProgress(
      completed: 9,
      total: 10,
      label: '出图冒烟（真渲染一次）',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('90%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
