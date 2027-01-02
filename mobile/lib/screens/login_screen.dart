import 'package:flutter/material.dart';

import '../api_service.dart';
import '../navigation.dart';
import '../theme.dart';
import '../validators.dart';
import '../widgets/floating.dart';
import '../widgets/food_art.dart';
import '../widgets/labeled_field.dart';
import '../widgets/pattern_header.dart';
import '../widgets/sparkle.dart';
import 'forgot_password_screen.dart';
import 'register_screen.dart';

/// Giriş ekranı (U09): yeşil desenli üst bölümde buzdolabı, etrafında süzülen yiyecekler.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;
  bool _hidePassword = true;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);
    try {
      final user = await ApiService.login(_email.text.trim(), _password.text);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => homeForUser(user)),
            (_) => false,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorMessage(e))));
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
            _header(),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 26, 24, 16),
              child: SafeArea(top: false, child: _form()),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    // Küçük telefonda ya da büyük yazıda form aşağıda kaybolmasın diye çizim küçülür.
    final short = MediaQuery.sizeOf(context).height < 700;
    final fridge = short ? 140.0 : 196.0;
    return PatternHeader(
      tone: HeaderTone.green,
      radius: 40,
      padding: EdgeInsets.fromLTRB(24, short ? 24 : 44, 24, short ? 24 : 36),
      decorations: [
        const Positioned(left: 34, top: 64, child: Floating(period: Duration(milliseconds: 4000), child: FoodArt('tomato', size: 52))),
        const Positioned(right: 32, top: 56, child: Floating(period: Duration(milliseconds: 5000), delay: Duration(milliseconds: 600), child: FoodArt('milk', size: 56))),
        const Positioned(left: 42, top: 180, child: Floating(period: Duration(milliseconds: 4600), delay: Duration(milliseconds: 1100), child: FoodArt('carrot', size: 50))),
        const Positioned(right: 40, top: 178, child: Floating(period: Duration(milliseconds: 4300), delay: Duration(milliseconds: 300), child: FoodArt('egg', size: 48))),
        const Positioned(left: 104, top: 42, child: Sparkle(size: 18)),
        const Positioned(right: 108, top: 128, child: Sparkle(size: 14, color: Colors.white, delay: Duration(milliseconds: 800))),
        const Positioned(left: 88, top: 136, child: Sparkle(size: 12, delay: Duration(milliseconds: 1400))),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FoodArt.fridge(size: fridge),
          const SizedBox(height: 6),
          Semantics(
            header: true,
            child: const Text('DolApp',
                style: TextStyle(fontSize: 38, height: 44 / 38, fontWeight: FontWeight.w800, letterSpacing: -1)),
          ),
          const SizedBox(height: 2),
          const Text('Dolabında ne var, akşama ne pişer?', textAlign: TextAlign.center, style: TextStyle(fontSize: 16)),
        ],
      ),
    );
  }

  Widget _form() {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LabeledField(
            label: 'E-posta',
            child: TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(hintText: 'ornek@eposta.com'),
              validator: validateEmail,
            ),
          ),
          const SizedBox(height: 14),
          LabeledField(
            label: 'Şifre',
            child: TextFormField(
              controller: _password,
              obscureText: _hidePassword,
              autofillHints: const [AutofillHints.password],
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _login(),
              decoration: InputDecoration(
                hintText: 'Şifren',
                suffixIcon: PasswordEye(
                  hidden: _hidePassword,
                  onPressed: () => setState(() => _hidePassword = !_hidePassword),
                ),
              ),
              validator: (v) => validateRequired(v, 'Şifre'),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => ForgotPasswordScreen(initialEmail: _email.text.trim()),
              )),
              child: const Text('Şifremi unuttum'),
            ),
          ),
          const SizedBox(height: 4),
          LoadingButton(label: 'Giriş yap', loading: _loading, onPressed: _login),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Hesabın yok mu?', style: TextStyle(fontSize: 15, color: AppColors.inkSoft)),
              TextButton(
                onPressed: () => Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const RegisterScreen())),
                child: const Text('Kayıt ol'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}