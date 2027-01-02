import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_service.dart';
import 'config.dart';

/// Tarif uç noktaları (#2) ve öneriler (#11, #12).
/// Backend'deki /recipes hazır olduğu için gerçek veri kullanılıyor; sahte veriye dönmek için true yap.
class RecipesApi {
  static const bool useMock = false;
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
    if (useMock) return _mockList(q, page, limit);
    final query = Uri(queryParameters: {
      if (q.isNotEmpty) 'q': q,
      'page': '$page',
      'limit': '$limit',
      if (course != null) 'course': course,
      if (ownedOnly) 'owned': 'true',
    }).query;
    return Map<String, dynamic>.from(await _get('/recipes?$query') as Map);
  }

  /// {id, title, image, category, servings, source_url, ingredients,
  ///  products: [{id, name, always_available}], instructions}
  static Future<Map<String, dynamic>> detail(String id) async {
    if (useMock) return _mockDetail(id);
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

  // ---------------- Sahte veri (#2 bitince silinecek) ----------------

  static final List<Map<String, dynamic>> _mock = List.generate(45, (i) {
    const base = [
      ('Mercimek Çorbası', 'Çorba Tarifleri'),
      ('Fırında Tavuk', 'Ana Yemek Tarifleri'),
      ('Menemen', 'Kahvaltılık Tarifler'),
      ('Bulgur Pilavı', 'Pilav Tarifleri'),
      ('Çoban Salata', 'Salata Tarifleri'),
    ];
    final (title, category) = base[i % base.length];
    return {
      'id': 'mock-$i',
      'title': '$title ${i ~/ base.length + 1}',
      'image': null,
      'category': category,
    };
  });

  static Future<Map<String, dynamic>> _mockList(String q, int page, int limit) async {
    await Future.delayed(const Duration(milliseconds: 400)); // ağ gecikmesi gibi
    final filtered = _mock
        .where((r) => (r['title'] as String).toLowerCase().contains(q.toLowerCase()))
        .toList();
    final start = (page - 1) * limit;
    final items = filtered.skip(start).take(limit).toList();
    return {
      'items': items,
      'page': page,
      'total': filtered.length,
      'has_more': start + items.length < filtered.length,
    };
  }

  static Future<Map<String, dynamic>> _mockDetail(String id) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final r = _mock.firstWhere((e) => e['id'] == id);
    return {
      ...r,
      'servings': '4',
      'source_url': 'https://www.nefisyemektarifleri.com/mercimek-corbasi-tarifi/',
      'ingredients': ['1 su bardağı kırmızı mercimek', '1 adet kuru soğan', '1 yemek kaşığı tereyağı', 'Tuz'],
      'products': [
        {'id': 'kirmizi-mercimek', 'name': 'kırmızı mercimek', 'always_available': false},
        {'id': 'sogan', 'name': 'soğan', 'always_available': false},
        {'id': 'tereyagi', 'name': 'tereyağı', 'always_available': false},
        {'id': 'tuz', 'name': 'tuz', 'always_available': true},
      ],
      'instructions': ['Mercimeği yıkayın.', 'Soğanı tereyağında kavurun.', 'Su ekleyip 25 dakika pişirin.'],
    };
  }
}