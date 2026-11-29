// TAQ-250: a normal build's SuperAdmin agencies tab never shows the built-in sample agencies or
// their made-up counts (48 agencies, 1,420 units). Uses only the old constructor, so it also runs
// against the code before the fix.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/config/demo_data.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/features/super_admin/super_admin_dashboard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('TAQ-250: no sample agencies or hardcoded 48 / 1,420 outside demo builds', (tester) async {
    expect(DemoData.enabled, isFalse, reason: 'tests run as a normal build');
    await tester.binding.setSurfaceSize(const Size(1280, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(useMaterial3: true),
      home: const SuperAdminDashboard(initialIndex: 1),
    ));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    for (final sample in ['إعمار مصر للإدارة العقارية', 'الدار العقارية دبي', 'بالم هيلز للوساطة والتسويق', 'داماك العقارية أبوظبي']) {
      expect(find.text(sample), findsNothing, reason: sample);
    }
    expect(find.text('48'), findsNothing);
    expect(find.text('1,420'), findsNothing);
    expect(find.textContaining('48 '), findsNothing);
    expect(find.text('+12%'), findsNothing);
    // The local-only "add agency" form (it never wrote anywhere) is gone too.
    expect(find.text('إضافة وكالة جديدة'), findsNothing);
  });
}
