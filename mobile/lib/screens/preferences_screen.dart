import 'package:flutter/material.dart';

import '../api_service.dart';
import '../navigation.dart';
import '../theme.dart';
import '../widgets/account_header.dart';
import '../widgets/labeled_field.dart';
import 'login_screen.dart';

const allergenLabels = {
  'gluten': 'Gluten',
  'lactose': 'Laktoz (süt)',
  'egg': 'Yumurta',
  'fish': 'Balık',
  'shellfish': 'Kabuklu deniz ürünleri',
  'peanut': 'Yer fıstığı',
  'almond': 'Badem',
  'hazelnut': 'Fındık',
  'walnut': 'Ceviz',
  'sesame': 'Susam',
  'soy': 'Soya',
};

const dietLabels = {
  'none': 'Hepsini yerim',
  'vegetarian': 'Vejetaryen',
  'vegan': 'Vegan',
};

const dietDescriptions = {
  'none': 'Et, balık ve hayvansal ürünler dahil her şey',
  'vegetarian': 'Et ve balık yok; süt, yumurta ve bal var',
  'vegan': 'Hiçbir hayvansal ürün yok (süt, yumurta ve bal dahil)',
};

/// Tercihler (U13): kayıttan sonra ilk açılışta ve Profil → "Tercihlerini düzenle"de.
class PreferencesScreen extends StatefulWidget {
  final Map<String, dynamic> user;
  /// true ise profilden düzenlemek için açılmıştır: kaydedince geri döner.
  final bool editing;
  const PreferencesScreen({super.key, required this.user, this.editing = false});

  @override
  State<PreferencesScreen> createState() => _PreferencesScreenState();
}

class _PreferencesScreenState extends State<PreferencesScreen> {
  late final Set<String> _allergens;
  late String _diet;
  bool _saving = false;
  String? _error; // kaydederken sunucu hatası, düğmenin üstünde kırmızı (F08)

  @override
  void initState() {
    super.initState();
    _allergens = Set<String>.from(widget.user['allergens'] ?? const []);
    _diet = (widget.user['diet'] as String?) ?? 'none';
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final user = await ApiService.updatePreferences(
        allergens: _allergens.toList(),
        diet: _diet,
      );
      if (!mounted) return;
      if (widget.editing) {
        Navigator.of(context).pop(user); // güncel kullanıcıyı profile geri gönder
        return;
      }
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => homeForUser(user)),
            (_) => false,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _saving = false);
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
    final editing = widget.editing;
    return Scaffold(
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          AccountHeader(
            tone: HeaderTone.green,
            art: 'salad',
            title: editing ? 'Tercihlerin' : 'Hoş geldin ${widget.user['first_name']}!',
            subtitle: editing
                ? 'Tarifleri bunlara göre süzüyoruz.'
                : 'Sana uygun tarifleri önerebilmemiz için iki şey soracağız.',
            onBack: editing ? () => Navigator.of(context).maybePop() : null,
            action: editing ? null : HeaderPillButton(label: 'Çıkış yap', onPressed: _logout),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _sectionTitle('Alerjenlerin', 'Birden fazla seçebilirsin.'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _chip('Alerjim yok', _allergens.isEmpty, () => setState(_allergens.clear)),
                      for (final entry in allergenLabels.entries)
                        _chip(
                          entry.value,
                          _allergens.contains(entry.key),
                              () => setState(() {
                            _allergens.contains(entry.key)
                                ? _allergens.remove(entry.key)
                                : _allergens.add(entry.key);
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  _sectionTitle('Beslenme tercihin', null),
                  RadioGroup<String>(
                    groupValue: _diet,
                    onChanged: (value) {
                      if (value != null) setState(() => _diet = value);
                    },
                    child: Column(
                      children: [for (final entry in dietLabels.entries) _dietCard(entry.key, entry.value)],
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (!editing)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 16),
                      child: Text('Bunları daha sonra Profil\'den değiştirebilirsin.',
                          style: TextStyle(fontSize: 14, color: AppColors.inkSoft)),
                    ),
                  if (_error != null) FormError(_error!),
                  LoadingButton(
                    label: editing ? 'Kaydet' : 'Kaydet ve devam et',
                    loading: _saving,
                    onPressed: _save,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String title, String? hint) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        ),
        if (hint != null)
          Text(hint, style: const TextStyle(fontSize: 14, color: AppColors.inkSoft)),
      ],
    ),
  );

  /// Alerjen düğmesi: seçiliyse koyu yeşil ve tikli.
  Widget _chip(String label, bool selected, VoidCallback onTap) => Semantics(
    selected: selected,
    button: true,
    child: TextButton.icon(
      onPressed: onTap,
      icon: selected ? const Icon(Icons.check, size: 18) : const SizedBox.shrink(),
      label: Text(label),
      style: TextButton.styleFrom(
        minimumSize: const Size(44, 46),
        padding: EdgeInsets.fromLTRB(selected ? 12 : 16, 0, 16, 0),
        backgroundColor: selected ? AppColors.primaryDark : AppColors.surface,
        foregroundColor: selected ? Colors.white : AppColors.ink,
        side: selected ? null : const BorderSide(color: AppColors.border, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontFamily: AppTheme.fontFamily, fontSize: 15, fontWeight: FontWeight.w700),
      ),
    ),
  );

  /// Beslenme seçeneği: beyaz kart, seçiliyse yeşil çerçeve.
  Widget _dietCard(String key, String label) {
    final selected = _diet == key;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: selected ? AppColors.successSoft : AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: selected ? AppColors.primaryDark : AppColors.border, width: selected ? 2 : 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: RadioListTile<String>(
          value: key,
          title: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          subtitle: Text(dietDescriptions[key]!, style: const TextStyle(color: AppColors.inkSoft)),
          contentPadding: const EdgeInsets.fromLTRB(8, 4, 16, 4),
        ),
      ),
    );
  }
}