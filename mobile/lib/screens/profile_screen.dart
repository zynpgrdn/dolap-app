import 'package:flutter/material.dart';

import '../api_service.dart';
import '../theme.dart';
import 'login_screen.dart';
import 'preferences_screen.dart';

class ProfileScreen extends StatelessWidget {
  final Map<String, dynamic> user;
  /// Tercihler kaydedilince güncel kullanıcıyı üst ekrana (MainShell) bildirir.
  final void Function(Map<String, dynamic>)? onUserUpdated;
  const ProfileScreen({super.key, required this.user, this.onUserUpdated});

  Future<void> _logout(BuildContext context) async {
    await ApiService.logout();
    if (!context.mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
          (_) => false,
    );
  }

  Future<void> _deleteAccount(BuildContext context) async {
    final deleted = await showDialog<bool>(
      context: context,
      builder: (_) => const _DeleteAccountDialog(),
    );
    if (deleted != true || !context.mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
          (_) => false,
    );
  }

  Future<void> _editPreferences(BuildContext context) async {
    final updated = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => PreferencesScreen(user: user, editing: true),
      ),
    );
    if (updated == null || !context.mounted) return; // geri tuşuyla çıkıldı
    onUserUpdated?.call(updated);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Tercihlerin güncellendi')),
    );
  }

  /// Örnek: "Vejetaryen · Gluten, Yumurta" ya da "Hepsini yerim · Alerji yok"
  String _preferencesSummary() {
    final diet = dietLabels[user['diet']] ?? dietLabels['none']!;
    final allergens = List<String>.from(user['allergens'] ?? const []);
    final allergenText = allergens.isEmpty
        ? 'Alerji yok'
        : allergens.map((a) => allergenLabels[a] ?? a).join(', ');
    return '$diet · $allergenText';
  }

  @override
  Widget build(BuildContext context) {
    final firstName = (user['first_name'] ?? '').toString();
    final lastName = (user['last_name'] ?? '').toString();
    final email = (user['email'] ?? '').toString();
    final initial = firstName.isNotEmpty ? firstName[0].toUpperCase() : '?';

    return Scaffold(
      appBar: AppBar(title: const Text('Profil')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: CircleAvatar(child: Text(initial)),
              title: Text('$firstName $lastName'),
              subtitle: Text(email),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.no_food_outlined),
              title: const Text('Alerjen ve beslenme tercihleri'),
              subtitle: Text(_preferencesSummary()),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _editPreferences(context),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.logout, color: AppColors.danger),
              title: const Text('Çıkış yap', style: TextStyle(color: AppColors.danger)),
              onTap: () => _logout(context),
            ),
          ),
          const SizedBox(height: 16),
          TextButton(
            onPressed: () => _deleteAccount(context),
            child: const Text('Hesabımı sil', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
  }
}

/// Silmeden önce uyarır ve şifreyi sorar. Hesap silinirse true ile kapanır.
class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog();

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _password = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_password.text.isEmpty) {
      setState(() => _error = 'Şifreni yaz');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ApiService.deleteAccount(_password.text);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = errorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Hesabını sil'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Hesabın ve dolabındaki bütün ürünler kalıcı olarak silinir. Geri alınamaz.'),
            const SizedBox(height: 16),
            TextField(
              controller: _password,
              obscureText: true,
              decoration: InputDecoration(
                labelText: 'Şifren',
                errorText: _error,
                errorMaxLines: 2,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _loading ? null : () => Navigator.pop(context, false),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.danger,
            minimumSize: const Size(64, 48),
          ),
          onPressed: _loading ? null : _delete,
          child: const Text('Sil'),
        ),
      ],
    );
  }
}