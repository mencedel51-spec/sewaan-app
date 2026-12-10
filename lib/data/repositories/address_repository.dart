import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../models/saved_address.dart';

/// Reads and writes the customer's own rows in `public.addresses`.
///
/// Every query is scoped to one `user_id`. The table's RLS policy
/// (migration 0002) additionally only allows the owner (and an admin
/// reading a complaint) to touch these rows, so another customer's
/// addresses can never leak into this list.
class AddressRepository {
  AddressRepository({SupabaseClient? client})
      : _client = client ?? SewaanSupabase.client;

  final SupabaseClient _client;

  Future<Result<List<SavedAddress>>> listForUser(String userId) async {
    try {
      final rows = await _client
          .from('addresses')
          .select()
          .eq('user_id', userId)
          .order('is_default', ascending: false)
          .order('created_at', ascending: false);
      final addresses = (rows as List)
          .map(
            (row) => SavedAddress.fromJson(
              Map<String, dynamic>.from(row as Map),
            ),
          )
          .toList();
      return Result.ok(addressesVisibleTo(addresses, userId));
    } catch (e) {
      return Result.fail('Gagal memuat alamat tersimpan: $e');
    }
  }

  Future<Result<SavedAddress>> create(SavedAddress address) async {
    try {
      final row = await _client
          .from('addresses')
          .insert(address.toInsertJson())
          .select()
          .single();
      return Result.ok(
        SavedAddress.fromJson(Map<String, dynamic>.from(row as Map)),
      );
    } catch (e) {
      return Result.fail('Gagal menyimpan alamat: $e');
    }
  }

  Future<Result<SavedAddress>> update(SavedAddress address) async {
    try {
      final row = await _client
          .from('addresses')
          .update(address.toUpdateJson())
          .eq('id', address.id)
          .eq('user_id', address.userId)
          .select()
          .single();
      return Result.ok(
        SavedAddress.fromJson(Map<String, dynamic>.from(row as Map)),
      );
    } catch (e) {
      return Result.fail('Gagal mengubah alamat: $e');
    }
  }

  Future<Result<bool>> delete(String id, String userId) async {
    try {
      await _client
          .from('addresses')
          .delete()
          .eq('id', id)
          .eq('user_id', userId);
      return Result.ok(true);
    } catch (e) {
      return Result.fail('Gagal menghapus alamat: $e');
    }
  }

  Future<Result<SavedAddress>> setDefault(String id, String userId) async {
    try {
      await _client
          .from('addresses')
          .update(<String, dynamic>{'is_default': false})
          .eq('user_id', userId)
          .eq('is_default', true);
      final row = await _client
          .from('addresses')
          .update(<String, dynamic>{'is_default': true})
          .eq('id', id)
          .eq('user_id', userId)
          .select()
          .single();
      return Result.ok(
        SavedAddress.fromJson(Map<String, dynamic>.from(row as Map)),
      );
    } catch (e) {
      return Result.fail('Gagal menjadikan alamat utama: $e');
    }
  }
}
