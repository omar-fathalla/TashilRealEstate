import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/features/auth/auth_error_messages.dart';

// TAQ-364: sign-in errors are translated sentences, never «[firebase_auth/...]» text.
FirebaseAuthException _auth(String code) =>
    FirebaseAuthException(code: code, message: 'The supplied auth credential is incorrect, malformed or has expired.');

void main() {
  const codes = [
    'invalid-credential',
    'wrong-password',
    'user-not-found',
    'network-request-failed',
    'too-many-requests',
    'user-disabled',
    'invalid-email',
    'email-already-in-use',
    'weak-password',
    'password-does-not-meet-requirements',
    'invalid-verification-code',
    'invalid-phone-number',
    'some-new-code',
  ];

  for (final lang in ['ar', 'en', 'hi']) {
    final loc = AppLocalizations(Locale(lang));

    test('$lang: every code gives a translated message without the raw Firebase text', () {
      for (final code in codes) {
        final message = authErrorMessage(loc, _auth(code));
        expect(message, isNot(contains('firebase_auth')), reason: code);
        expect(message, isNot(contains('[')), reason: code);
        expect(message, isNot(contains(code)), reason: code);
        expect(message, isNot(contains('credential is incorrect')), reason: code);
        expect(message, isNot(startsWith('authError')), reason: '$code: key not translated');
      }
    });

    test('$lang: a deleted account, an unknown email and a wrong password look the same', () {
      final messages = {for (final code in ['invalid-credential', 'wrong-password', 'user-not-found']) authErrorMessage(loc, _auth(code))};
      expect(messages, hasLength(1));
    });

    test('$lang: TAQ-501: a password policy refusal explains the rules, whichever way it is reported', () {
      final weak = loc.tr('authErrorWeakPassword');
      expect(weak, contains('10'));
      expect(loc.tr('passwordRulesHint'), contains('10'));
      expect(authErrorMessage(loc, _auth('weak-password')), weak);
      expect(authErrorMessage(loc, _auth('password-does-not-meet-requirements')), weak);
      expect(
        authErrorMessage(
          loc,
          FirebaseAuthException(
            code: 'internal-error',
            message: 'PASSWORD_DOES_NOT_MEET_REQUIREMENTS : Missing password requirements: [...]',
          ),
        ),
        weak,
      );
    });

    test('$lang: network, too many requests and disabled have their own messages; unknown is generic', () {
      final generic = authErrorMessage(loc, _auth('some-new-code'));
      expect(authErrorMessage(loc, StateError('boom at user@test.com')), generic);
      expect(authErrorMessage(loc, Exception('x')), generic);
      final specific = {
        for (final code in ['network-request-failed', 'too-many-requests', 'user-disabled', 'invalid-credential'])
          authErrorMessage(loc, _auth(code)),
      };
      expect(specific, hasLength(4));
      expect(specific, isNot(contains(generic)));
    });
  }

  test('the Arabic messages are Arabic', () {
    final loc = AppLocalizations(const Locale('ar'));
    for (final code in ['invalid-credential', 'network-request-failed', 'too-many-requests', 'user-disabled', 'x']) {
      expect(authErrorMessage(loc, _auth(code)), matches(RegExp(r'^[\u0600-\u06FF\s.،0-9]+$')), reason: code);
    }
  });

  test('login_screen never shows e.toString() or e.message', () {
    final source = File('lib/features/auth/login_screen.dart').readAsStringSync();
    expect(source, isNot(contains(r'${e.toString()}')));
    expect(source, isNot(contains(r'${e.message}')));
    expect(RegExp(r'authErrorMessage\(loc, e\)').allMatches(source).length, 6); // TAQ-375: the OTP send failure shows it too
  });
}
