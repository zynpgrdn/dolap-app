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

/// Kayıt ekranı (U09): sarı desenli üst bölüm, sağda aşçı çizimi.
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;
  bool _hidePassword = true;
  String? _serverError; // sunucu hatası, düğmenin üstünde kırmızı kutuda (F08)

  @override
  void dispose() {
    _firstName.dispose();
    _lastName.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _serverError = null;
    });
    try {
      final user = await ApiService.register(
        firstName: _firstName.text.trim(),
        lastName: _lastName.text.trim(),
        email: _email.text.trim(),
        password: _password.text,
      );
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => homeForUser(user)),
            (_) => false,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _serverError = errorMessage(e));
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
              padding: const EdgeInsets.fromLTRB(24, 26, 24, 20),
              child: SafeArea(top: false, child: _form()),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    return PatternHeader(
      tone: HeaderTone.yellow,
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
      decorations: const [
        Positioned(
          right: 16,
          bottom: 14,
          child: Floating(child: FoodArt('chef', size: 112)),
        ),
        Positioned(right: 124, top: 28, child: Sparkle(size: 18, color: Colors.white)),
        Positioned(
          right: 26,
          top: 20,
          child: Sparkle(size: 12, color: AppColors.danger, delay: Duration(milliseconds: 900)),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Transform.translate(
            offset: const Offset(-12, 0),
            child: IconButton(
              tooltip: 'Geri',
              icon: const Icon(Icons.arrow_back_ios_new_rounded),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
          Semantics(
            header: true,
            child: const Text('Aramıza katıl',
                style: TextStyle(fontSize: 30, height: 36 / 30, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
          ),
          const SizedBox(height: 4),
          // Sağdaki aşçı çizimiyle üst üste binmesin
          const Padding(
            padding: EdgeInsets.only(right: 120),
            child: Text('Dört bilgi yeter, sonra dolabını dolduralım.', style: TextStyle(fontSize: 15)),
          ),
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
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: LabeledField(
                  label: 'Ad',
                  child: TextFormField(
                    controller: _firstName,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.givenName],
                    decoration: const InputDecoration(hintText: 'Adın'),
                    validator: (v) => validateName(v, 'Ad'),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: LabeledField(
                  label: 'Soyad',
                  child: TextFormField(
                    controller: _lastName,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.familyName],
                    decoration: const InputDecoration(hintText: 'Soyadın'),
                    validator: (v) => validateName(v, 'Soyad'),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          LabeledField(
            label: 'E-posta',
            helper: 'Buraya bir doğrulama kodu göndereceğiz.',
            child: TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              decoration: const InputDecoration(hintText: 'ornek@eposta.com'),
              validator: validateEmail,
            ),
          ),
          const SizedBox(height: 18),
          LabeledField(
            label: 'Şifre',
            helper: 'En az 6 karakter.',
            child: TextFormField(
              controller: _password,
              obscureText: _hidePassword,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.newPassword],
              onFieldSubmitted: (_) => _register(),
              decoration: InputDecoration(
                hintText: 'Şifren',
                suffixIcon: PasswordEye(
                  hidden: _hidePassword,
                  onPressed: () => setState(() => _hidePassword = !_hidePassword),
                ),
              ),
              validator: validatePassword,
            ),
          ),
          const SizedBox(height: 24),
          if (_serverError != null) FormError(_serverError!),
          LoadingButton(label: 'Kayıt ol', loading: _loading, onPressed: _register),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Zaten hesabın var mı?', style: TextStyle(fontSize: 15, color: AppColors.inkSoft)),
              TextButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Giriş yap'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}