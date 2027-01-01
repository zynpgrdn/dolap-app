import 'dart:convert';

String? validateRequired(String? value, String fieldName) =>
    (value == null || value.trim().isEmpty) ? '$fieldName boş olamaz' : null;

String? validateEmail(String? value) {
  if (value == null || value.trim().isEmpty) return 'E-posta boş olamaz';
  final isValid = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value.trim());
  return isValid ? null : 'Geçerli bir e-posta girin';
}

/// Backend (main.py → MAX_PASSWORD_BYTES) ile aynı kural: en fazla 64 karakter
/// ve 72 bayt. ş, ğ, ü gibi harfler 2 bayt sayılır (H05, F09).
const maxPasswordLength = 64;
const maxPasswordBytes = 72;
const maxNameLength = 50;

String? validatePassword(String? value) {
  if (value == null || value.isEmpty) return 'Şifre boş olamaz';
  if (value.length < 6) return 'Şifre en az 6 karakter olmalı';
  if (value.length > maxPasswordLength) {
    return 'Şifre en fazla $maxPasswordLength karakter olabilir';
  }
  if (utf8.encode(value).length > maxPasswordBytes) {
    return 'Şifre çok uzun (ş, ğ, ü gibi harfler iki karakter sayılır)';
  }
  return null;
}

/// Ad ve soyad: boş olamaz, en fazla 50 karakter (backend ile aynı).
String? validateName(String? value, String fieldName) {
  final required = validateRequired(value, fieldName);
  if (required != null) return required;
  if (value!.trim().length > maxNameLength) {
    return '$fieldName en fazla $maxNameLength karakter olabilir';
  }
  return null;
}