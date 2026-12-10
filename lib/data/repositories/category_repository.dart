// SEWAAN — Repository: kategori & layanan (baca publik, tulis admin).
import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../models/category.dart';

class CategoryRepository {
  // PostgREST Dart: order() defaults to ascending: false (DESC), so
  // sort_order must be ordered ASC explicitly for Beranda (1, 2, 3, ...).
  Future<Result<List<Category>>> mainCategories() async {
    try {
      final rows = await SewaanSupabase.client
          .from('categories')
          .select()
          .isFilter('parent_id', null)
          .eq('is_active', true)
          .isFilter('deleted_at', null)
          .order('sort_order', ascending: true);
      return Result.ok(
          (rows as List).map((e) => Category.fromJson(e as Map<String, dynamic>)).toList());
    } catch (e) {
      return Result.fail(e.toString());
    }
  }

  /// One category by its URL slug (used by the Phase 5 service list).
  Future<Result<Category>> bySlug(String slug) async {
    try {
      final row = await SewaanSupabase.client
          .from('categories')
          .select()
          .eq('slug', slug)
          .eq('is_active', true)
          .isFilter('deleted_at', null)
          .maybeSingle();
      if (row == null) return const Fail('Kategori tidak ditemukan.');
      return Ok(Category.fromJson(row));
    } on Exception catch (e) {
      return Fail('Tidak bisa memuat kategori: $e');
    }
  }

  Future<Result<List<Category>>> subCategories(String parentId) async {
    try {
      final rows = await SewaanSupabase.client
          .from('categories')
          .select()
          .eq('parent_id', parentId)
          .eq('is_active', true)
          .isFilter('deleted_at', null)
          .order('sort_order', ascending: true);
      return Result.ok(
          (rows as List).map((e) => Category.fromJson(e as Map<String, dynamic>)).toList());
    } catch (e) {
      return Result.fail(e.toString());
    }
  }
}
