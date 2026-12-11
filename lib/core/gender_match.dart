// SEWAAN — Pencocokan gender Urut/Pijit (0044, perintah Riki
// 12 Des 2026 02:01 WIB). Umum untuk layanan sensitif lain nanti.
import 'result.dart';
import 'supabase_client.dart';

/// Label pilihan mitra (null = Semua, tanpa label khusus).
String? acceptedGenderLabel(String? accepted) => switch (accepted) {
  'male' => 'Khusus pelanggan laki-laki',
  'female' => 'Khusus pelanggan perempuan',
  _ => null,
};

/// Cocok? (murni, teruji)
bool genderMatches({
  required String? customerGender,
  required String? accepted,
}) {
  if (accepted == null || accepted == 'all') return true;
  return customerGender != null && customerGender == accepted;
}

class GenderRepository {
  final _client = SewaanSupabase.client;

  Future<Result<String?>> myGender() async {
    final uid = SewaanSupabase.userId;
    if (uid == null) return Result.ok(null);
    try {
      final row = await _client
          .from('users')
          .select('gender')
          .eq('id', uid)
          .maybeSingle();
      return Result.ok(row?['gender'] as String?);
    } catch (e) {
      return Result.fail('Jenis kelamin belum bisa dimuat: $e');
    }
  }

  Future<Result<void>> saveMyGender(String gender) async {
    final uid = SewaanSupabase.userId;
    if (uid == null) return Result.fail('Silakan login dulu.');
    try {
      await _client.from('users').update({'gender': gender}).eq('id', uid);
      return Result.ok(null);
    } catch (e) {
      return Result.fail('Jenis kelamin gagal disimpan: $e');
    }
  }
}
