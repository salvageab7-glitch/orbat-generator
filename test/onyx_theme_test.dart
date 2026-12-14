import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbat_core/ui/theme/onyx_preview_page.dart';
import 'package:orbat_core/ui/theme/onyx_theme.dart';
import 'package:orbat_core/ui/theme/onyx_tokens.dart';

void main() {
  test('Onyx theme maps chrome, accent and semantic tokens', () {
    final ThemeData dark = buildOnyxTheme(brightness: Brightness.dark);
    expect(dark.scaffoldBackgroundColor, OnyxColors.page);
    expect(dark.colorScheme.surface, OnyxColors.sheet);
    expect(dark.colorScheme.primary, OnyxColors.ink);
    expect(dark.colorScheme.onPrimary, OnyxColors.onWhite);
    expect(
      dark.extension<OnyxSemanticColors>()?.validationRed,
      OnyxColors.validationRed,
    );

    final ThemeData light = buildOnyxTheme(brightness: Brightness.light);
    expect(light.scaffoldBackgroundColor, OnyxColors.lightPage);
    expect(light.colorScheme.primary, OnyxColors.onWhite);
  });

  testWidgets('Onyx preview renders with the Onyx theme', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildOnyxTheme(
          brightness: Brightness.dark,
          fontFamily: 'Microsoft YaHei',
          fontFamilyFallback: const <String>['Segoe UI'],
        ),
        home: const OnyxPreviewPage(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('编制生成器'), findsOneWidget);
    expect(find.text('Harbour Waltz'), findsOneWidget);
    expect(find.text('Onyx 风格预览'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
