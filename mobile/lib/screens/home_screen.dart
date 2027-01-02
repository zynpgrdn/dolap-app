import 'package:flutter/material.dart';

import '../api_service.dart';
import '../pantry_api.dart';
import '../recipes_api.dart';
import '../widgets/recipe_card.dart';
import 'catalog_screen.dart';
import 'pantry_screen.dart';
import 'recipe_detail_screen.dart';
import 'recommendations_screen.dart';

/// Ana sayfa (U05): desenli üst bölüm, "Ne pişirsem?" kartı, "Önce bunları kullan",
/// "Nasıl seçelim?". Günün menüsü takvimi ayrı iş (U17).
class HomeScreen extends StatefulWidget {
  final Map<String, dynamic> user;
  final void Function(int)? onGoToTab;
  const HomeScreen({super.key, required this.user, this.onGoToTab});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

// Tasarım panosundaki renkler. U02'de AppColors'a taşınacak.
const _cream = Color(0xFFFFF9EC);
const _green = Color(0xFF2E7D32);
const _darkGreen = Color(0xFF1F5F24);
const _yellow = Color(0xFFFFD34D);
const _ink = Color(0xFF1B211A);
const _muted = Color(0xFF586156);

/// Ana sayfada en fazla kaç ürün gösterilir; gerisi için Dolabım'a yönlendirilir.
const _maxUseFirst = 3;

class _HomeScreenState extends State<HomeScreen> {
  List<Map<String, dynamic>> _alerts = [];
  bool _loadingAlerts = true;
  String? _alertsError;

  List<Map<String, dynamic>> _ideas = [];
  int _ideaIndex = 0;
  bool _loadingIdeas = true;
  String? _ideasError;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() => Future.wait([_loadAlerts(), _loadIdeas()]);

  Future<void> _loadAlerts() async {
    setState(() => _alertsError = null);
    try {
      final alerts = await PantryApi.alerts();
      if (!mounted) return;
      // Süresi geçenler önce, sonra günü en az kalan
      final items = [...alerts['expired']!, ...alerts['expiring_soon']!]
        ..sort((a, b) => ((a['days_left'] as int?) ?? 999).compareTo((b['days_left'] as int?) ?? 999));
      setState(() => _alerts = items);
    } catch (e) {
      if (mounted) setState(() => _alertsError = errorMessage(e));
    } finally {
      if (mounted) setState(() => _loadingAlerts = false);
    }
  }

  Future<void> _loadIdeas() async {
    setState(() => _ideasError = null);
    try {
      final data = await RecipesApi.recommendations('expiring');
      if (!mounted) return;
      final items = (data['items'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .take(10)
          .toList();
      setState(() {
        _ideas = items;
        _ideaIndex = 0;
      });
    } catch (e) {
      if (mounted) setState(() => _ideasError = errorMessage(e));
    } finally {
      if (mounted) setState(() => _loadingIdeas = false);
    }
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    if (mounted) await _refresh();
  }

  void _goToPantry() =>
      widget.onGoToTab != null ? widget.onGoToTab!(1) : _open(const PantryScreen());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _cream,
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            _Header(
              firstName: (widget.user['first_name'] ?? '').toString(),
              onProfile: widget.onGoToTab == null ? null : () => widget.onGoToTab!(4),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SectionTitle(
                    'Ne pişirsem?',
                    action: TextButton(
                      onPressed: () => _open(const RecommendationsScreen()),
                      style: TextButton.styleFrom(foregroundColor: _darkGreen),
                      child: const Text('Tümü', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                  _buildIdea(),
                  const SizedBox(height: 24),
                  _SectionTitle(
                    'Önce bunları kullan',
                    action: TextButton(
                      onPressed: () => _open(const CatalogScreen()),
                      style: TextButton.styleFrom(foregroundColor: _darkGreen),
                      child: const Text('Ürün ekle', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                  _buildUseFirst(),
                  const SizedBox(height: 24),
                  const _SectionTitle('Nasıl seçelim?'),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _ChooseTile(
                          title: 'Malzeme seç',
                          subtitle: 'onunla ne olur?',
                          color: const Color(0xFFDDEFCB),
                          icon: Icons.eco,
                          onTap: () => _open(const RecommendationsScreen(initialTab: 1)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _ChooseTile(
                          title: 'Yanına ne?',
                          subtitle: 'ana yemeği söyle',
                          color: const Color(0xFFCFE8F3),
                          icon: Icons.rice_bowl,
                          onTap: () => _open(const RecommendationsScreen(initialTab: 2)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- "Ne pişirsem?" kartı ----------

  Widget _buildIdea() {
    if (_loadingIdeas) return const _BoxLoading(height: 100);
    if (_ideasError != null) {
      return _InfoBox(
        icon: Icons.cloud_off,
        text: _ideasError!,
        actionLabel: 'Tekrar dene',
        onAction: _loadIdeas,
      );
    }
    if (_ideas.isEmpty) {
      return _InfoBox(
        icon: Icons.kitchen,
        text: 'Dolabına birkaç ürün ekle, sana ne pişireceğini söyleyelim.',
        actionLabel: 'Ürün ekle',
        onAction: () => _open(const CatalogScreen()),
      );
    }
    final recipe = _ideas[_ideaIndex % _ideas.length];
    return _IdeaCard(
      recipe: recipe,
      canChange: _ideas.length > 1,
      onNext: () => setState(() => _ideaIndex++),
      onTap: () => _open(RecipeDetailScreen(recipeId: recipe['id'], title: recipe['title'] ?? '')),
    );
  }

  // ---------- "Önce bunları kullan" ----------

  Widget _buildUseFirst() {
    if (_loadingAlerts) return const _BoxLoading(height: 96);
    if (_alertsError != null) {
      return _InfoBox(
        icon: Icons.cloud_off,
        text: _alertsError!,
        actionLabel: 'Tekrar dene',
        onAction: _loadAlerts,
      );
    }
    if (_alerts.isEmpty) {
      return const _InfoBox(
        icon: Icons.check_circle,
        iconColor: _green,
        text: 'Her şey yolunda\nSKT\'si yaklaşan ürünün yok.',
      );
    }
    final shown = _alerts.take(_maxUseFirst).toList();
    final rest = _alerts.length - shown.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < _maxUseFirst; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(
                child: i < shown.length
                    ? _UseFirstTile(item: shown[i], onTap: _goToPantry)
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
        if (rest > 0)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _goToPantry,
              style: TextButton.styleFrom(foregroundColor: _darkGreen),
              child: Text('+$rest ürün daha · Dolabım\'a git',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
      ],
    );
  }
}

// ---------------- Parçalar ----------------

/// Yeşil üst bölüm. Desen ve pırıltı çizimleri U02'de gelecek; şimdilik düz renk ve yıldız ikonları.
class _Header extends StatelessWidget {
  final String firstName;
  final VoidCallback? onProfile;
  const _Header({required this.firstName, this.onProfile});

  @override
  Widget build(BuildContext context) {
    final initial = firstName.isEmpty ? '?' : firstName.characters.first.toUpperCase();
    return Container(
      decoration: const BoxDecoration(
        color: _green,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(36)),
      ),
      padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 20, 20, 28),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          const Positioned(right: 64, top: -6, child: Icon(Icons.auto_awesome, color: _yellow, size: 20)),
          const Positioned(right: 90, top: 22, child: Icon(Icons.auto_awesome, color: Colors.white, size: 12)),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      firstName.isEmpty ? 'Merhaba' : 'Merhaba $firstName',
                      style: const TextStyle(color: Colors.white, fontSize: 15),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Bugün ne pişirsek?',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 28,
                        height: 1.2,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ],
                ),
              ),
              Semantics(
                button: onProfile != null,
                label: 'Profil',
                child: InkWell(
                  onTap: onProfile,
                  customBorder: const CircleBorder(),
                  child: CircleAvatar(
                    radius: 22,
                    backgroundColor: _yellow,
                    child: Text(
                      initial,
                      style: const TextStyle(color: Color(0xFF1F4A12), fontSize: 17, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  final Widget? action;
  const _SectionTitle(this.text, {this.action});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          children: [
            Expanded(
              child: Text(text, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: _ink)),
            ),
            if (action != null) action!,
          ],
        ),
      );
}

/// Değişen öneri kartı: türün rengi, neden bu tarif, tarifin adı, eksik bilgisi, "Başka öner".
class _IdeaCard extends StatelessWidget {
  final Map<String, dynamic> recipe;
  final bool canChange;
  final VoidCallback onNext;
  final VoidCallback onTap;
  const _IdeaCard({required this.recipe, required this.canChange, required this.onNext, required this.onTap});

  String? _reason() {
    final name = recipe['soonest_product'] as String?;
    final days = recipe['soonest_days'] as int?;
    if (name == null) return null;
    if (days == null) return 'Dolabındaki $name ile';
    if (days <= 0) return '$name bugün son gün';
    if (days == 1) return '$name yarın son gün';
    return '$name · $days gün kaldı';
  }

  @override
  Widget build(BuildContext context) {
    final style = kCourses[recipe['course']] ?? kUnknownCourse;
    final missing = (recipe['missing'] as List? ?? const []).map((m) => m is Map ? '${m['name']}' : '$m').toList();
    final reason = _reason();
    return Material(
      color: style.background,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              SizedBox(
                width: 76,
                height: 76,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Icon(style.icon, key: ValueKey(recipe['id']), size: 56, color: style.ink),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (reason != null)
                      Text(reason,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: style.ink)),
                    const SizedBox(height: 3),
                    Text(
                      recipe['title'] ?? '',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 18, height: 1.2, fontWeight: FontWeight.w800, color: _ink),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      missing.isEmpty ? 'Hepsi dolabında' : 'Eksik: ${missing.join(', ')}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, color: Color(0xFF3B433A)),
                    ),
                  ],
                ),
              ),
              if (canChange)
                IconButton(
                  tooltip: 'Başka öner',
                  onPressed: onNext,
                  style: IconButton.styleFrom(backgroundColor: Colors.white, foregroundColor: _ink),
                  icon: const Icon(Icons.refresh),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ürün türünün simgesi. Ürün çizimleri U02/U06'da gelecek; çizimi olmayan üründe emoji kalır.
const Map<String, String> _categoryEmoji = {
  'meat': '\u{1F357}', 'chicken': '\u{1F357}', 'red-meat': '\u{1F969}', 'seafood': '\u{1F41F}',
  'dairy': '\u{1F95B}', 'cheese': '\u{1F9C0}', 'plant-milk': '\u{1F95B}', 'breakfast': '\u{1F373}',
  'vegetables': '\u{1F955}', 'greens': '\u{1F96C}', 'fruits': '\u{1F34E}', 'grains': '\u{1F33E}',
  'bakery': '\u{1F35E}', 'nuts': '\u{1F95C}', 'oils': '\u{1FAD2}', 'spices': '\u{1F336}\u{FE0F}',
  'sauces': '\u{1F96B}', 'baking': '\u{1F9C1}', 'drinks': '\u{1F964}',
};

class _UseFirstTile extends StatelessWidget {
  final Map<String, dynamic> item;
  final VoidCallback onTap;
  const _UseFirstTile({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final days = item['days_left'] as int?;
    final urgent = item['expired'] == true || (days != null && days <= 0);
    final bg = urgent ? const Color(0xFFFFDCD3) : const Color(0xFFFFE9B5);
    final fg = urgent ? const Color(0xFFA8240F) : const Color(0xFF8A4300);
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 12),
          child: Column(
            children: [
              Text(_categoryEmoji[item['category']] ?? '\u{1F9FA}', style: const TextStyle(fontSize: 34)),
              const SizedBox(height: 4),
              Text(
                item['name'] ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _ink),
              ),
              const SizedBox(height: 2),
              Text(
                expiryText(item),
                maxLines: 2,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChooseTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final Color color;
  final IconData icon;
  final VoidCallback onTap;
  const _ChooseTile({
    required this.title,
    required this.subtitle,
    required this.color,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Material(
        color: color,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 84),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _ink)),
                        Text(subtitle, style: const TextStyle(fontSize: 13, color: Color(0xFF454E43))),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(icon, size: 36, color: _darkGreen),
                ],
              ),
            ),
          ),
        ),
      );
}

/// Kutunun içinde açıklama (+ isteğe bağlı düğme): boş, hata ya da "her şey yolunda".
class _InfoBox extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;
  const _InfoBox({
    required this.icon,
    required this.text,
    this.iconColor = _muted,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        child: Row(
          children: [
            Icon(icon, color: iconColor),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 14, color: _ink))),
            if (actionLabel != null)
              TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(foregroundColor: _darkGreen),
                child: Text(actionLabel!, style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
          ],
        ),
      );
}

class _BoxLoading extends StatelessWidget {
  final double height;
  const _BoxLoading({required this.height});

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
        child: const Center(child: CircularProgressIndicator()),
      );
}
