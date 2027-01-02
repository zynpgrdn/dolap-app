import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api_service.dart';
import '../navigation.dart';
import '../theme.dart';
import '../widgets/account_header.dart';
import '../widgets/labeled_field.dart';
import 'login_screen.dart';

/// E-posta doğrulama (U13): mavi üst bölüm, zarf çizimi, 6 haneli kod kutusu.
class VerifyEmailScreen extends StatefulWidget {
  final Map<String, dynamic> user;
  const VerifyEmailScreen({super.key, required this.user});

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  final _code = TextEditingController();
  bool _loading = false;
  int _cooldown = 0;
  Timer? _timer;
  String? _codeError;

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    super.dispose();
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _cooldown = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() => _cooldown--);
      if (_cooldown <= 0) t.cancel();
    });
  }

  Future<void> _verify() async {
    final code = _code.text.trim();
    if (code.length != 6) {
      setState(() => _codeError = '6 haneli kodu gir');
      return;
    }
    setState(() {
      _loading = true;
      _codeError = null;
    });
    try {
      final user = await ApiService.verifyEmail(code);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => homeForUser(user)),
            (_) => false,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _codeError = errorMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _resend() async {
    try {
      final message = await ApiService.resendCode();
      if (!mounted) return;
      _startCooldown();
      _showMessage(message);
    } catch (e) {
      if (!mounted) return;
      _showMessage(errorMessage(e));
    }
  }

  Future<void> _logout() async {
    await ApiService.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
          (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AccountHeader(
              tone: HeaderTone.blue,
              art: 'mail',
              title: 'E-postanı doğrula',
              subtitle: 'Son bir adım kaldı.',
              action: HeaderPillButton(label: 'Çıkış yap', onPressed: _logout),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 26, 24, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(
                          text: '${widget.user['email']}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const TextSpan(text: ' adresine 6 haneli bir kod gönderdik.'),
                      ]),
                      style: const TextStyle(fontSize: 16, height: 1.4),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Mail gelmediyse spam klasörüne de bak.',
                      style: TextStyle(fontSize: 14, color: AppColors.inkSoft),
                    ),
                    const SizedBox(height: 22),
                    LabeledField(
                      label: 'Doğrulama kodu',
                      child: TextField(
                        controller: _code,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        maxLength: 6,
                        autofocus: true,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: 12),
                        decoration: InputDecoration(
                          counterText: '',
                          hintText: '------',
                          // Sunucudan gelen hata da kutunun altında kırmızı kalır (F08)
                          errorText: _codeError,
                        ),
                        onChanged: (_) {
                          if (_codeError != null) setState(() => _codeError = null);
                        },
                        onSubmitted: (_) => _verify(),
                      ),
                    ),
                    const SizedBox(height: 22),
                    LoadingButton(label: 'Doğrula', loading: _loading, onPressed: _verify),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _cooldown > 0 ? null : _resend,
                      child: Text(_cooldown > 0 ? 'Kodu tekrar gönder ($_cooldown sn)' : 'Kodu tekrar gönder'),
                    ),
                    TextButton(
                      onPressed: _logout,
                      child: const Text('Farklı bir e-posta ile devam et'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}