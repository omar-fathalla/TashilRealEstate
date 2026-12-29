import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_button_group.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/routing/route_access.dart';
import 'package:tashil_real_estate/core/services/firebase_auth_service.dart';
import 'package:tashil_real_estate/core/services/firestore_service.dart';
import 'package:tashil_real_estate/features/auth/login_screen.dart';

/// TAQ-242: signing in to an account that has no role claim and no profile role never writes a
/// role (the mirrorSelfServiceRole trigger would turn it into a claim). A new account gets a
/// self-service role only from the person's explicit choice.

class _FakeUser implements User {
  @override
  String get uid => 'no-role-user';
  @override
  String? get email => 'visitor@example.test';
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
  int signUps = 0;
  @override
  Future<UserCredential?> signInWithEmail(String email, String password) async {
    signIns++;
    return _FakeCredential();
  }

  @override
  Future<UserCredential?> signUpWithEmail(String email, String password) async {
    signUps++;
    return _FakeCredential();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirestore implements FirestoreService {
  _FakeFirestore({this.profileRole});
  final String? profileRole;
  int roleReads = 0;
  final writtenRoles = <String>[];

  @override
  Future<String?> getUserRole(String uid) async {
    roleReads++;
    return profileRole;
  }

  @override
  Future<void> setUserRole({required String uid, required String email, required String role, String? fullName, String? photoUrl}) async {
    writtenRoles.add(role);
  }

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

  Future<void> pumpLogin(WidgetTester tester, _FakeAuth auth, _FakeFirestore store) async {
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(useMaterial3: true),
      home: LoginScreen(authService: auth, firestoreService: store),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    final f = find.text(text).last;
    await tester.ensureVisible(f);
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> acceptLegal(WidgetTester tester) async {
    final box = find.byKey(const ValueKey('signupLegalConsent'));
    await tester.ensureVisible(box);
    await tester.tap(box);
    await tester.pumpAndSettle();
  }

  // TAQ-501: a new account needs a password that meets the rules; sign-in never checks them.
  Future<void> fillAndSubmit(WidgetTester tester, {required IconData submitIcon, String? password}) async {
    password ??= submitIcon == Icons.person_add_rounded ? 'Not-a-real-passw0rd' : 'not-a-real-password';
    final fields = find.byType(TextField);
    final count = fields.evaluate().length;
    await tester.enterText(fields.at(count - 2), 'visitor@example.test');
    await tester.enterText(fields.at(count - 1), password);
    final submit = find.byIcon(submitIcon);
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  group('selfServiceRoleToAssign', () {
    test('nothing picked means no role, never a default Owner', () {
      expect(selfServiceRoleToAssign(null), isNull);
      expect(selfServiceRoleToAssign(''), isNull);
    });

    test('only an explicit self-service pick is written', () {
      expect(selfServiceRoleToAssign('Owner'), 'Owner');
      expect(selfServiceRoleToAssign('Tenant'), 'Tenant');
      expect(selfServiceRoleToAssign('Investor'), 'Investor');
      for (final elevated in ['AgencyAdmin', 'AgencyAgent', 'Admin', 'SuperAdmin']) {
        expect(selfServiceRoleToAssign(elevated), isNull, reason: elevated);
      }
    });

    test('a role-less user belongs on the public marketplace', () {
      expect(RouteAccess.homeFor(''), '/');
      expect(postLoginDestination(role: ''), '/');
      expect(postLoginDestination(role: '', redirect: '/owner'), '/');
      expect(postLoginDestination(role: '', hasDraft: true), '/');
      expect(RouteAccess.showListPropertyCta(signedIn: true, role: ''), isFalse);
    });
  });

  group('login screen', () {
    testWidgets('email sign-in shows no role picker; sign-up and Google show it with nothing pre-selected', (tester) async {
      await pumpLogin(tester, _FakeAuth(), _FakeFirestore());
      expect(find.byType(TashilConnectedButtonGroup<String>), findsNothing);

      await tapText(tester, loc.tr('dontHaveAccountSignUp'));
      final group = tester.widget<TashilConnectedButtonGroup<String>>(find.byType(TashilConnectedButtonGroup<String>));
      expect(group.selectedValue, isNull);

      await tapText(tester, loc.tr('alreadyHaveAccountSignIn'));
      expect(find.byType(TashilConnectedButtonGroup<String>), findsNothing);

      await tester.tap(find.byIcon(Icons.g_mobiledata_rounded));
      await tester.pumpAndSettle();
      expect(find.byType(TashilConnectedButtonGroup<String>), findsOneWidget);
      expect(find.text(loc.tr('roleChoiceNewAccountsHint')), findsOneWidget);
    });

    testWidgets('signing in to an account with no claim and no profile role writes no role', (tester) async {
      final auth = _FakeAuth();
      final store = _FakeFirestore();
      await pumpLogin(tester, auth, store);
      await fillAndSubmit(tester, submitIcon: Icons.login_rounded);
      await tester.pumpAndSettle();
      expect(auth.signIns, 1);
      expect(store.roleReads, 1, reason: 'the post-sign-in role check ran');
      expect(store.writtenRoles, isEmpty);
    });

    testWidgets('a role chip tapped on another tab is ignored by email sign-in', (tester) async {
      final auth = _FakeAuth();
      final store = _FakeFirestore();
      await pumpLogin(tester, auth, store);
      await tester.tap(find.byIcon(Icons.g_mobiledata_rounded));
      await tester.pumpAndSettle();
      await tapText(tester, loc.tr('roleOwner'));
      await tester.tap(find.byIcon(Icons.mail_outline_rounded));
      await tester.pumpAndSettle();
      await fillAndSubmit(tester, submitIcon: Icons.login_rounded);
      await tester.pumpAndSettle();
      expect(auth.signIns, 1);
      expect(store.roleReads, 1);
      expect(store.writtenRoles, isEmpty);
    });

    testWidgets('sign-up without a role choice is stopped before any account is created', (tester) async {
      final auth = _FakeAuth();
      final store = _FakeFirestore();
      await pumpLogin(tester, auth, store);
      await tapText(tester, loc.tr('dontHaveAccountSignUp'));
      await fillAndSubmit(tester, submitIcon: Icons.person_add_rounded);
      expect(find.text(loc.tr('selectRoleToSignUp')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(auth.signUps, 0);
      expect(store.writtenRoles, isEmpty);
    });

    testWidgets('sign-up with an explicit Tenant choice writes Tenant', (tester) async {
      final auth = _FakeAuth();
      final store = _FakeFirestore();
      await pumpLogin(tester, auth, store);
      await tapText(tester, loc.tr('dontHaveAccountSignUp'));
      await tapText(tester, loc.tr('roleTenant'));
      await acceptLegal(tester);
      await fillAndSubmit(tester, submitIcon: Icons.person_add_rounded);
      await tester.pumpAndSettle();
      expect(auth.signUps, 1);
      expect(store.writtenRoles, ['Tenant']);
    });

    testWidgets('TAQ-260: sign-up without accepting the terms creates no account', (tester) async {
      final auth = _FakeAuth();
      final store = _FakeFirestore();
      await pumpLogin(tester, auth, store);
      await tapText(tester, loc.tr('dontHaveAccountSignUp'));
      expect(find.byKey(const ValueKey('signupLegalConsent')), findsOneWidget);
      expect(find.text(loc.tr('footerTerms')), findsOneWidget);
      expect(find.text(loc.tr('footerPrivacy')), findsOneWidget);
      await tapText(tester, loc.tr('roleTenant'));
      await fillAndSubmit(tester, submitIcon: Icons.person_add_rounded);
      expect(find.text(loc.tr('legalConsentRequired')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(auth.signUps, 0);
      expect(store.writtenRoles, isEmpty);
    });

    testWidgets('TAQ-501: sign-up explains the password rules and refuses a password that breaks them', (tester) async {
      final auth = _FakeAuth();
      final store = _FakeFirestore();
      await pumpLogin(tester, auth, store);
      expect(find.text(loc.tr('passwordRulesHint')), findsNothing, reason: 'not shown at sign-in');
      await tapText(tester, loc.tr('dontHaveAccountSignUp'));
      expect(find.text(loc.tr('passwordRulesHint')), findsOneWidget);
      await tapText(tester, loc.tr('roleTenant'));
      await acceptLegal(tester);
      await fillAndSubmit(tester, submitIcon: Icons.person_add_rounded, password: 'not-a-real-password');
      expect(find.text(loc.tr('authErrorWeakPassword')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(auth.signUps, 0);
      expect(store.writtenRoles, isEmpty);
    });

    testWidgets('TAQ-501: an older account with a short password can still sign in', (tester) async {
      final auth = _FakeAuth();
      await pumpLogin(tester, auth, _FakeFirestore());
      await fillAndSubmit(tester, submitIcon: Icons.login_rounded, password: 'abc123');
      await tester.pumpAndSettle();
      expect(auth.signIns, 1);
    });

    testWidgets('TAQ-260: email sign-in needs no consent box', (tester) async {
      await pumpLogin(tester, _FakeAuth(), _FakeFirestore());
      expect(find.byKey(const ValueKey('signupLegalConsent')), findsNothing);
    });

    testWidgets('an account that already has a profile role is never rewritten', (tester) async {
      final auth = _FakeAuth();
      final store = _FakeFirestore(profileRole: 'Investor');
      await pumpLogin(tester, auth, store);
      await tapText(tester, loc.tr('dontHaveAccountSignUp'));
      await tapText(tester, loc.tr('roleOwner'));
      await acceptLegal(tester);
      await fillAndSubmit(tester, submitIcon: Icons.person_add_rounded);
      await tester.pumpAndSettle();
      expect(store.writtenRoles, isEmpty);
    });
  });
}
