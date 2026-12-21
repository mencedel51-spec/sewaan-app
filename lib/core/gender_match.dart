// SEWAAN — Pencocokan gender Urut/Pijit OTOMATIS (perintah Riki
// 21 Des 2026: "biar sistem sewaan saja yang mencocokan otomatis
// mitra dan pelanggan sesuai gender, jadi hilangkan saja fitur
// itu"). Mitra tidak lagi memilih menerima gender apa; sistem
// hanya mempertemukan mitra dan pelanggan berjenis kelamin sama.
import 'result.dart';
import 'supabase_client.dart';

/// Label gender mitra untuk kartu penawaran Urut/Pijit.
String? partnerGenderLabel(String? partnerGender) => switch (partnerGender) {
  'male' => 'Mitra laki-laki',
  'female' => 'Mitra perempuan',
  _ => null,
};

/// Cocok otomatis? Jenis kelamin mitra harus sama dengan
/// pelanggan; bila salah satu belum diisi, TIDAK cocok (mitra
/// tidak tampil / server menolak) supaya tidak ada tebakan.
bool genderMatches({
  required String? customerGender,
  required String? partnerGender,
}) {
  return customerGender != null &&
      partnerGender != null &&
      customerGender == partnerGender;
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
