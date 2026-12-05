import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api_service.dart';
import '../pantry_api.dart';
import '../recipes_api.dart';
import '../theme.dart';
import 'recipes_screen.dart';

/// Tarif detayı: malzemeler (dolapta olanlar işaretli), adımlar, kaynak (#6).
class RecipeDetailScreen extends StatefulWidget {
  final String recipeId;
  final String title; // detay yüklenene kadar AppBar'da göstermek için
  const RecipeDetailScreen({super.key, required this.recipeId, required this.title});

  @override
  State<RecipeDetailScreen> createState() => _RecipeDetailScreenState();
}

class _RecipeDetailScreenState extends State<RecipeDetailScreen> {
  Map<String, dynamic>? _recipe;
  Set<String> _owned = {}; // dolaptaki product_id'ler
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final recipe = await RecipesApi.detail(widget.recipeId);
      if (mounted) setState(() => _recipe = recipe);
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
      return;
    }
    // Dolap alınamazsa tarif yine gösterilir, sadece işaretler eksik kalır.
    try {
      final pantry = await PantryApi.pantry();
      if (mounted) setState(() => _owned = pantry.map((i) => i['product_id'] as String).toSet());
    } catch (_) {}
  }

  bool _has(Map<String, dynamic> product) =>
      product['always_available'] == true || _owned.contains(product['id']);

  Future<void> _openSource(String url) async {
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Bağlantı açılamadı')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _recipe;
    return Scaffold(
      appBar: AppBar(title: Text(r?['title'] ?? widget.title)),
      body: r != null
          ? _buildBody(r)
          : _error != null
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_error!),
                    TextButton(onPressed: _load, child: const Text('Tekrar dene')),
                  ]),
                )
              : const Center(child: CircularProgressIndicator()),
    );
  }

  Widget _buildBody(Map<String, dynamic> r) {
    final products = (r['products'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final ingredients = List<String>.from(r['ingredients'] ?? []);
    final steps = List<String>.from(r['instructions'] ?? []);
    final missing = products.where((p) => !_has(p)).length;

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        RecipeImage(url: r['image'] as String?, height: 220),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(spacing: 8, children: [
                if (r['category'] != null) Chip(label: Text(r['category'])),
                if (r['servings'] != null) Chip(label: Text('${r['servings']} kişilik')),
              ]),
              const SizedBox(height: 16),

              // --- Dolap durumu ---
              _SectionTitle(missing == 0 ? 'Tüm malzemeler dolabında ✓' : '$missing malzeme eksik'),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final p in products)
                    Chip(
                      avatar: Icon(
                        _has(p) ? Icons.check_circle : Icons.remove_circle_outline,
                        color: _has(p) ? AppColors.primary : Colors.grey,
                        size: 18,
                      ),
                      label: Text(p['name']),
                    ),
                ],
              ),
              const SizedBox(height: 16),

              // --- Malzemeler (sitedeki satırlar) ---
              const _SectionTitle('Malzemeler'),
              for (final line in ingredients)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text('•  $line'),
                ),
              const SizedBox(height: 16),

              // --- Hazırlanışı ---
              const _SectionTitle('Hazırlanışı'),
              for (var i = 0; i < steps.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    CircleAvatar(radius: 12, child: Text('${i + 1}', style: const TextStyle(fontSize: 12))),
                    const SizedBox(width: 10),
                    Expanded(child: Text(steps[i])),
                  ]),
                ),
              const SizedBox(height: 16),

              // --- Kaynak ---
              if (r['source_url'] != null)
                TextButton.icon(
                  onPressed: () => _openSource(r['source_url']),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Tarifin kaynağı: nefisyemektarifleri.com'),
                ),
              const SizedBox(height: 8),

              // --- "Yaptım" butonu için yer (işlevi #17'de) ---
              FilledButton.icon(
                onPressed: null,
                icon: const Icon(Icons.check),
                label: const Text('Yaptım'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      );
}