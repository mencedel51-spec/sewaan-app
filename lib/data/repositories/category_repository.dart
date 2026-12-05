// SEWAAN — Repository: kategori & layanan (baca publik, tulis admin).
import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../models/category.dart';

class CategoryRepository {
  Future<Result<List<Category>>> mainCategories() async {
    try {
      final rows = await SewaanSupabase.client
          .from('categories')
          .select()
          .isFilter('parent_id', null)
          .eq('is_active', true)
          .isFilter('deleted_at', null)
          .order('sort_order');
      return Result.ok(
          (rows as List).map((e) => Category.fromJson(e as Map<String, dynamic>)).toList());
    } catch (e) {
      return Result.fail(e.toString());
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
          .order('sort_order');
      return Result.ok(
          (rows as List).map((e) => Category.fromJson(e as Map<String, dynamic>)).toList());
    } catch (e) {
      return Result.fail(e.toString());
    }
  }
}
