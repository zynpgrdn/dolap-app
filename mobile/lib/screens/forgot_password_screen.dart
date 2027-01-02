import 'dart:async';

import 'package:flutter/material.dart';

import '../api_service.dart';
import '../navigation.dart';
import '../theme.dart';
import '../validators.dart';
import '../widgets/account_header.dart';
import '../widgets/labeled_field.dart';

/// Şifremi unuttum (E01).
/// 1. adım: e-posta yazılır, "Kod gönder".
/// 2. adım: e-postaya gelen kod ve yeni şifre yazılır, "Şifreyi değiştir".
/// Başarılı olunca kullanıcı giriş yapmış olur ve uygulama açılır.
class ForgotPasswordScreen extends StatefulWidget {
  final String initialEmail;
  const ForgotPasswordScreen({super.key, this.initialEmail = ''});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  static const _resendSeconds = 60; // backend'deki RESEND_WAIT_SECONDS ile aynı

  final _emailForm = GlobalKey<FormState>();
  final _resetForm = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail);
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _password2 = TextEditingController();

  bool _codeSent = false;
  bool _loading = false;
  bool _hidePassword = true;
  String? _error; // kod ya da şifreyle ilgili, kutunun altında kalıcı görünür
  int _wait = 0; // "Kodu tekrar gönder" için kalan saniye
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _email.dispose();
    _code.dispose();
    _password.dispose();
    _password2.dispose();
    super.dispose();
  }

  void _startCountdown() {
    _timer?.cancel();
    setState(() => _wait = _resendSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _wait--);
      if (_wait <= 0) t.cancel();
    });
  }

  Future<void> _sendCode() async {
    // 2. adımdaki "Kodu tekrar gönder"de e-posta formu ekranda değil, kontrol etme
    final form = _emailForm.currentState;
    if (form != null && !form.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final message = await ApiService.forgotPassword(_email.text.trim());
      if (!mounted) return;
      setState(() => _codeSent = true);
      _startCountdown();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _reset() async {
    if (!_resetForm.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final user = await ApiService.resetPassword(
        email: _email.text.trim(),
        code: _code.text.trim(),
        newPassword: _password.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Şifren değiştirildi')));
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => homeForUser(user)),
            (_) => false,
      );
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AccountHeader(
              tone: HeaderTone.yellow,
              art: 'mail',
              title: 'Şifremi unuttum',
              subtitle: _codeSent ? 'Kodu ve yeni şifreni yaz.' : 'Sana bir kod gönderelim.',
              onBack: () => Navigator.of(context).maybePop(),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 26, 24, 20),
                child: _codeSent ? _buildResetStep() : _buildEmailStep(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmailStep() {
    return Form(
      key: _emailForm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Hesabının e-posta adresini yaz. Şifreni sıfırlamak için sana 6 haneli bir kod göndereceğiz.',
            style: TextStyle(fontSize: 16, height: 1.4),
          ),
          const SizedBox(height: 22),
          LabeledField(
            label: 'E-posta',
            child: TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofocus: widget.initialEmail.isEmpty,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _sendCode(),
              decoration: InputDecoration(hintText: 'ornek@mail.com', errorText: _error),
              validator: validateEmail,
            ),
          ),
          const SizedBox(height: 22),
          LoadingButton(label: 'Kod gönder', loading: _loading, onPressed: _sendCode),
        ],
      ),
    );
  }

  Widget _buildResetStep() {
    return Form(
      key: _resetForm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            TextSpan(children: [
              TextSpan(text: _email.text.trim(), style: const TextStyle(fontWeight: FontWeight.w800)),
              const TextSpan(text: ' adresine bir kod gönderdik. Gelen kutunu (spam dahil) kontrol et.'),
            ]),
            style: const TextStyle(fontSize: 16, height: 1.4),
          ),
          const SizedBox(height: 4),
          const Text('Kod 10 dakika geçerli.', style: TextStyle(fontSize: 14, color: AppColors.inkSoft)),
          const SizedBox(height: 22),
          // Sunucudan gelen hata (kod yanlış, süresi doldu...) burada kırmızı kalır (F08)
          if (_error != null) FormError(_error!),
          LabeledField(
            label: '6 haneli kod',
            child: TextFormField(
              controller: _code,
              keyboardType: TextInputType.number,
              maxLength: 6,
              textInputAction: TextInputAction.next,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: 8),
              decoration: const InputDecoration(counterText: '', hintText: '------'),
              validator: (v) => (v == null || v.trim().length != 6) ? 'Kod 6 haneli olmalı' : null,
            ),
          ),
          const SizedBox(height: 16),
          LabeledField(
            label: 'Yeni şifre',
            helper: 'En az 6 karakter.',
            child: TextFormField(
              controller: _password,
              obscureText: _hidePassword,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                suffixIcon: PasswordEye(
                  hidden: _hidePassword,
                  onPressed: () => setState(() => _hidePassword = !_hidePassword),
                ),
              ),
              validator: validatePassword,
            ),
          ),
          const SizedBox(height: 16),
          LabeledField(
            label: 'Yeni şifre (tekrar)',
            child: TextFormField(
              controller: _password2,
              obscureText: _hidePassword,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _reset(),
              validator: (v) => v != _password.text ? 'Şifreler aynı değil' : null,
            ),
          ),
          const SizedBox(height: 22),
          LoadingButton(label: 'Şifreyi değiştir', loading: _loading, onPressed: _reset),
          const SizedBox(height: 8),
          TextButton(
            onPressed: (_loading || _wait > 0) ? null : _sendCode,
            child: Text(_wait > 0 ? 'Kodu tekrar gönder ($_wait sn)' : 'Kodu tekrar gönder'),
          ),
          TextButton(
            onPressed: _loading
                ? null
                : () => setState(() {
              _codeSent = false;
              _error = null;
            }),
            child: const Text('E-postayı değiştir'),
          ),
        ],
      ),
    );
  }
}