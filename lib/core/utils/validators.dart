/// Client-side UX input validators (complemented by database CHECK constraints).
class Validators {
  Validators._();

  static final RegExp _emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  static final RegExp _phoneRegex = RegExp(r'^[0-9+\-\s]{10,16}$');

  static String? validateEmail(String value) {
    final v = value.trim();
    if (v.isEmpty) return 'Please enter your email address.';
    if (!_emailRegex.hasMatch(v)) {
      return 'Please enter a valid email address (e.g. user@groundzero.sport).';
    }
    return null;
  }

  // The punctuation ranges match Supabase's "digits and symbols" policy.
  static final passwordRules = <String, bool Function(String)>{
    'At least 8 characters': (value) => value.runes.length >= 8,
    'One uppercase letter': RegExp(r'[A-Z]').hasMatch,
    'One lowercase letter': RegExp(r'[a-z]').hasMatch,
    'One number': RegExp(r'[0-9]').hasMatch,
    'One special character (e.g. ! or @)': RegExp(
      r'[\x21-\x2F\x3A-\x40\x5B-\x60\x7B-\x7E]',
    ).hasMatch,
  };

  static String? validateStrongPassword(String value) {
    if (value.isEmpty) return 'Please enter a password.';
    for (final rule in passwordRules.entries) {
      if (!rule.value(value)) return 'Password requirement: ${rule.key}.';
    }
    return null;
  }

  static String? validateLoginPassword(String value) {
    if (value.isEmpty) return 'Please enter your password.';
    if (value.length < 6) {
      return 'Password must be at least 6 characters long.';
    }
    return null;
  }

  static String? validateName(String value) {
    final v = value.trim();
    if (v.length < 2) {
      return 'Please enter your full name (at least 2 characters).';
    }
    return null;
  }

  static String? validatePhone(String value) {
    final v = value.trim();
    if (v.isEmpty) return 'Please enter your phone number.';
    if (!_phoneRegex.hasMatch(v)) {
      return 'Please enter a valid phone number (e.g. 03001234567).';
    }
    return null;
  }
}
