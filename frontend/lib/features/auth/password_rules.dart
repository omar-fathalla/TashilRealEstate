/// TAQ-501: the password rules for a new account. They match the Firebase password policy of the
/// dev and prod projects (at least 10 characters, a capital letter, a small letter and a number),
/// so the app explains them before the server refuses the password.
///
/// Only for sign-up. Sign-in never checks them: older accounts may have shorter passwords.
const int kMinPasswordLength = 10;

bool meetsPasswordRules(String password) =>
    password.length >= kMinPasswordLength &&
    password.contains(RegExp('[A-Z]')) &&
    password.contains(RegExp('[a-z]')) &&
    password.contains(RegExp('[0-9]'));
