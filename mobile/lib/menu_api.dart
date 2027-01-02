import 'package:http/http.dart' as http;

import 'api_service.dart';
import 'config.dart';

/// Günün menüsü (U21, U17): GET /menu.
class MenuApi {
  static const _timeout = Duration(seconds: 15);

  /// Bugünden başlayarak [days] gün: [{date, weekday, dishes: [{id, title, course, missing}]}].
  static Future<List<Map<String, dynamic>>> days({int days = 7}) async {
    final token = await ApiService.readToken();
    final r = await http.get(
      Uri.parse('$apiBaseUrl/menu?days=$days'),
      headers: {if (token != null) 'Authorization': 'Bearer $token'},
    ).timeout(_timeout);
    final data = decodeBody(r);
    if (r.statusCode >= 200 && r.statusCode < 300) {
      return ((data as Map)['days'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    }
    final detail = data is Map ? data['detail'] : null;
    throw ApiException(detail is String ? detail : 'Bir hata oluştu (hata ${r.statusCode}).');
  }
}
