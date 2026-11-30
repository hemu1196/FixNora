class Validators {
  static String? email(String? v) =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v?.trim() ?? '')
      ? null
      : 'Enter a valid email';
  static String? mobile(String? v) => RegExp(r'^[6-9]\d{9}$').hasMatch(v ?? '')
      ? null
      : 'Enter a 10-digit Indian mobile number';
  static String? name(String? v) =>
      (v?.trim().length ?? 0) >= 2 && (v?.trim().length ?? 0) <= 100
      ? null
      : 'Enter 2–100 characters';
  static String? password(String? v) {
    final s = v ?? '';
    return s.length >= 10 &&
            s.length <= 128 &&
            RegExp('[a-z]').hasMatch(s) &&
            RegExp('[A-Z]').hasMatch(s) &&
            RegExp('[0-9]').hasMatch(s) &&
            RegExp(r'[^a-zA-Z0-9]').hasMatch(s)
        ? null
        : 'Use 10–128 characters with uppercase, lowercase, a number and a symbol';
  }
}
