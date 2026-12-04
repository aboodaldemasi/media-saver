import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:multi_downloader/core/theme/app_theme.dart';
import 'package:multi_downloader/core/ui.dart';

void main() {
  testWidgets('design system widgets render', (tester) async {
    var tapped = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Column(
            children: [
              GradientButton(
                label: 'تحليل الرابط',
                icon: Icons.auto_awesome_rounded,
                onPressed: () => tapped = true,
              ),
              const StatusPill(
                label: 'HLS',
                color: AppColors.primary,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('تحليل الرابط'), findsOneWidget);
    expect(find.text('HLS'), findsOneWidget);

    await tester.tap(find.text('تحليل الرابط'));
    expect(tapped, isTrue);
  });
}
