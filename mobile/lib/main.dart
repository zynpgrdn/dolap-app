import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'api_service.dart';
import 'navigation.dart';
import 'screens/login_screen.dart';
import 'theme.dart';

final _navigatorKey = GlobalKey<NavigatorState>();

void main() {
  onSessionExpired = _goToLogin;
  runApp(const DolApp());
}

/// Oturum süresi dolunca: token silinir, giriş ekranı açılır.
Future<void> _goToLogin() async {
  if (await ApiService.readToken() == null) return; // aynı anda gelen ikinci hata
  await ApiService.logout();
  _navigatorKey.currentState?.pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const LoginScreen()),
        (_) => false,
  );
}

class DolApp extends StatelessWidget {
  const DolApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'DolApp',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      // Takvim, "İptal/Tamam" butonları vb. Türkçe olsun
      locale: const Locale('tr', 'TR'),
      supportedLocales: const [Locale('tr', 'TR')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const StartupScreen(),
    );
  }
}

/// Açılışta kayıtlı oturum var mı diye bakar.
class StartupScreen extends StatefulWidget {
  const StartupScreen({super.key});

  @override
  State<StartupScreen> createState() => _StartupScreenState();
}

class _StartupScreenState extends State<StartupScreen> {
  String? _error;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    if (_error != null) setState(() => _error = null);
    try {
      final user = await ApiService.me();
      if (!mounted) return;
      // null: oturum yok. Bağlantı hatası buraya gelmez, aşağıda yakalanır.
      final target = user == null ? const LoginScreen() : homeForUser(user);
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => target));
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: _error == null
            ? const CircularProgressIndicator()
            : Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 64, color: Colors.grey),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: _check, child: const Text('Tekrar dene')),
            ],
          ),
        ),
      ),
    );
  }
}