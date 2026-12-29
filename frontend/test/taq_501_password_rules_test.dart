import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/features/auth/password_rules.dart';

/// TAQ-501: the sign-up rules match the Firebase password policy (10+, upper, lower, number).
void main() {
  test('accepts a password that meets every rule', () {
    expect(meetsPasswordRules('Abcdefgh12'), isTrue);
    expect(meetsPasswordRules('Abc defgh!12'), isTrue);
  });

  test('refuses a password that breaks one rule', () {
    const broken = {
      'Abcdefg12': '9 characters',
      'abcdefgh12': 'no capital letter',
      'ABCDEFGH12': 'no small letter',
      'Abcdefghij': 'no number',
      'كلمةمرور12345': 'Arabic letters are neither capital nor small',
      '': 'empty',
    };
    broken.forEach((password, why) => expect(meetsPasswordRules(password), isFalse, reason: why));
  });
}
