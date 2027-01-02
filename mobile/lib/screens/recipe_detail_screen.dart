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
  String? _error;
  bool _cooking = false; // "Yaptım" isteği sürüyor: düğme kapalı (F04)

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
    }
  }

  /// "Yaptım" (#17): tarifin ne kadarı yapıldı sorulur, tarifteki miktarlar o oranda
  /// dolaptan otomatik düşülür. Biten ürünler "Bitenler"e geçer ve kullanıcıya bildirilir.
  Future<void> _cooked() async {
    final portion = await showModalBottomSheet<double>(
      context: context,
      showDragHandle: true,
      builder: (_) => const _PortionSheet(),
    );
    if (portion == null || !mounted || _cooking) return;

    setState(() => _cooking = true);
    late Map<String, dynamic> result; // try'da atanır; hata olursa catch'te çıkılır
    try {
      result = await PantryApi.cooked(widget.recipeId, portion);
      await _load(); // dolap işaretleri güncellensin
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorMessage(e))));
      }
      return;
    } finally {
      if (mounted) setState(() => _cooking = false);
    }
    if (!mounted) return;
    final nothing = [result['deducted'], result['finished'], result['skipped']]
        .every((x) => (x as List? ?? []).isEmpty);
    if (nothing) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Bu tarifte dolabındaki ürünlerden hiçbiri kullanılmıyor.')));
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _CookedResultSheet(result: result),
    );
  }

  /// Backend dolapta olup olmadığını kendisi hesaplıyor (genel adlar, SKT, tuz/su dahil).
  bool _has(Map<String, dynamic> product) => product['in_pantry'] == true;

  bool _isOptional(Map<String, dynamic> product) => product['optional'] == true;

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
    final warnings = List<String>.from(r['warnings'] ?? []);
    // İsteğe bağlı malzemeler eksik sayılmaz
    final missing = products.where((p) => !_isOptional(p) && !_has(p)).length;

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

              // --- Alerjen / diyet uyarısı: tarif gösterilir ama kullanıcı uyarılır ---
              if (warnings.isNotEmpty) ...[
                _WarningCard(warnings: warnings),
                const SizedBox(height: 16),
              ],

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
                      label: Text(_isOptional(p) ? '${p['name']} (isteğe bağlı)' : p['name']),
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

              // --- "Yaptım" (#17): tarifteki miktarlar dolaptan düşülür ---
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _cooking ? null : _cooked,
                  icon: _cooking
                      ? const SizedBox(
                          width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.check),
                  label: Text(_cooking ? 'Düşülüyor…' : 'Yaptım'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Tarif kullanıcının alerjenlerine ya da diyetine uymuyorsa gösterilen kırmızı kutu.
class _WarningCard extends StatelessWidget {
  final List<String> warnings;
  const _WarningCard({required this.warnings});

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Colors.red.shade50,
      border: Border.all(color: Colors.red.shade200),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(Icons.warning_amber_rounded, color: Colors.red.shade700),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Tercihlerine uymuyor',
              style: TextStyle(fontWeight: FontWeight.bold, color: Colors.red.shade900)),
          const SizedBox(height: 4),
          for (final w in warnings)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text('•  $w', style: TextStyle(color: Colors.red.shade900)),
            ),
        ]),
      ),
    ]),
  );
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

/// "Tarifin ne kadarını yaptın?": yarım, tam, 1,5 / 2 / 3 katı.
class _PortionSheet extends StatelessWidget {
  const _PortionSheet();

  static const _options = <(String, double)>[
    ('Yarım', 0.5),
    ('Tam', 1),
    ('1,5 katı', 1.5),
    ('2 katı', 2),
    ('3 katı', 3),
  ];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Afiyet olsun! Tarifin ne kadarını yaptın?',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            const Text('Tarifteki ölçüler bu oranda dolabından düşülecek.'),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, value) in _options)
                  value == 1
                      ? FilledButton(onPressed: () => Navigator.pop(context, value), child: Text(label))
                      : OutlinedButton(onPressed: () => Navigator.pop(context, value), child: Text(label)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// "Yaptım" sonucu: ne düşüldü, ne bitti, ne düşülemedi.
class _CookedResultSheet extends StatelessWidget {
  final Map<String, dynamic> result;
  const _CookedResultSheet({required this.result});

  @override
  Widget build(BuildContext context) {
    final deducted = List<Map>.from(result['deducted'] ?? []);
    final finished = List<String>.from(result['finished'] ?? []);
    final skipped = List<Map>.from(result['skipped'] ?? []);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.75),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          children: [
            const Text('Dolabın güncellendi',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            if (finished.isNotEmpty) ...[
              const SizedBox(height: 12),
              Card(
                color: Colors.orange.withValues(alpha: 0.12),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(Icons.warning_amber_rounded, color: Colors.orange),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('Biten ürünler: ${finished.join(', ')}.\n'
                          'Dolabım\'daki "Bitenler" bölümüne taşındı.'),
                    ),
                  ]),
                ),
              ),
            ],
            if (deducted.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('Düşülenler', style: TextStyle(fontWeight: FontWeight.w600)),
              for (final d in deducted)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.remove_circle_outline),
                  title: Text('${d['name']}: ${d['used_text']} kullanıldı'),
                  subtitle: Text('Kalan: ${d['left_text']}'),
                ),
            ],
            if (skipped.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('Düşülemeyenler', style: TextStyle(fontWeight: FontWeight.w600)),
              const Text('Bunları istersen Dolabım\'dan "Kullandım" ile kendin düşebilirsin.',
                  style: TextStyle(color: Colors.grey)),
              for (final k in skipped)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.help_outline),
                  title: Text('${k['name']}'),
                  subtitle: Text('${k['reason']}'),
                ),
            ],
            const SizedBox(height: 12),
            FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Tamam')),
          ],
        ),
      ),
    );
  }
}