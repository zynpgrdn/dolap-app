import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api_service.dart';
import '../pantry_api.dart';
import '../recipes_api.dart';
import '../theme.dart';
import '../widgets/food_art.dart';
import '../widgets/pattern_header.dart';
import '../widgets/product_art.dart';
import '../widgets/recipe_card.dart';
import '../widgets/sparkle.dart';
import 'pantry_screen.dart';

/// Tarif detayı (U16): türün çizimi, malzemelerde var / eksik işareti, numaralı adımlar,
/// alerjen uyarısı (H04) ve "Yaptım" (#17).
class RecipeDetailScreen extends StatefulWidget {
  final String recipeId;
  final String title; // detay yüklenene kadar göstermek için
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
      backgroundColor: AppColors.background,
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
    final goToPantry = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppColors.background,
      builder: (_) => _CookedResultSheet(result: result),
    );
    if (goToPantry == true && mounted) {
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PantryScreen()));
      if (mounted) await _load();
    }
  }

  Future<void> _openSource(String url) async {
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Bağlantı açılamadı')));
    }
  }

  void _favorite() {
    // U20 (favoriler backend'i) gelene kadar
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Favoriler yakında geliyor.')));
  }

  @override
  Widget build(BuildContext context) {
    final r = _recipe;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          _Header(
            course: r?['course'] as String?,
            onBack: () => Navigator.of(context).maybePop(),
            onFavorite: _favorite,
          ),
          Expanded(
            child: r != null
                ? _buildBody(r)
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            Text(_error!, textAlign: TextAlign.center),
                            TextButton(onPressed: _load, child: const Text('Tekrar dene')),
                          ]),
                        ),
                      )
                    : const Center(child: CircularProgressIndicator()),
          ),
        ],
      ),
      bottomNavigationBar: r == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
                child: FilledButton.icon(
                  onPressed: _cooking ? null : _cooked,
                  icon: _cooking
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.check),
                  label: Text(_cooking ? 'Düşülüyor…' : 'Yaptım'),
                ),
              ),
            ),
    );
  }

  Widget _buildBody(Map<String, dynamic> r) {
    final products = (r['products'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final lines = List<String>.from(r['ingredients'] ?? []);
    final steps = List<String>.from(r['instructions'] ?? []);
    final warnings = List<String>.from(r['warnings'] ?? []);
    final style = CourseStyle.of(r['course'] as String?);
    final label = courseLabel(r['course'] as String?);
    final servings = r['servings'];
    final subtitle = [
      if (label != null) label,
      if (servings != null) '$servings kişilik',
    ].join(', ');

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      children: [
        if (subtitle.isNotEmpty)
          Text(subtitle, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: style.ink)),
        Text(r['title'] ?? widget.title, style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 14),

        // --- Alerjen / diyet uyarısı (H04): tarif gösterilir ama kullanıcı uyarılır ---
        if (warnings.isNotEmpty) ...[
          _WarningCard(warnings: warnings),
          const SizedBox(height: 14),
        ],

        _IngredientsCard(lines: lines, products: products),
        const SizedBox(height: 18),

        if (steps.isNotEmpty) ...[
          const Text('Hazırlanışı', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.ink)),
          const SizedBox(height: 10),
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(color: AppColors.secondary, shape: BoxShape.circle),
                  child: Text('${i + 1}',
                      style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.ink)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(steps[i], style: const TextStyle(fontSize: 16, height: 23 / 16)),
                  ),
                ),
              ]),
            ),
        ],

        if (r['source_url'] != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => _openSource(r['source_url']),
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              child: const Text('Tarifin kaynağını aç'),
            ),
          ),
      ],
    );
  }
}

/// Sarı desenli üst bölüm: ortada türün büyük çizimi, solda geri, sağda kalp.
class _Header extends StatelessWidget {
  final String? course;
  final VoidCallback onBack;
  final VoidCallback onFavorite;
  const _Header({required this.course, required this.onBack, required this.onFavorite});

  @override
  Widget build(BuildContext context) {
    final style = CourseStyle.of(course);
    return PatternHeader(
      tone: HeaderTone.yellow,
      radius: 40,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
      child: SizedBox(
        height: 184,
        child: Stack(
          children: [
            Center(child: FoodArt(style.art, size: 164)),
            const Positioned(left: 72, top: 44, child: Sparkle(size: 22, color: Colors.white)),
            const Positioned(
              right: 70,
              top: 72,
              child: Sparkle(size: 15, color: AppColors.danger, delay: Duration(milliseconds: 800)),
            ),
            const Positioned(
              left: 62,
              top: 128,
              child: Sparkle(size: 13, color: Colors.white, delay: Duration(milliseconds: 1300)),
            ),
            Positioned(
              left: 0,
              top: 0,
              child: _RoundButton(tooltip: 'Geri', onTap: onBack, child: const Icon(Icons.arrow_back_ios_new, size: 22)),
            ),
            Positioned(
              right: 0,
              top: 0,
              child: _RoundButton(
                tooltip: 'Favorilere ekle',
                onTap: onFavorite,
                child: const Icon(Icons.favorite_border, color: AppColors.heart),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  final String tooltip;
  final VoidCallback onTap;
  final Widget child;
  const _RoundButton({required this.tooltip, required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Material(
          color: AppColors.surface,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 46,
              height: 46,
              child: IconTheme.merge(data: const IconThemeData(color: AppColors.ink), child: Center(child: child)),
            ),
          ),
        ),
      );
}

/// "I" → "ı", "İ" → "i", sonra küçük harf (Türkçe).
String _trLower(String s) => s.replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase();

/// Malzemeler kutusu: sitedeki satırlar, her birinin yanında var (yeşil tik) / eksik (turuncu artı).
/// Satır ile ürün eşleşmesi, ürün adının satırda geçmesine bakılarak yapılır; ürünü bulunamayan
/// satırda işaret yok. Hiçbir satıra oturmayan eksik ürünler de sonda ayrıca gösterilir.
class _IngredientsCard extends StatelessWidget {
  final List<String> lines;
  final List<Map<String, dynamic>> products;
  const _IngredientsCard({required this.lines, required this.products});

  static bool _has(Map<String, dynamic> p) => p['in_pantry'] == true;
  static bool _optional(Map<String, dynamic> p) => p['optional'] == true;

  /// Satırda adı geçen ürünlerden en uzun adlısı ("kuru soğan" > "soğan").
  Map<String, dynamic>? _productOf(String line) {
    final l = _trLower(line);
    Map<String, dynamic>? best;
    for (final p in products) {
      final name = _trLower((p['name'] ?? '').toString());
      if (name.isEmpty || !l.contains(name)) continue;
      if (best == null || name.length > (best['name'] as String).length) best = p;
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    // İsteğe bağlı malzemeler eksik sayılmaz
    final missing = products.where((p) => !_optional(p) && !_has(p)).toList();
    final shown = <String>{};
    final rows = <Widget>[];
    for (final line in lines) {
      final p = _productOf(line);
      if (p != null) shown.add(p['id'] as String);
      rows.add(_IngredientRow(
        text: line,
        state: p == null
            ? _Mark.none
            : _has(p)
                ? _Mark.have
                : _optional(p)
                    ? _Mark.optional
                    : _Mark.missing,
      ));
    }
    for (final p in missing.where((p) => !shown.contains(p['id']))) {
      rows.add(_IngredientRow(text: (p['name'] ?? '').toString(), state: _Mark.missing));
    }

    return Container(
      decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(22)),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Malzemeler',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.ink)),
              ),
              Text(
                missing.isEmpty ? 'Hepsi dolabında' : '${missing.length} eksik',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: missing.isEmpty ? AppColors.primaryDark : AppColors.warning,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ...rows,
        ],
      ),
    );
  }
}

enum _Mark { have, missing, optional, none }

class _IngredientRow extends StatelessWidget {
  final String text;
  final _Mark state;
  const _IngredientRow({required this.text, required this.state});

  @override
  Widget build(BuildContext context) {
    final Widget mark = switch (state) {
      _Mark.have => const _Dot(bg: AppColors.primary, fg: Colors.white, icon: Icons.check),
      _Mark.missing => const _Dot(bg: AppColors.warningSoft, fg: AppColors.warning, icon: Icons.add),
      _Mark.optional => const _Dot(bg: AppColors.surfaceWarm, fg: AppColors.inkSoft, icon: Icons.add),
      _Mark.none => const SizedBox(
          width: 26,
          child: Center(child: CircleAvatar(radius: 3, backgroundColor: AppColors.border)),
        ),
    };
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 42),
      child: Row(
        children: [
          mark,
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 16, color: AppColors.ink))),
          if (state == _Mark.missing)
            const Text('Eksik',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.warning)),
          if (state == _Mark.optional)
            const Text('İsteğe bağlı', style: TextStyle(fontSize: 13, color: AppColors.inkSoft)),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  final Color bg;
  final Color fg;
  final IconData icon;
  const _Dot({required this.bg, required this.fg, required this.icon});

  @override
  Widget build(BuildContext context) => Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
        child: Icon(icon, size: 16, color: fg),
      );
}

/// Tarif kullanıcının alerjenlerine ya da diyetine uymuyorsa gösterilen kırmızı kutu (H04).
class _WarningCard extends StatelessWidget {
  final List<String> warnings;
  const _WarningCard({required this.warnings});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.dangerSoft,
          border: Border.all(color: AppColors.danger),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.warning_amber_rounded, color: AppColors.dangerDark),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Tercihlerine uymuyor',
                  style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.dangerDark)),
              const SizedBox(height: 4),
              for (final w in warnings)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('•  $w', style: const TextStyle(color: AppColors.dangerDark)),
                ),
            ]),
          ),
        ]),
      );
}

/// "Afiyet olsun! Ne kadarını yaptın?": Yarım, Tam, 1,5, 2 kat, 3 kat; sonra "Dolabımdan düş".
class _PortionSheet extends StatefulWidget {
  const _PortionSheet();

  @override
  State<_PortionSheet> createState() => _PortionSheetState();
}

class _PortionSheetState extends State<_PortionSheet> {
  static const _options = <(String, double)>[
    ('Yarım', 0.5),
    ('Tam', 1),
    ('1,5', 1.5),
    ('2 kat', 2),
    ('3 kat', 3),
  ];
  double _portion = 1;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(
              height: 124,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  FoodArt('chef', size: 120),
                  Positioned(left: 62, top: 10, child: Sparkle(size: 22, color: AppColors.amber)),
                  Positioned(
                    right: 64,
                    top: 30,
                    child: Sparkle(size: 16, color: Color(0xFFF06C93), delay: Duration(milliseconds: 600)),
                  ),
                  Positioned(
                    left: 88,
                    top: 62,
                    child: Sparkle(size: 12, color: Color(0xFF7DBB4C), delay: Duration(milliseconds: 1200)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            const Text('Afiyet olsun!',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: AppColors.ink)),
            const SizedBox(height: 2),
            const Text('Ne kadarını yaptın? Dolabından o kadar düşelim.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: AppColors.inkSoft)),
            const SizedBox(height: 18),
            Row(
              children: [
                for (var i = 0; i < _options.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: _ChoiceButton(
                      label: _options[i].$1,
                      selected: _portion == _options[i].$2,
                      onTap: () => setState(() => _portion = _options[i].$2),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: () => Navigator.pop(context, _portion),
              child: const Text('Dolabımdan düş'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChoiceButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _ChoiceButton({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: selected ? AppColors.primaryDark : AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 46),
              child: Center(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : AppColors.ink,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

/// "Yaptım" sonucu: ne kadar kaldı, ne bitti, ne düşülemedi. true dönerse Dolabım açılır.
class _CookedResultSheet extends StatelessWidget {
  final Map<String, dynamic> result;
  const _CookedResultSheet({required this.result});

  static String _portionText(num? p) => switch (p) {
        0.5 => 'Yarım tarif kadar düştük',
        1 => 'Tam tarif kadar düştük',
        1.5 => 'Tarifin 1,5 katı kadar düştük',
        2 => 'Tarifin 2 katı kadar düştük',
        3 => 'Tarifin 3 katı kadar düştük',
        _ => 'Tarifteki ölçüler kadar düştük',
      };

  @override
  Widget build(BuildContext context) {
    final deducted = List<Map>.from(result['deducted'] ?? []);
    final finished = List<String>.from(result['finished'] ?? []);
    final skipped = List<Map>.from(result['skipped'] ?? []);
    final rows = [
      for (final d in deducted) ('${d['name']}', '${d['left_text']} kaldı', false),
      for (final f in finished) (f, 'Bitti', true),
    ];
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          children: [
            Row(
              children: [
                const FoodArt('fridge', size: 92),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Dolabın güncellendi',
                          style: TextStyle(fontSize: 26, height: 31 / 26, fontWeight: FontWeight.w800, color: AppColors.ink)),
                      Text(_portionText(result['portion'] as num?),
                          style: const TextStyle(fontSize: 15, color: AppColors.inkSoft)),
                    ],
                  ),
                ),
              ],
            ),
            if (rows.isNotEmpty) ...[
              const SizedBox(height: 18),
              Container(
                decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(20)),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Column(
                  children: [
                    for (final (name, right, done) in rows)
                      ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 56),
                        child: Row(
                          children: [
                            Container(
                              width: 46,
                              height: 46,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: done ? AppColors.dangerSoft : AppColors.warningSoft,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: ProductArt(name: name, size: 36),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(name,
                                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink)),
                            ),
                            Text(right,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: done ? FontWeight.w700 : FontWeight.w500,
                                  color: done ? AppColors.dangerDark : AppColors.inkSoft,
                                )),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
            if (finished.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text('Bitenler Dolabım\'daki "Bitenler" bölümüne taşındı.',
                  style: TextStyle(fontSize: 14, color: AppColors.inkSoft)),
            ],
            if (skipped.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text('Düşülemeyenler',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink)),
              const Text('Bunları istersen Dolabım\'dan "Kullandım" ile kendin düşebilirsin.',
                  style: TextStyle(fontSize: 14, color: AppColors.inkSoft)),
              for (final k in skipped)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('•  ${k['name']}: ${k['reason']}',
                      style: const TextStyle(fontSize: 15, color: AppColors.ink)),
                ),
            ],
            const SizedBox(height: 18),
            FilledButton(onPressed: () => Navigator.pop(context, false), child: const Text('Tamam')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Dolabıma bak')),
          ],
        ),
      ),
    );
  }
}
