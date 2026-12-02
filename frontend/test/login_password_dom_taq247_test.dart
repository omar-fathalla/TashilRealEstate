// TAQ-247: on the web, hidden autofill copies of the login fields (including
// the password, as type=text) stayed in the DOM after sign-in. The engine
// keeps them until the autofill context is finished. These tests check the
// framework side: one AutofillGroup with real hints, and the autofill context
// finished on sign-in and when the login screen goes away. No real
// credentials are used; values are never read back.
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/services/firebase_auth_service.dart';
import 'package:tashil_real_estate/core/services/firestore_service.dart';
import 'package:tashil_real_estate/features/auth/login_screen.dart';

class _FakeUser implements User {
  @override
  String get uid => 'taq247-user';
  @override
  String? get email => 'owner@example.test';
  @override
  String? get displayName => null;
  @override
  String? get photoURL => null;
  @override
  List<UserInfo> get providerData => const [];
  @override
  Future<IdTokenResult> getIdTokenResult([bool forceRefresh = false]) async => throw StateError('no token in tests');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCredential implements UserCredential {
  @override
  final User user = _FakeUser();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuth implements FirebaseAuthService {
  int signIns = 0;
  @override
  Future<UserCredential?> signInWithEmail(String email, String password) async {
    signIns++;
    return _FakeCredential();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirestore implements FirestoreService {
  @override
  Future<String?> getUserRole(String uid) async => 'Owner';
  @override
  Future<void> setUserRole({required String uid, required String email, required String role, String? fullName, String? photoUrl}) async {}
  @override
  Future<void> updateUserPhoto({required String uid, required String photoUrl}) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final loc = AppLocalizations(const Locale('en'));
  setUp(() => LocaleController.setLanguage('en'));
  tearDown(() => LocaleController.setLanguage('ar'));

  List<String> textInputCalls(WidgetTester tester) =>
      tester.testTextInput.log.map((call) => call.method).toList();

  Future<GoRouter> pumpLogin(WidgetTester tester, {_FakeAuth? auth}) async {
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final router = GoRouter(initialLocation: '/login', routes: [
      GoRoute(
        path: '/login',
        builder: (_, __) => LoginScreen(authService: auth ?? _FakeAuth(), firestoreService: _FakeFirestore()),
      ),
      for (final path in ['/', '/owner', '/fast-onboarding'])
        GoRoute(path: path, builder: (_, __) => Scaffold(body: Text('landed:$path'))),
    ]);
    await tester.pumpWidget(MaterialApp.router(
      locale: const Locale('en'),
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(useMaterial3: true),
      routerConfig: router,
    ));
    await tester.pumpAndSettle();
    return router;
  }

  Finder field(String key) => find.byKey(ValueKey(key));
  TextField textField(WidgetTester tester, String key) => tester.widget<TextField>(field(key));

  testWidgets('email and password share one AutofillGroup with real hints', (tester) async {
    await pumpLogin(tester);
    final email = textField(tester, 'loginEmailField');
    final password = textField(tester, 'loginPasswordField');
    expect(email.autofillHints, contains(AutofillHints.email));
    expect(password.obscureText, isTrue);
    expect(password.autofillHints, [AutofillHints.password]);

    final emailGroup = find.ancestor(of: field('loginEmailField'), matching: find.byType(AutofillGroup));
    final passwordGroup = find.ancestor(of: field('loginPasswordField'), matching: find.byType(AutofillGroup));
    expect(emailGroup, findsOneWidget);
    expect(tester.element(emailGroup), same(tester.element(passwordGroup)));

    final toSignUp = find.text(loc.tr('dontHaveAccountSignUp')).last;
    await tester.ensureVisible(toSignUp);
    await tester.tap(toSignUp);
    await tester.pumpAndSettle();
    expect(textField(tester, 'loginPasswordField').autofillHints, [AutofillHints.newPassword]);
  });

  testWidgets('email sign-in finishes the autofill context before leaving the login screen', (tester) async {
    final auth = _FakeAuth();
    await pumpLogin(tester, auth: auth);
    await tester.enterText(field('loginEmailField'), 'owner@example.test');
    await tester.enterText(field('loginPasswordField'), 'not-a-real-password');
    tester.testTextInput.log.clear();

    final submit = find.byIcon(Icons.login_rounded);
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(auth.signIns, 1);
    expect(find.byType(LoginScreen), findsNothing, reason: 'the user left the login screen');
    expect(textInputCalls(tester), contains('TextInput.finishAutofillContext'));
  });

  testWidgets('leaving the login screen without signing in also finishes the autofill context', (tester) async {
    final router = await pumpLogin(tester);
    await tester.enterText(field('loginEmailField'), 'owner@example.test');
    await tester.enterText(field('loginPasswordField'), 'not-a-real-password');
    tester.testTextInput.log.clear();

    router.go('/');
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsNothing);
    expect(textInputCalls(tester), contains('TextInput.finishAutofillContext'));
  });
}
