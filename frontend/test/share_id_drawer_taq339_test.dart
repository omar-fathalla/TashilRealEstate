// TAQ-339: an empty or malformed share id shows the "listing not available" message over the
// marketplace. TAQ-331 follow-up: the drawer says "AI Engines" (no "& Models").
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tashil_real_estate/core/auth/role_session.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/routing/app_router.dart';
import 'package:tashil_real_estate/core/routing/route_access.dart';
import 'package:tashil_real_estate/features/public_marketplace/models/property_item.dart';
import 'package:tashil_real_estate/features/public_marketplace/repositories/property_repository.dart';
import 'package:tashil_real_estate/features/public_marketplace/widgets/property_link_opener.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TAQ-339 share id', () {
    test('bad, empty and valid ids', () {
      for (final bad in ['/property/', '/property', '/property/%3Cscript%3E', '/property/a%20b', '/property/a/b',
          '/property/%E0%A4', '/property/${'x' * 129}']) {
        expect(initialLocationFor(Uri.parse('https://tashil.estate$bad')), unavailableListingRoute, reason: bad);
      }
      expect(initialLocationFor(Uri.parse('https://tashil.estate/property/prop-vy7Lttt3vuaLG32Nc2Wm')),
          '/property/prop-vy7Lttt3vuaLG32Nc2Wm');
      expect(initialLocationFor(Uri.parse('https://tashil.estate/listing/x')), '/');
      expect(initialLocationFor(Uri.parse('https://tashil.estate/')), '/');
    });

    test('the "not available" route is public', () {
      expect(RouteAccess.table.containsKey(unavailableListingRoute), isTrue);
      expect(RouteAccess.table[unavailableListingRoute], isNull);
      final router = buildAppRouter(session: RoleSession());
      expect(router.configuration.routes.whereType<GoRoute>().map((r) => r.path), contains(unavailableListingRoute));
    });

    for (final location in ['/property', '/property/%3Cbad%3E']) {
      testWidgets('router: $location reaches the link opener', (tester) async {
        final session = RoleSession();
        addTearDown(session.dispose);
        final router = buildAppRouter(
          session: session,
          initialLocation: location,
          screenOverride: (route) => Text('screen:$route', textDirection: TextDirection.ltr),
        );
        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pump();
        expect(find.textContaining('screen:/property'), findsOneWidget);
      });
    }

    for (final lang in ['ar', 'en', 'hi']) {
      testWidgets('$lang: an empty id shows the translated "not available" message over the marketplace',
          (tester) async {
        final cloud = StreamController<List<PropertyItem>>();
        addTearDown(cloud.close);
        LocaleController.setLocale(Locale(lang));
        addTearDown(() => LocaleController.setLocale(const Locale('ar')));
        final opened = <String>[];
        await tester.pumpWidget(MaterialApp(
          locale: Locale(lang),
          supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: PropertyLinkOpener(
              propertyId: '',
              repository: PropertyRepository.forTesting(cloud.stream),
              openDetails: (context, p) async => opened.add(p.id),
              child: const Text('marketplace'),
            ),
          ),
        ));
        cloud.add(PropertyItem.sampleProperties.take(2).toList());
        await tester.pump();
        await tester.pump();
        expect(opened, isEmpty);
        expect(find.byKey(const Key('listing-link-unavailable')), findsOneWidget);
        expect(find.text(AppLocalizations(Locale(lang)).tr('listingLinkUnavailable')), findsOneWidget);
        expect(find.text('marketplace'), findsOneWidget);
      });
    }
  });

  group('TAQ-331 drawer label', () {
    test('EN "AI Engines", HI "एआई इंजन", AR unchanged', () {
      expect(AppLocalizations(const Locale('en')).tr('aiEngineHubNavTitle'), 'AI Engines');
      expect(AppLocalizations(const Locale('hi')).tr('aiEngineHubNavTitle'), 'एआई इंजन');
      expect(AppLocalizations(const Locale('ar')).tr('aiEngineHubNavTitle'), 'محركات الذكاء الاصطناعي');
    });

    test('no app file still says the engines label with "& Models"', () {
      const stale = ['AI Engines & Models', 'AI Engines &amp; Models', 'एआई इंजन और मॉडल', 'switchAiModelsBtn'];
      final hits = <String>[];
      for (final root in ['lib', 'assets', 'web']) {
        final dir = Directory(root);
        if (!dir.existsSync()) continue;
        for (final f in dir.listSync(recursive: true).whereType<File>()) {
          if (!RegExp(r'\.(dart|arb|json|js|html)$').hasMatch(f.path)) continue;
          final text = f.readAsStringSync();
          for (final s in stale) {
            if (text.contains(s)) hits.add('${f.path}: $s');
          }
        }
      }
      expect(hits, isEmpty);
    });
  });
}
