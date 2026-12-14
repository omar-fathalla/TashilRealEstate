import 'dart:io';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/routing/app_router.dart';
import 'package:tashil_real_estate/core/routing/route_access.dart';
import 'package:tashil_real_estate/core/auth/role_session.dart';
import 'package:tashil_real_estate/features/account/account_deletion_screen.dart';
import 'package:tashil_real_estate/features/account/account_deletion_service.dart';
import 'package:tashil_real_estate/features/account/delete_account_dialog.dart';
import 'package:tashil_real_estate/features/account/delete_account_section.dart';
import 'package:tashil_real_estate/features/legal/legal_texts.dart';

/// TAQ-347: the delete-account dialog, the Settings section, the public page and the pieces
/// around them.
class FakeBackend implements AccountDeletionBackend {
  FakeBackend(
      {this.canDelete = true,
      this.method = DeleteAccountMethod.password,
      this.error});

  @override
  bool canDelete;
  @override
  DeleteAccountMethod method;
  Object? error;
  final calls = <String?>[];

  @override
  Future<void> deleteAccount({String? password}) async {
    calls.add(password);
    if (error != null) throw error!;
  }
}

const keys = [
  'deleteAccountTitle',
  'deleteAccountSectionDesc',
  'deleteAccountBtn',
  'deleteAccountWhatDeleted',
  'deleteAccountWhatKept',
  'deleteAccountReauthNote',
  'deleteAccountPassword',
  'deleteAccountProviderNote',
  'deleteAccountPhoneNote',
  'deleteAccountConfirmCheck',
  'deleteAccountConfirmBtn',
  'deleteAccountCancel',
  'deleteAccountWorking',
  'deleteAccountDone',
  'deleteAccountErrWrongPassword',
  'deleteAccountErrCancelled',
  'deleteAccountErrRecentLogin',
  'deleteAccountErrProtected',
  'deleteAccountErrOpenLeases',
  'deleteAccountErrMandates',
  'deleteAccountErrAgencyAdmin',
  'deleteAccountErrNetwork',
  'deleteAccountErrGoogleMismatch', // TAQ-526
  'deleteAccountErrGoogleUnavailable', // TAQ-526
  'deleteAccountErrGeneric',
  'deleteAccountPageTitle',
  'deleteAccountPageSignedOut',
  'deleteAccountPageSignIn',
  'deleteAccountPageBack',
];

Widget host(Widget child, {Locale locale = const Locale('en')}) {
  LocaleController.setLocale(locale);
  return MaterialApp(
    locale: locale,
    supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

void main() {
  tearDown(() => LocaleController.setLocale(const Locale('ar')));

  group('texts', () {
    test(
        'every key exists in Arabic, English and Hindi and is not left as the key',
        () {
      for (final lang in ['ar', 'en', 'hi']) {
        final loc = AppLocalizations(Locale(lang));
        for (final key in keys) {
          final value = loc.tr(key);
          expect(value.trim(), isNotEmpty, reason: '$lang $key');
          expect(value, isNot(key), reason: '$lang $key');
        }
      }
      expect(AppLocalizations(const Locale('ar')).tr('deleteAccountTitle'),
          'حذف الحساب');
    });

    test('the Arabic and Hindi text is not a copy of the English', () {
      for (final key in keys) {
        final en = AppLocalizations(const Locale('en')).tr(key);
        expect(AppLocalizations(const Locale('ar')).tr(key), isNot(en),
            reason: key);
        expect(AppLocalizations(const Locale('hi')).tr(key), isNot(en),
            reason: key);
      }
    });

    test(
        'the public page texts match docs/legal and carry the contact, the 7 years and the steps',
        () {
      String norm(String s) => s.replaceAll('\r\n', '\n').trim();
      expect(
          norm(accountDeletionEn),
          norm(
              File('../docs/legal/account_deletion_en.md').readAsStringSync()));
      expect(
          norm(accountDeletionAr),
          norm(
              File('../docs/legal/account_deletion_ar.md').readAsStringSync()));
      for (final text in [accountDeletionEn, accountDeletionAr]) {
        expect(text, contains('support@sw-point.com'));
        expect(text, contains('365'));
        expect(text, contains('Paymob'));
        expect(text, isNot(contains('[')));
      }
      expect(accountDeletionEn, contains('**Delete account**'));
      expect(accountDeletionEn, contains('7 years'));
      expect(accountDeletionAr, contains('**حذف الحساب**'));
      expect(accountDeletionAr, contains('7 سنوات'));
      expect(AccountDeletionScreen.textFor('ar'), accountDeletionAr);
      expect(AccountDeletionScreen.textFor('en'), accountDeletionEn);
      expect(AccountDeletionScreen.textFor('hi'), accountDeletionEn);
    });

    test('the privacy policy and terms describe the same deletion as the page',
        () {
      expect(legalPrivacyEn, contains('/delete-account'));
      expect(legalPrivacyEn, contains('we delete all of this at once'));
      expect(legalPrivacyEn,
          isNot(contains('up to 12 months after it is closed')));
      expect(legalPrivacyAr, contains('/delete-account'));
      expect(legalPrivacyAr, isNot(contains('بعد إغلاقه')));
      expect(legalTermsEn, contains('/delete-account'));
      expect(legalTermsAr, contains('/delete-account'));
    });
  });

  group('failureFor', () {
    FirebaseFunctionsException callable(String code, [String? reason]) =>
        FirebaseFunctionsException(
            code: code,
            message: 'server text',
            details: reason == null ? null : {'reason': reason});

    test('maps each server reason to its own failure', () {
      expect(
          failureFor(callable('failed-precondition', 'recent_login_required')),
          DeleteAccountFailure.recentLogin);
      expect(failureFor(callable('permission-denied', 'account_protected')),
          DeleteAccountFailure.protectedAccount);
      expect(failureFor(callable('failed-precondition', 'open_leases')),
          DeleteAccountFailure.openLeases);
      expect(failureFor(callable('failed-precondition', 'active_mandates')),
          DeleteAccountFailure.activeMandates);
      expect(failureFor(callable('failed-precondition', 'agency_admin')),
          DeleteAccountFailure.agencyAdmin);
      expect(failureFor(callable('unavailable')), DeleteAccountFailure.network);
      expect(failureFor(callable('internal')), DeleteAccountFailure.generic);
      expect(failureFor(StateError('x')), DeleteAccountFailure.generic);
    });

    test('maps re-authentication errors', () {
      expect(failureFor(FirebaseAuthException(code: 'wrong-password')),
          DeleteAccountFailure.wrongPassword);
      expect(failureFor(FirebaseAuthException(code: 'invalid-credential')),
          DeleteAccountFailure.wrongPassword);
      expect(failureFor(FirebaseAuthException(code: 'popup-closed-by-user')),
          DeleteAccountFailure.cancelled);
      expect(failureFor(FirebaseAuthException(code: 'network-request-failed')),
          DeleteAccountFailure.network);
      expect(failureFor(FirebaseAuthException(code: 'requires-recent-login')),
          DeleteAccountFailure.recentLogin);
      expect(
          failureFor(
              const DeleteAccountException(DeleteAccountFailure.openLeases)),
          DeleteAccountFailure.openLeases);
    });

    test('every failure has a message key that exists in every language', () {
      for (final failure in DeleteAccountFailure.values) {
        final key = deleteAccountFailureKey(failure);
        expect(keys, contains(key));
      }
    });
  });

  group('DeleteAccountDialog', () {
    Future<void> open(WidgetTester tester, FakeBackend backend,
        {Locale locale = const Locale('en')}) async {
      await tester.pumpWidget(host(
        Builder(
          builder: (context) => TextButton(
            key: const ValueKey('open'),
            onPressed: () async {
              final deleted = await DeleteAccountDialog.show(context, backend);
              resultSink = deleted;
            },
            child: const Text('open'),
          ),
        ),
        locale: locale,
      ));
      resultSink = null;
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('open')));
      await tester.pumpAndSettle();
    }

    bool confirmEnabled(WidgetTester tester) =>
        tester
            .widget<FilledButton>(
                find.byKey(const ValueKey('deleteAccountConfirm')))
            .onPressed !=
        null;

    testWidgets(
        'the delete button stays off until the password is typed and the box is ticked',
        (tester) async {
      final backend = FakeBackend();
      await open(tester, backend);
      expect(find.byKey(const ValueKey('deleteAccountDialog')), findsOneWidget);
      expect(confirmEnabled(tester), isFalse);
      await tester.tap(find.byKey(const ValueKey('deleteAccountConfirmCheck')));
      await tester.pump();
      expect(confirmEnabled(tester), isFalse,
          reason: 'a password is still needed');
      await tester.enterText(
          find.byKey(const ValueKey('deleteAccountPassword')), 'secret');
      await tester.pump();
      expect(confirmEnabled(tester), isTrue);
      expect(backend.calls, isEmpty);
    });

    testWidgets(
        'delete sends the password once, closes the dialog and reports success',
        (tester) async {
      final backend = FakeBackend();
      await open(tester, backend);
      await tester.enterText(
          find.byKey(const ValueKey('deleteAccountPassword')), 'secret');
      await tester.tap(find.byKey(const ValueKey('deleteAccountConfirmCheck')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('deleteAccountConfirm')));
      await tester.pumpAndSettle();
      expect(backend.calls, ['secret']);
      expect(find.byKey(const ValueKey('deleteAccountDialog')), findsNothing);
      expect(resultSink, isTrue);
    });

    testWidgets('cancel deletes nothing', (tester) async {
      final backend = FakeBackend();
      await open(tester, backend);
      await tester.tap(find.byKey(const ValueKey('deleteAccountCancel')));
      await tester.pumpAndSettle();
      expect(backend.calls, isEmpty);
      expect(resultSink, isFalse);
    });

    for (final failure in DeleteAccountFailure.values) {
      for (final lang in ['ar', 'en', 'hi']) {
        testWidgets(
            '[$lang] $failure keeps the dialog open and shows its own message',
            (tester) async {
          final backend = FakeBackend(error: DeleteAccountException(failure));
          await open(tester, backend, locale: Locale(lang));
          await tester.enterText(
              find.byKey(const ValueKey('deleteAccountPassword')), 'secret');
          await tester
              .tap(find.byKey(const ValueKey('deleteAccountConfirmCheck')));
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('deleteAccountConfirm')));
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('deleteAccountDialog')),
              findsOneWidget);
          final message = AppLocalizations(Locale(lang))
              .tr(deleteAccountFailureKey(failure));
          expect(find.text(message), findsOneWidget);
          expect(resultSink, isNull);
        });
      }
    }

    testWidgets('a Google user is asked to sign in again, with no password box',
        (tester) async {
      final backend = FakeBackend(method: DeleteAccountMethod.google);
      await open(tester, backend);
      expect(find.byKey(const ValueKey('deleteAccountPassword')), findsNothing);
      expect(
          find.text(AppLocalizations(const Locale('en'))
              .tr('deleteAccountProviderNote')),
          findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('deleteAccountConfirmCheck')));
      await tester.pump();
      expect(confirmEnabled(tester), isTrue);
      await tester.tap(find.byKey(const ValueKey('deleteAccountConfirm')));
      await tester.pumpAndSettle();
      expect(backend.calls, [null]);
    });

    testWidgets('a phone user is told to sign in again first', (tester) async {
      await open(tester, FakeBackend(method: DeleteAccountMethod.other));
      expect(
          find.text(AppLocalizations(const Locale('en'))
              .tr('deleteAccountPhoneNote')),
          findsOneWidget);
    });
  });

  group('DeleteAccountSection', () {
    testWidgets('shows nothing for a signed-out or anonymous visitor',
        (tester) async {
      await tester.pumpWidget(
          host(DeleteAccountSection(backend: FakeBackend(canDelete: false))));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('deleteAccountHidden')), findsOneWidget);
      expect(find.byKey(const ValueKey('deleteAccountSection')), findsNothing);
      expect(find.text('Delete account'), findsNothing);
    });

    testWidgets(
        'a signed-in user can open the dialog and onDeleted runs after a successful delete',
        (tester) async {
      final backend = FakeBackend(method: DeleteAccountMethod.google);
      var deleted = 0;
      await tester.pumpWidget(host(
          DeleteAccountSection(backend: backend, onDeleted: () => deleted++)));
      await tester.pumpAndSettle();
      expect(find.text('Delete account'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('deleteAccountOpen')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('deleteAccountConfirmCheck')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('deleteAccountConfirm')));
      await tester.pumpAndSettle();
      expect(backend.calls, hasLength(1));
      expect(deleted, 1);
      expect(find.text('Your account has been deleted.'), findsOneWidget);
    });

    testWidgets('a refused deletion does not run onDeleted', (tester) async {
      final backend = FakeBackend(
          method: DeleteAccountMethod.google,
          error: const DeleteAccountException(DeleteAccountFailure.openLeases));
      var deleted = 0;
      await tester.pumpWidget(host(
          DeleteAccountSection(backend: backend, onDeleted: () => deleted++)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('deleteAccountOpen')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('deleteAccountConfirmCheck')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('deleteAccountConfirm')));
      await tester.pumpAndSettle();
      expect(deleted, 0);
    });
  });

  group('public page', () {
    Future<void> openPage(WidgetTester tester, AccountDeletionBackend backend,
        Locale locale) async {
      tester.view.physicalSize = const Size(1280, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      LocaleController.setLocale(locale);
      final router = GoRouter(
        initialLocation: AccountDeletionScreen.route,
        routes: [
          GoRoute(path: '/', builder: (_, __) => const Text('home')),
          GoRoute(path: '/login', builder: (_, __) => const Text('login')),
          GoRoute(
              path: AccountDeletionScreen.route,
              builder: (_, __) => AccountDeletionScreen(backend: backend)),
        ],
      );
      await tester.pumpWidget(MaterialApp.router(
        routerConfig: router,
        locale: locale,
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
      ));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    for (final lang in ['ar', 'en', 'hi']) {
      testWidgets(
          '[$lang] a signed-out visitor reads the instructions and is offered sign-in',
          (tester) async {
        await openPage(tester, FakeBackend(canDelete: false), Locale(lang));
        final loc = AppLocalizations(Locale(lang));
        expect(find.text(loc.tr('deleteAccountPageTitle')), findsWidgets);
        expect(
            find.byKey(
                ValueKey('accountDeletionText-${lang == 'ar' ? 'ar' : 'en'}')),
            findsOneWidget);
        expect(
            find.byKey(const ValueKey('deleteAccountSignIn')), findsOneWidget);
        expect(
            find.byKey(const ValueKey('deleteAccountSection')), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a signed-in user gets the delete block under the instructions',
        (tester) async {
      await openPage(tester, FakeBackend(), const Locale('en'));
      await tester
          .ensureVisible(find.byKey(const ValueKey('deleteAccountSection')));
      expect(
          find.byKey(const ValueKey('deleteAccountSection')), findsOneWidget);
      expect(find.byKey(const ValueKey('deleteAccountSignIn')), findsNothing);
    });
  });

  group('routing', () {
    test('/delete-account is a public page, also at the plain address', () {
      expect(RouteAccess.table.containsKey('/delete-account'), isTrue);
      expect(RouteAccess.isProtected('/delete-account'), isFalse);
      expect(
          guardRedirect(
              Uri(path: '/delete-account'), RoleSessionStatus.signedOut, ''),
          isNull);
      expect(
          guardRedirect(Uri(path: '/delete-account'),
              RoleSessionStatus.signedIn, 'Owner'),
          isNull);
      expect(
          initialLocationFor(
              Uri.parse('https://tashilaqar.com/delete-account')),
          '/delete-account');
      expect(
          initialLocationFor(
              Uri.parse('https://tashilaqar.com/delete-account/')),
          '/delete-account');
    });
  });

  group('sign-in never recreates an account', () {
    test('signInWithEmailAndPassword has no create-user fallback', () {
      final source = File('lib/core/services/firebase_auth_service.dart')
          .readAsStringSync();
      final start =
          source.indexOf('Future<UserCredential?> signInWithEmailAndPassword');
      final end =
          source.indexOf('Future<UserCredential?> signUpWithEmailAndPassword');
      expect(start, greaterThan(0));
      expect(end, greaterThan(start));
      expect(source.substring(start, end),
          isNot(contains('createUserWithEmailAndPassword')));
      expect(source.substring(start, end), contains('rethrow'));
    });
  });
}

bool? resultSink;
