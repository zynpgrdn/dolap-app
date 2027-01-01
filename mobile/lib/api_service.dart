import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'config.dart';

class ApiException implements Exception {
  final String message;
  ApiException(this.message);
  @override
  String toString() => message;
}

String errorMessage(Object e) =>
    e is ApiException ? e.message : 'Sunucuya bağlanılamadı. Backend çalışıyor mu?';

/// Oturum geçersizse çağrılır; main.dart giriş ekranını açar.
void Function()? onSessionExpired;
/// Cevabı okur. Sunucu çökerse cevap JSON olmaz; bunu bağlantı hatasından ayırır.
dynamic decodeBody(http.Response r) {
  // Girişteki "şifre hatalı" da 401 döner ama onda token gönderilmez
  if (r.statusCode == 401 && r.request?.headers['Authorization'] != null) {
    onSessionExpired?.call();
  }
  if (r.body.isEmpty) return null;
  try {
    return jsonDecode(utf8.decode(r.bodyBytes));
  } on FormatException {
    throw ApiException('Sunucuda bir hata oluştu, biraz sonra tekrar dene.');
  }
}
class ApiService {
  static const _storage = FlutterSecureStorage();
  static const _tokenKey = 'token';
  static const _timeout = Duration(seconds: 10);

  static Future<String?> readToken() => _storage.read(key: _tokenKey);
  static Future<void> _saveToken(String t) => _storage.write(key: _tokenKey, value: t);
  static Future<void> logout() => _storage.delete(key: _tokenKey);

  static Map<String, dynamic> _parse(http.Response r) {
    final body = decodeBody(r) ?? {};
    if (r.statusCode >= 200 && r.statusCode < 300) {
      return Map<String, dynamic>.from(body as Map);
    }
    final detail = body is Map ? body['detail'] : null;
    if (detail is String) throw ApiException(detail);
    throw ApiException('Bilgileri kontrol edin (hata ${r.statusCode}).');
  }

  static Future<Map<String, String>> _authHeaders() async {
    final token = await readToken();
    return {
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  static Future<http.Response> _post(String path, Map<String, dynamic> body) {
    return http
        .post(
      Uri.parse('$apiBaseUrl$path'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(body),
    )
        .timeout(_timeout);
  }

  static Future<Map<String, dynamic>> register({
    required String firstName,
    required String lastName,
    required String email,
    required String password,
  }) async {
    final data = _parse(await _post('/register', {
      'first_name': firstName,
      'last_name': lastName,
      'email': email,
      'password': password,
    }));
    await _saveToken(data['token']);
    return Map<String, dynamic>.from(data['user']);
  }

  static Future<Map<String, dynamic>> login(String email, String password) async {
    final data = _parse(await _post('/login', {'email': email, 'password': password}));
    await _saveToken(data['token']);
    return Map<String, dynamic>.from(data['user']);
  }

  /// Şifremi unuttum (E01): e-postaya 6 haneli kod gönderir.
  /// Kayıtlı olmasa da aynı mesaj döner.
  static Future<String> forgotPassword(String email) async {
    final data = _parse(await _post('/forgot-password', {'email': email}));
    return data['message'] as String;
  }

  /// Kod doğruysa şifreyi değiştirir ve kullanıcıyı giriş yapmış sayar.
  static Future<Map<String, dynamic>> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    final data = _parse(await _post('/reset-password', {
      'email': email,
      'code': code,
      'new_password': newPassword,
    }));
    await _saveToken(data['token']);
    return Map<String, dynamic>.from(data['user']);
  }

  /// Kayıtlı token varsa kullanıcıyı döndürür, yoksa ya da geçersizse null.
  static Future<Map<String, dynamic>?> me() async {
    final token = await readToken();
    if (token == null) return null;
    final r = await http.get(
      Uri.parse('$apiBaseUrl/me'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(_timeout);
    if (r.statusCode == 401) {
      await logout();
      return null;
    }
    return _parse(r);
  }

  static Future<Map<String, dynamic>> verifyEmail(String code) async {
    final r = await http
        .post(
      Uri.parse('$apiBaseUrl/verify-email'),
      headers: await _authHeaders(),
      body: jsonEncode({'code': code}),
    )
        .timeout(_timeout);
    return _parse(r);
  }
  /// Hesabı ve dolabı kalıcı siler (E02). Şifre yanlışsa ApiException fırlatır.
  static Future<void> deleteAccount(String password) async {
    final r = await http
        .post(
      Uri.parse('$apiBaseUrl/me/delete'),
      headers: await _authHeaders(),
      body: jsonEncode({'password': password}),
    )
        .timeout(_timeout);
    _parse(r);
    await logout();
  }
  static Future<String> resendCode() async {
    final r = await http
        .post(Uri.parse('$apiBaseUrl/resend-code'), headers: await _authHeaders())
        .timeout(_timeout);
    return _parse(r)['message'] as String;
  }

  static Future<Map<String, dynamic>> updatePreferences({
    required List<String> allergens,
    required String diet,
  }) async {
    final r = await http
        .put(
      Uri.parse('$apiBaseUrl/me/preferences'),
      headers: await _authHeaders(),
      body: jsonEncode({'allergens': allergens, 'diet': diet}),
    )
        .timeout(_timeout);
    return _parse(r);
  }

  /// Asistan: mesajı gönderir, {reply, recipes, understood} döner (#14).
  /// Model cevabı birkaç saniye sürebildiği için zaman aşımı daha uzun.
  static Future<Map<String, dynamic>> chat(String message) async {
    final r = await http
        .post(
      Uri.parse('$apiBaseUrl/chat'),
      headers: await _authHeaders(),
      body: jsonEncode({'message': message}),
    )
        .timeout(const Duration(seconds: 30));
    return _parse(r);
  }
}