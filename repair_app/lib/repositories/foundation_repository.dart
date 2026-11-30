import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/profile.dart';

class FoundationRepository {
  FoundationRepository(this.client);
  final SupabaseClient client;
  Future<Profile> profile() async => Profile(
    await client
        .from('profiles')
        .select()
        .eq('id', client.auth.currentUser!.id)
        .single(),
  );
  Future<List<Map<String, dynamic>>> rows(String table) async {
    try {
      return await client
          .from(table)
          .select()
          .order('created_at', ascending: false)
          .limit(200);
    } on PostgrestException {
      // Keep the signed-in dashboard usable while optional Phase 02 tables
      // are being rolled out to the hosted project.
      return const <Map<String, dynamic>>[];
    }
  }
  Future<void> call(String name, Map<String, dynamic> params) async {
    await client.rpc(name, params: params);
  }
}
