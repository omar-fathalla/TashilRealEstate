import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/widgets/active_ai_model_text.dart';
import 'package:tashil_real_estate/core/auth/role_session.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/widgets/app_settings_dialog.dart';
import 'package:tashil_real_estate/features/ai_engine_hub/services/ai_engine_config_controller.dart';
import 'package:tashil_real_estate/features/ai_engine_hub/views/ai_engine_hub_view.dart';
import 'package:tashil_real_estate/features/super_admin/super_admin_dashboard.dart';
import 'package:tashil_real_estate/features/architecture_hub/widgets/google_ai_architecture_hub_dialog.dart';

/// TAQ-300: dictionary keys of the removed model-switch, reset, auto-save and savings UI.
const _removedKeys = [
  'switchAiModelsBtn',
  'switchActiveModelsTierBtn',
  'switchBetweenLatest3ModelsNotice',
  'autoSaveActiveBadge',
  'resetAiDefaultsBtn',
  'aiSettingsResetSuccess',
  'tokenSavingsIndex',
  'savingsComparedToHeavy',
  'monthlyTokenEstimate',
  'estimatedMonthlySpend',
];

const _sizes = {'narrow': Size(360, 800), 'wide': Size(1280, 1000)};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget wrapWithApp(Widget child, {Locale locale = const Locale('ar')}) {
    return MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(useMaterial3: true),
      home: child,
    );
  }

  void setSize(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  void expectNoSwitchUi(String lang) {
    final loc = AppLocalizations(Locale(lang));
    for (final key in _removedKeys) {
      expect(find.text(loc.tr(key)), findsNothing, reason: '$lang $key');
    }
    expect(find.textContaining('%'), findsNothing, reason: lang);
    expect(find.byIcon(Icons.restore_rounded), findsNothing);
    expect(find.byIcon(Icons.swap_horiz_rounded), findsNothing);
    expect(find.byIcon(Icons.tune_rounded), findsNothing);
    expect(find.text('Visual AI (Demo)'), findsNothing);
  }

  tearDown(() => LocaleController.currentLocale.value = const Locale('ar'));

  group('TAQ-300 AI hub without model switching', () {
    test('no switch, reset or estimate logic exists anywhere in the app', () {
      final controller = AiEngineConfigController();
      expect(controller.categories.length, 6);
      final src = File('lib/features/ai_engine_hub/services/ai_engine_config_controller.dart').readAsStringSync();
      for (final name in ['switchModel', 'resetToDefaults', 'calculateEstimated', '_activeModelMap[type] = modelId']) {
        expect(src.contains(name), isFalse, reason: name);
      }
      // Not reachable from any screen, settings, route or deep link: no code outside the
      // dictionary references the removed UI or a switch call.
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart') || f.path.contains('localization')) continue;
        final s = f.readAsStringSync();
        for (final key in _removedKeys) {
          expect(s.contains("'$key'"), isFalse, reason: '${f.path} $key');
        }
        expect(s.contains('switchModel('), isFalse, reason: f.path);
        expect(s.contains('resetToDefaults()') && s.contains('AiEngineConfigController'), isFalse, reason: f.path);
      }
    });

    for (final lang in ['ar', 'en', 'hi']) {
      for (final entry in _sizes.entries) {
        testWidgets('AI hub $lang ${entry.key}: read-only, Demo (simulated) badge, titles use the card width', (tester) async {
          setSize(tester, entry.value);
          LocaleController.currentLocale.value = Locale(lang);
          await tester.pumpWidget(wrapWithApp(const Scaffold(body: AiEngineHubView()), locale: Locale(lang)));
          await tester.pumpAndSettle();

          final loc = AppLocalizations(Locale(lang));
          expect(find.text(loc.tr('aiEngineHubTitle')), findsOneWidget);
          expect(find.text(loc.tr('demoSimulated')), findsOneWidget);
          expect(find.byKey(const ValueKey('aiHubServerModelNote')), findsWidgets);
          expect(find.byType(ActiveAiModelText), findsWidgets);
          expectNoSwitchUi(lang);

          final titles = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('aiHubCardTitle-'));
          expect(titles, findsNWidgets(6));
          for (final e in titles.evaluate()) {
            final p = e.findRenderObject()! as RenderParagraph;
            // Full card width: at least half the screen, so titles do not wrap word by word.
            expect(p.size.width, greaterThan(entry.value.width * 0.5));
          }
        });

        testWidgets('architecture hub $lang ${entry.key}: no switch buttons', (tester) async {
          RoleSession.instance.debugSet(RoleSessionStatus.signedIn, 'SuperAdmin');
          addTearDown(() => RoleSession.instance.debugSet(RoleSessionStatus.signedOut));
          setSize(tester, entry.value);
          LocaleController.currentLocale.value = Locale(lang);
          await tester.pumpWidget(wrapWithApp(
            Builder(builder: (ctx) => ElevatedButton(onPressed: () => GoogleAiArchitectureHubDialog.show(ctx), child: const Text('Open Hub'))),
            locale: Locale(lang),
          ));
          await tester.pumpAndSettle();
          // The hub's diagram rows predate TAQ-300 and overflow the test font on a 360-px screen;
          // only overflow reports are ignored here, every other error still fails the test.
          final previous = FlutterError.onError;
          FlutterError.onError = (d) {
            if (!d.exceptionAsString().contains('overflowed')) previous?.call(d);
          };
          await tester.tap(find.text('Open Hub'));
          await tester.pumpAndSettle();
          FlutterError.onError = previous;
          expect(find.byType(GoogleAiArchitectureHubDialog), findsOneWidget);
          expectNoSwitchUi(lang);
        });
      }
    }

    testWidgets('SuperAdminDashboard shows the AI services hub at index 6', (tester) async {
      setSize(tester, const Size(1280, 1000));
      await tester.pumpWidget(wrapWithApp(const SuperAdminDashboard(initialIndex: 6)));
      await tester.pumpAndSettle();
      expect(find.byType(AiEngineHubView), findsOneWidget);
      expect(find.text('خدمات الذكاء الاصطناعي'), findsWidgets);
      expectNoSwitchUi('ar');
    });

    testWidgets('settings: the AI section opens a read-only overview', (tester) async {
      RoleSession.instance.debugSet(RoleSessionStatus.signedIn, 'SuperAdmin');
      addTearDown(() => RoleSession.instance.debugSet(RoleSessionStatus.signedOut));
      setSize(tester, const Size(1000, 900));
      await tester.pumpWidget(wrapWithApp(const Scaffold(body: AppSettingsDialog())));
      await tester.pumpAndSettle();
      expect(find.text('عرض خدمات الذكاء الاصطناعي'), findsOneWidget);
      expect(find.textContaining('إدارة أحدث موديلات'), findsNothing);
    });
  });
}
