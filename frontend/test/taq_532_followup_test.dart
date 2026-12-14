import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/services/firebase_auth_service.dart';
import 'package:tashil_real_estate/core/services/native_google_sign_in.dart';
import 'package:tashil_real_estate/core/services/signout_listeners.dart';
import 'package:tashil_real_estate/features/public_marketplace/models/property_item.dart';
import 'package:tashil_real_estate/features/public_marketplace/repositories/property_repository.dart';

/// TAQ-532: follow-up to the pre-merge review of TAQ-526/528 (sign-out window, marketplace refill,
/// role streams that only work signed in).
class _SlowGoogleSource implements GoogleTokenSource {
  final Completer<void> signOutDone = Completer<void>();
  int signOutCalls = 0;

  @override
  Future<GoogleTokens?> fetch() async => null;

  @override
  Future<void> signOut() {
    signOutCalls++;
    return signOutDone.future;
  }
}

String _read(String path) => File(path).readAsStringSync();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final sample = PropertyItem.sampleProperties.first;
  final originalWait = PropertyRepository.maxWindowWait;
  final originalProbe = SignOutListeners.isSignedIn;

  tearDown(() {
    SignOutListeners.endSignOut();
    SignOutListeners.isSignedIn = originalProbe;
    PropertyRepository.maxWindowWait = originalWait;
    FirebaseAuthService.authSignOutOverride = null;
    FirebaseAuthService.nativeGoogleSupported = NativeGoogleSignIn.isSupported;
    FirebaseAuthService().nativeGoogleSignIn = const NativeGoogleSignIn();
  });

  group('sign-out window end signal', () {
    test('windowEnded is complete when no sign-out is running', () async {
      await SignOutListeners.windowEnded.timeout(const Duration(seconds: 1));
    });

    test('windowEnded completes when endSignOut runs, for every waiter', () async {
      await SignOutListeners.cancelAll();
      var a = false;
      var b = false;
      unawaited(SignOutListeners.windowEnded.then((_) => a = true));
      unawaited(SignOutListeners.windowEnded.then((_) => b = true));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(a || b, isFalse);
      SignOutListeners.endSignOut();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(a && b, isTrue);
    });
  });

  group('MEDIUM 1: a slow Google sign-out cannot empty the marketplace', () {
    test(
        'signOut does not wait for the Google sign-out (up to 3 s) and the marketplace refills at once',
        () async {
      final google = _SlowGoogleSource();
      FirebaseAuthService().nativeGoogleSignIn = NativeGoogleSignIn(source: google);
      FirebaseAuthService.nativeGoogleSupported = () => true;

      final controllers = <StreamController<List<PropertyItem>>>[];
      Stream<List<PropertyItem>> source() {
        final c = StreamController<List<PropertyItem>>();
        controllers.add(c);
        return SignOutListeners.guard(c.stream);
      }

      final auth = StreamController<String?>();
      addTearDown(() {
        unawaited(auth.close());
        for (final c in controllers) {
          unawaited(c.close());
        }
      });
      final repo = PropertyRepository.forTesting(source(), source: source, userIds: () => auth.stream);
      addTearDown(repo.dispose);
      auth.add('google-user');
      controllers.first.add([sample]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(repo.isLoaded.value, isTrue);

      // FirebaseAuth.signOut clears the user, the auth change lands inside the sign-out window.
      FirebaseAuthService.authSignOutOverride = () async => auth.add(null);
      final stopwatch = Stopwatch()..start();
      await FirebaseAuthService().signOut();
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 1)));
      expect(SignOutListeners.signingOut, isFalse);
      expect(google.signOutCalls, 1);
      expect(google.signOutDone.isCompleted, isFalse, reason: 'the Google sign-out is still running');

      await Future<void>.delayed(const Duration(milliseconds: 400));
      controllers.last.add([sample]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(repo.isLoaded.value, isTrue);
      expect(repo.getPropertyById(sample.id), isNotNull);
      google.signOutDone.complete();
    });

    test('a sign-out window that lasts 3 s: the marketplace re-subscribes when it ends, not before', () async {
      final controllers = <StreamController<List<PropertyItem>>>[];
      Stream<List<PropertyItem>> source() {
        final c = StreamController<List<PropertyItem>>();
        controllers.add(c);
        return SignOutListeners.guard(c.stream);
      }

      final auth = StreamController<String?>();
      addTearDown(() {
        unawaited(auth.close());
        for (final c in controllers) {
          unawaited(c.close());
        }
      });
      final repo = PropertyRepository.forTesting(source(), source: source, userIds: () => auth.stream);
      addTearDown(repo.dispose);
      auth.add('google-user');
      controllers.first.add([sample]);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      await SignOutListeners.cancelAll();
      auth.add(null);
      // Longer than the old fixed retry budget (3 x 400 ms = 2.4 s).
      await Future<void>.delayed(const Duration(milliseconds: 3000));
      expect(repo.isLoaded.value, isFalse, reason: 'still waiting for the window, no early "loaded"');
      SignOutListeners.endSignOut();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      controllers.last.add([sample]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(repo.isLoaded.value, isTrue);
      expect(repo.getPropertyById(sample.id), isNotNull);
      expect(controllers.length, lessThanOrEqualTo(4), reason: 'no tight re-listen loop');
    });

    test('a window that never ends: shown as loaded after the bounded wait, no listen loop', () async {
      PropertyRepository.maxWindowWait = const Duration(milliseconds: 200);
      var calls = 0;
      Stream<List<PropertyItem>> source() {
        calls++;
        return const Stream.empty();
      }

      await SignOutListeners.cancelAll();
      final repo = PropertyRepository.forTesting(source(), source: source);
      addTearDown(repo.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(repo.isLoaded.value, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(repo.isLoaded.value, isTrue);
      expect(calls, 1);
      // The window ends late: one re-subscribe, which then simply ends outside a sign-out.
      SignOutListeners.endSignOut();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(calls, 2);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(calls, 2);
    });

    test('the code no longer awaits the Google sign-out inside the sign-out window', () {
      final auth = _read('lib/core/services/firebase_auth_service.dart');
      expect(auth, isNot(contains('await nativeGoogleSignIn.signOutQuietly()')));
      expect(auth, contains('unawaited(nativeGoogleSignIn.signOutQuietly()'));
    });
  });

  group('Low (c): role streams that only work signed in opt in to requiresSignIn', () {
    test('every user or role scoped stream opts in; the marketplace feed never does', () {
      const roleFiles = <String>[
        'lib/core/services/firestore_service.dart',
        'lib/features/admin/admin_data_source.dart',
        'lib/features/admin/admin_operations_firebase.dart',
        'lib/features/agency_mandates/services/mandate_service.dart',
        'lib/features/agency_workspace/services/agency_properties_feed.dart',
        'lib/features/favorites/favorites_controller.dart',
        'lib/features/maintenance/services/maintenance_service.dart',
        'lib/features/owner_portal/services/owner_portfolio_service.dart',
        'lib/features/portfolio/services/portfolio_data_service.dart',
        'lib/features/requests/services/requests_service.dart',
        'lib/features/tenant_portal/services/tenant_lease_service.dart',
      ];
      var guarded = 0;
      var optedIn = 0;
      for (final f in roleFiles) {
        final text = _read(f);
        optedIn += 'untilSignOut(requiresSignIn: true)'.allMatches(text).length;
        guarded += '.untilSignOut(' .allMatches(text).length;
      }
      // Only the public marketplace feed stays on the plain guard.
      expect(guarded - optedIn, 1);
      final fs = _read('lib/core/services/firestore_service.dart');
      final start = fs.indexOf('watchMarketplaceProperties()');
      final feed = fs.substring(start, fs.indexOf('}', fs.indexOf('.map(', start)));
      expect(feed, contains('.untilSignOut()'));
      expect(feed, isNot(contains('requiresSignIn')));
    });

    test('a role stream listened to while nobody is signed in ends at once', () async {
      SignOutListeners.isSignedIn = () => false;
      var listened = false;
      final source = StreamController<int>(onListen: () => listened = true);
      addTearDown(() => unawaited(source.close()));
      final done = Completer<void>();
      SignOutListeners.guard(source.stream, requiresSignIn: true).listen((_) {}, onDone: done.complete);
      await done.future.timeout(const Duration(seconds: 2));
      expect(listened, isFalse);
    });
  });

  group('Low (d): doc comments', () {
    test('the googleUnavailableCode and isSupported doc comments sit on their own members', () {
      final src = _read('lib/core/services/native_google_sign_in.dart');
      final code = src.indexOf("static const String googleUnavailableCode");
      final supported = src.indexOf('static bool isSupported(');
      expect(src.substring(code - 120, code), contains('cannot show the Google picker'));
      expect(src.substring(supported - 220, supported), contains('Android only.'));
      expect(src.substring(code - 120, code), isNot(contains('Android only.')));
    });
  });
}
