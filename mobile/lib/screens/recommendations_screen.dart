import 'dart:async';

import 'package:flutter/material.dart';

import '../api_service.dart';
import '../pantry_api.dart';
import '../recipes_api.dart';
import '../theme.dart';
import '../widgets/food_art.dart';
import '../widgets/message_view.dart';
import '../widgets/pattern_header.dart';
import '../widgets/product_art.dart';
import '../widgets/recipe_card.dart';
import 'recipe_detail_screen.dart';

/// "Ne pişirsem?" (U08): dolaptakilerle yapılabilecek tarifler, üç modda (#12).
///  1. Günü yaklaşan: bozulmak üzere olan ürünleri kullanan tarifler önce
///  2. Malzeme seç: dolaptan seçilen bir ürünü kullanan tarifler
///  3. Yanına ne?: seçilen bir tarifin yanına uygun türde tarifler
class RecommendationsScreen extends StatelessWidget {
  /// Açılışta seçili sekme: 0 Günü yaklaşan, 1 Malzeme seç, 2 Yanına ne? (U05)
  final int initialTab;
  const RecommendationsScreen({super.key, this.initialTab = 0});

  static const _tabs = ['Günü yaklaşan', 'Malzeme seç', 'Yanına ne?'];

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: _tabs.length,
      initialIndex: initialTab,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Column(
          children: [
            PatternHeader(
              tone: HeaderTone.red,
              padding: const EdgeInsets.fromLTRB(8, 14, 20, 20),
              decorations: [
                Positioned(
                  right: 20,
                  top: MediaQuery.paddingOf(context).top + 8,
                  child: const FoodArt('main', size: 70),
                ),
              ],
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Geri',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.arrow_back_ios_new, size: 22),
                      ),
                      Text('Ne pişirsem?', style: Theme.of(context).textTheme.headlineMedium),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Padding(
                    padding: EdgeInsets.only(left: 12),
                    child: _Segments(labels: _tabs),
                  ),
                ],
              ),
            ),
            const Expanded(
              child: TabBarView(
                children: [
                  _ExpiringTab(),
                  _IngredientTab(),
                  _SideTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Üst bölümdeki beyaz kutu içinde üç sekme; seçili olan sarı.
class _Segments extends StatelessWidget {
  final List<String> labels;
  const _Segments({required this.labels});

  @override
  Widget build(BuildContext context) {
    final controller = DefaultTabController.of(context);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(18)),
        child: Row(
          children: [
            for (var i = 0; i < labels.length; i++) ...[
              if (i > 0) const SizedBox(width: 4),
              Expanded(
                child: Semantics(
                  selected: controller.index == i,
                  button: true,
                  child: Material(
                    color: controller.index == i ? AppColors.secondary : AppColors.surface,
                    borderRadius: BorderRadius.circular(14),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => controller.animateTo(i),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 46),
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                            child: Text(
                              labels[i],
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 14,
                                height: 17 / 14,
                                fontWeight: FontWeight.w700,
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------- 1. Günü yaklaşan ----------------

class _ExpiringTab extends StatelessWidget {
  const _ExpiringTab();

  @override
  Widget build(BuildContext context) {
    return _RecommendationList(
      load: () => RecipesApi.recommendations('expiring'),
      showExpiry: true,
      emptyText: 'Dolabındaki ürünlerle yapılabilecek ya da en fazla 3 malzemesi eksik tarif bulunamadı.\n'
          'Dolabına birkaç ürün daha eklemeyi dene.',
    );
  }
}

// ---------------- 2. Malzeme seç ----------------

class _IngredientTab extends StatefulWidget {
  const _IngredientTab();

  @override
  State<_IngredientTab> createState() => _IngredientTabState();
}

class _IngredientTabState extends State<_IngredientTab> with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>> _pantry = [];
  Map<String, dynamic>? _selected;
  bool _loading = true;
  String? _error;

  @override
  bool get wantKeepAlive => true; // sekme değişince seçim kaybolmasın

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await PantryApi.pantry();
      // Aynı üründen iki kayıt varsa bir kez göster; süresi geçmişler öneride sayılmıyor
      final seen = <String>{};
      final unique = items
          .where((i) => i['expired'] != true && i['finished'] != true && seen.add(i['product_id']))
          .toList();
      if (mounted) setState(() => _pantry = unique);
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return MessageView.error(text: _error!, onRetry: _load);
    if (_pantry.isEmpty) {
      return const MessageView(
        icon: Icons.kitchen,
        text: 'Dolabın boş.\nÖnce Dolabım\'dan ürün ekle.',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 18, 20, 10),
          child: Text('Hangisini kullanalım?',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink)),
        ),
        SizedBox(
          height: 92,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: _pantry.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final item = _pantry[i];
              final on = _selected?['product_id'] == item['product_id'];
              return _IngredientTile(
                item: item,
                selected: on,
                onTap: () => setState(() => _selected = item),
              );
            },
          ),
        ),
        Expanded(
          child: _selected == null
              ? const MessageView(icon: Icons.touch_app, text: 'Yukarıdan bir malzeme seç.')
              : _RecommendationList(
                  // Seçim değişince liste baştan yüklensin
                  key: ValueKey(_selected!['product_id']),
                  load: () => RecipesApi.recommendations('ingredient', productId: _selected!['product_id']),
                  emptyText: '${_selected!['name']} ile dolabındakilerle '
                      'yapılabilecek tarif bulunamadı.',
                ),
        ),
      ],
    );
  }
}

class _IngredientTile extends StatelessWidget {
  final Map<String, dynamic> item;
  final bool selected;
  final VoidCallback onTap;
  const _IngredientTile({required this.item, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final name = (item['name'] ?? '').toString();
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: selected ? AppColors.primary : AppColors.surface, width: 3),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 84,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ProductArt(name: name, category: item['category'] as String?, size: 46),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------- 3. Yanına ne? ----------------

class _SideTab extends StatefulWidget {
  const _SideTab();

  @override
  State<_SideTab> createState() => _SideTabState();
}

class _SideTabState extends State<_SideTab> with AutomaticKeepAliveClientMixin {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _results = [];
  Map<String, dynamic>? _selected;
  bool _searching = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _onSearchChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () => _search(text.trim()));
  }

  Future<void> _search(String q) async {
    if (q.length < 2) {
      setState(() => _results = []);
      return;
    }
    setState(() => _searching = true);
    try {
      final data = await RecipesApi.list(q: q, limit: 10);
      if (!mounted || q != _searchCtrl.text.trim()) return;
      setState(() => _results =
          (data['items'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList());
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorMessage(e))));
      }
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final selected = _selected;
    if (selected != null) {
      final style = CourseStyle.of(selected['course'] as String?);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
            child: Container(
              decoration: BoxDecoration(color: style.background, borderRadius: BorderRadius.circular(20)),
              padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
              child: Row(
                children: [
                  FoodArt(style.art, size: 56),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Ana yemeğin', style: TextStyle(fontSize: 13, color: AppColors.inkMuted)),
                        Text(
                          selected['title'] ?? '',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.ink),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _selected = null),
                    style: TextButton.styleFrom(
                      backgroundColor: AppColors.surface,
                      foregroundColor: AppColors.primaryDark,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    child: const Text('Değiştir'),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: _RecommendationList(
              key: ValueKey(selected['id']),
              load: () => RecipesApi.recommendations('side', recipeId: selected['id']),
              emptyText: 'Dolabındakilerle bu tarifin yanına yapılabilecek bir şey bulunamadı.',
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
          child: TextField(
            controller: _searchCtrl,
            onChanged: _onSearchChanged,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              hintText: 'Ne yapıyorsun? (ör. kuru fasulye)',
              prefixIcon: Icon(Icons.search, color: AppColors.inkSoft),
            ),
          ),
        ),
        if (_searching) const LinearProgressIndicator(),
        Expanded(
          child: _results.isEmpty
              ? const MessageView(
                  icon: Icons.restaurant_menu,
                  text: 'Yapacağın yemeği ara ve seç.\nYanına uygun çorba, salata, pilav… önerelim.',
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  itemCount: _results.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final r = _results[i];
                    final label = courseLabel(r['course'] as String?);
                    return Material(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        leading: CourseArt(r['course'] as String?, size: 44),
                        title: Text(r['title'] ?? '',
                            style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink)),
                        subtitle: label == null ? null : Text(label),
                        onTap: () {
                          FocusScope.of(context).unfocus();
                          setState(() => _selected = r);
                        },
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

// ---------------- Ortak parçalar ----------------

/// Öneri listesi: yükler, boşsa açıklama, hata varsa "Tekrar dene" gösterir.
/// İki bölüm: "Şimdi yapabilirsin" (hepsi dolapta) ve "Birkaç malzeme eksik" (en fazla 3).
class _RecommendationList extends StatefulWidget {
  final Future<Map<String, dynamic>> Function() load;
  final String emptyText;

  /// Kartta "Domates · yarın son gün" satırı gösterilsin mi (Günü yaklaşan sekmesi).
  final bool showExpiry;
  const _RecommendationList({super.key, required this.load, required this.emptyText, this.showExpiry = false});

  @override
  State<_RecommendationList> createState() => _RecommendationListState();
}

class _RecommendationListState extends State<_RecommendationList>
    with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>>? _items;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    setState(() {
      _items = null;
      _error = null;
    });
    try {
      final data = await widget.load();
      if (!mounted) return;
      setState(() => _items =
          (data['items'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList());
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final items = _items;
    if (_error != null) return MessageView.error(text: _error!, onRetry: _fetch);
    if (items == null) return const Center(child: CircularProgressIndicator());
    if (items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _fetch,
        child: ListView(children: [
          const SizedBox(height: 80),
          MessageView(icon: Icons.search_off, text: widget.emptyText),
        ]),
      );
    }
    // #23: iki bölüm. Backend önce eksiksizleri, sonra eksiklileri gönderiyor.
    final complete = items.where((r) => _missingOf(r).isEmpty).toList();
    final partial = items.where((r) => _missingOf(r).isNotEmpty).toList();
    return RefreshIndicator(
      onRefresh: _fetch,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
        children: [
          _SectionHeader('Şimdi yapabilirsin (${complete.length})'),
          if (complete.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: Text(
                'Dolabındakilerle tamamen yapılabilecek tarif yok. Aşağıdakilerde birkaç malzeme eksik.',
                style: TextStyle(color: AppColors.inkSoft),
              ),
            ),
          for (final r in complete) ...[
            _RecommendationCard(recipe: r, showExpiry: widget.showExpiry),
            const SizedBox(height: 10),
          ],
          if (partial.isNotEmpty) ...[
            const SizedBox(height: 8),
            _SectionHeader('Birkaç malzeme eksik (${partial.length})'),
            for (final r in partial) ...[
              _RecommendationCard(recipe: r, showExpiry: widget.showExpiry),
              const SizedBox(height: 10),
            ],
          ],
        ],
      ),
    );
  }
}

/// Tarifin eksik malzemeleri (#23): [{id, name}], hepsi dolaptaysa boş.
List<Map<String, dynamic>> _missingOf(Map<String, dynamic> recipe) =>
    (recipe['missing'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

class _SectionHeader extends StatelessWidget {
  final String text;
  const _SectionHeader(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(text, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.ink)),
      );
}

class _RecommendationCard extends StatelessWidget {
  final Map<String, dynamic> recipe;
  final bool showExpiry;
  const _RecommendationCard({required this.recipe, this.showExpiry = false});

  /// "Süt · yarın son gün" gibi: tarifte kullanılan, SKT'si en yakın ürün.
  String? _expiryHint() {
    final name = recipe['soonest_product'] as String?;
    final days = recipe['soonest_days'] as int?;
    if (name == null) return null;
    if (days == null) return 'Dolabındaki $name ile';
    if (days <= 0) return '$name · bugün son gün';
    if (days == 1) return '$name · yarın son gün';
    return '$name · $days gün kaldı';
  }

  Color _expiryColor() {
    final days = recipe['soonest_days'] as int?;
    if (days == null) return AppColors.inkSoft;
    if (days <= 0) return AppColors.danger;
    if (days <= 2) return AppColors.warning;
    return AppColors.primaryDark;
  }

  @override
  Widget build(BuildContext context) => RecipeCard.fromMap(
        recipe,
        withStock: true, // eksik yoksa "Hepsi dolabında"
        hint: showExpiry ? _expiryHint() : null,
        hintColor: _expiryColor(),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => RecipeDetailScreen(recipeId: recipe['id'], title: recipe['title'] ?? ''),
        )),
      );
}
