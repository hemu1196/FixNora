import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SecureSessionStorage extends LocalStorage {
  const SecureSessionStorage(this.project);
  final String project;
  static const storage = FlutterSecureStorage();
  String get key => 'fixnora.supabase.$project.session';
  @override
  Future<void> initialize() async {}
  @override
  Future<String?> accessToken() => storage.read(key: key);
  @override
  Future<bool> hasAccessToken() async => await storage.containsKey(key: key);
  @override
  Future<void> persistSession(String value) =>
      storage.write(key: key, value: value);
  @override
  Future<void> removePersistedSession() => storage.delete(key: key);
}
