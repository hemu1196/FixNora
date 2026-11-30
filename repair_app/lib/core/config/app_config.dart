class AppConfig {
  static const url = String.fromEnvironment('SUPABASE_URL');
  static const clientKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const callback = 'in.fixnora.demo://auth-callback';
  static bool get configured =>
      Uri.tryParse(url)?.scheme == 'https' &&
      url.endsWith('.supabase.co') &&
      clientKey.isNotEmpty;
}
