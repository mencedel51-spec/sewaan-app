// SEWAAN -- Pengaturan Tampilan: baca/simpan display_settings (migrasi 0016).
// Beranda membaca baris id = 1 dari cloud setiap kali Beranda dibuka; cache lokal
// (SharedPreferences) hanya untuk tampilan instan dan fallback offline.
// Tulis (save/upload) hanya boleh dilakukan admin -- ditegakkan RLS di cloud (policy display_settings_write_admin / banner_images_write_admin).
import 'dart:convert';
import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../models/display_settings.dart';

class DisplaySettingsRepository {
  static const cacheKey = 'display_settings_json';
  static const _bucket = 'banner_images';
  static const _bannerPath = 'banner/banner.jpg';

  // Baca cache lokal untuk tampilan instan (dipakai saat Beranda dibuka pertama kali dan sebelum fetchFresh() selesai.
  Future<DisplaySettings?> loadCached() async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(cacheKey);
    if (cached == null) return null;
    try {
      return DisplaySettings.fromJson(
        jsonDecode(cached) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  // Muat yang terbaru dari cloud (dipakai saat Beranda dibuka / refresh).
  // Bila gagal (offline / tabel belum ada di cloud), pakai cache / default.
  Future<DisplaySettings> fetchFresh() async {
    try {
      final row = await SewaanSupabase.client
          .from('display_settings')
          .select()
          .eq('id', 1)
          .maybeSingle();
      if (row == null) return DisplaySettings.defaults;
      final settings = DisplaySettings.fromJson(row);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(cacheKey, jsonEncode(settings.toJson()));
      return settings;
    } catch (_) {
      return (await loadCached()) ?? DisplaySettings.defaults;
    }
  }

  /// Simpan baris id = 1 ke cloud (upsert onConflict 'id'); juga perbarui cache lokal.
  Future<Result<void>> save(DisplaySettings settings) async {
    try {
      final user = SewaanSupabase.currentUser;
      final payload = <String, dynamic>{
        'id': 1,
        'banner_title': settings.bannerTitle,
        'banner_button_label': settings.bannerButtonLabel,
        'announcement': settings.announcement,
        'banner_image_url': settings.bannerImageUrl,
        'updated_at': DateTime.now().toIso8601String(),
        'updated_by': user?.id,
      };
      await SewaanSupabase.client
          .from('display_settings')
          .upsert(payload, onConflict: 'id');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(cacheKey, jsonEncode(settings.toJson()));
      return Result.ok(null);
    } on PostgrestException catch (e) {
      if (e.message.contains('permission denied')) {
        return Result.fail(
          'Izin simpan belum aktif di server. Jalankan migrasi '
          'terbaru, lalu coba lagi.',
        );
      }
      return Result.fail(
        'Gagal menyimpan. Periksa internet Anda, lalu coba lagi.',
      );
    } catch (_) {
      return Result.fail('Gagal menyimpan pengaturan tampilan.');
    }
  }

  /// Unggah gambar banner ke bucket banner_images (path tetap supaya file lama terganti, bukan menumpuk.
  // Mengembalikan URL publik dengan ?v=<waktu> agar gambar baru tidak tertutup cache lama.
  Future<Result<String>> uploadBannerImage(XFile picked) async {
    try {
      final file = File(picked.path);
      await SewaanSupabase.client.storage
          .from(_bucket)
          .upload(
            _bannerPath,
            file,
            fileOptions: const FileOptions(upsert: true),
          );
      final url = SewaanSupabase.client.storage
          .from(_bucket)
          .getPublicUrl(_bannerPath);
      final versioned = '$url?v=${DateTime.now().millisecondsSinceEpoch}';
      return Result.ok(versioned);
    } on StorageException catch (e) {
      return Result.fail(
        'Gagal mengunggah gambar banner. Periksa internet Anda, '
        'lalu coba lagi.',
      );
    } catch (_) {
      return Result.fail('Gagal mengunggah gambar banner.');
    }
  }
}
