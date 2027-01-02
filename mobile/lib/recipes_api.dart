import 'package:http/http.dart' as http;

import 'api_service.dart';
import 'config.dart';

/// Tarif uç noktaları (#2) ve öneriler (#11, #12).
class RecipesApi {
  static const _timeout = Duration(seconds: 10);

  static Future<dynamic> _get(String path) async {
    final token = await ApiService.readToken();
    final r = await http.get(
      Uri.parse('$apiBaseUrl$path'),
      headers: {if (token != null) 'Authorization': 'Bearer $token'},
    ).timeout(_timeout);
    final data = decodeBody(r);
    if (r.statusCode >= 200 && r.statusCode < 300) return data;
    final detail = data is Map ? data['detail'] : null;
    throw ApiException(detail is String ? detail : 'Bir hata oluştu (hata ${r.statusCode}).');
  }

  /// {items: [{id, title, image, category, course, missing?}], page, total, has_more}
  /// course: 'soup' gibi tür (U19). ownedOnly: sadece dolaptakilerle yapılabilenler.
  static Future<Map<String, dynamic>> list({
    String q = '',
    int page = 1,
    int limit = 20,
    String? course,
    bool ownedOnly = false,
  }) async {
    final query = Uri(queryParameters: {
      if (q.isNotEmpty) 'q': q,
      'page': '$page',
      'limit': '$limit',
      if (course != null) 'course': course,
      if (ownedOnly) 'owned': 'true',
    }).query;
    return Map<String, dynamic>.from(await _get('/recipes?$query') as Map);
  }

  /// {id, title, image, category, course, servings, source_url, ingredients,
  ///  products: [{id, name, always_available, is_group, optional, in_pantry}], instructions, warnings}
  static Future<Map<String, dynamic>> detail(String id) async {
    return Map<String, dynamic>.from(await _get('/recipes/$id') as Map);
  }

  /// Dolaptakilerle yapılabilecek tarifler (#11).
  /// mode: 'expiring' (SKT'si yaklaşanlar önce), 'ingredient' (+ productId), 'side' (+ recipeId).
  /// missingMax: en fazla bu kadar malzemesi eksik tarifler de gelsin (0-3, #23).
  /// {mode, total, items: [{id, title, image, category, course, soonest_days, soonest_product,
  ///   missing: [{id, name}]}]}. Önce eksiksizler, sonra eksikliler gelir.
  static Future<Map<String, dynamic>> recommendations(String mode,
      {String? productId, String? recipeId, int missingMax = 3}) async {
    final query = Uri(queryParameters: {
      'mode': mode,
      if (productId != null) 'product_id': productId,
      if (recipeId != null) 'recipe_id': recipeId,
      'missing_max': '$missingMax',
    }).query;
    return Map<String, dynamic>.from(await _get('/recommendations?$query') as Map);
  }
}
