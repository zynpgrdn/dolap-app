import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'api_service.dart';
import 'navigation.dart';
import 'screens/login_screen.dart';
import 'theme.dart';
import 'widgets/floating.dart';
import 'widgets/food_art.dart';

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

/// Açılışta kayıtlı oturum var mı diye bakar. Sunucuya ulaşılamazsa "Tekrar dene" (U13).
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

  bool _checking = false;

  Future<void> _check() async {
    if (_checking) return;
    // İlk çağrı initState'te: orada setState kullanılamaz, alanları doğrudan ayarla
    if (mounted && _error != null) {
      setState(() {
        _checking = true;
        _error = null;
      });
    } else {
      _checking = true;
    }
    try {
      final user = await ApiService.me();
      if (!mounted) return;
      // null: oturum yok. Bağlantı hatası buraya gelmez, aşağıda yakalanır.
      final target = user == null ? const LoginScreen() : homeForUser(user);
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => target));
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Açılış ekranıyla (krem zemin, buzdolabı) aynı görünsün, geçiş fark edilmesin
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _error == null
                    ? const FoodArt.fridge(size: 140)
                    : const Floating(child: FoodArt.fridge(size: 140)),
                const SizedBox(height: 24),
                if (_error == null)
                  Semantics(
                    label: 'Yükleniyor',
                    child: const SizedBox(width: 32, height: 32, child: CircularProgressIndicator(strokeWidth: 3)),
                  )
                else ...[
                  Semantics(
                    header: true,
                    child: const Text('Sunucuya ulaşamadık',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(height: 8),
                  Text(_error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 16, height: 1.4, color: AppColors.inkSoft)),
                  const SizedBox(height: 6),
                  const Text('İnternet bağlantını kontrol edip tekrar dene.',
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.inkSoft)),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: 260,
                    child: FilledButton.icon(
                      onPressed: _checking ? null : _check,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Tekrar dene'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}