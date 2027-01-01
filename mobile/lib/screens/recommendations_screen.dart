import 'dart:async';

import 'package:flutter/material.dart';

import '../api_service.dart';
import '../pantry_api.dart';
import '../recipes_api.dart';
import 'recipe_detail_screen.dart';
import 'recipes_screen.dart';

/// Tarif türlerinin ekrandaki adları (backend courses.py → COURSES ile aynı).
const Map<String, String> kCourseNames = {
  'main': 'Ana yemek',
  'soup': 'Çorba',
  'salad': 'Salata',
  'side': 'Pilav / Makarna',
  'meze': 'Meze / Zeytinyağlı',
  'pastry': 'Hamur işi',
  'dessert': 'Tatlı',
  'breakfast': 'Kahvaltılık',
  'drink': 'İçecek',
  'basics': 'Ev yapımı temel',
};

/// "Ne pişirsem?": dolaptakilerle yapılabilecek tarifler, üç modda (#12).
///  1. SKT'si yaklaşanlar: bozulmak üzere olan ürünleri kullanan tarifler önce
///  2. Malzemeye göre: dolaptan seçilen bir ürünü kullanan tarifler
///  3. Yanına ne yapsam: seçilen bir tarifin yanına uygun türde tarifler
class RecommendationsScreen extends StatelessWidget {
  const RecommendationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Ne pişirsem?'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'SKT yaklaşan'),
              Tab(text: 'Malzemeye göre'),
              Tab(text: 'Yanına ne?'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _ExpiringTab(),
            _IngredientTab(),
            _SideTab(),
          ],
        ),
      ),
    );
  }
}

// ---------------- 1. SKT'si yaklaşanlar ----------------

class _ExpiringTab extends StatelessWidget {
  const _ExpiringTab();

  @override
  Widget build(BuildContext context) {
    return _RecommendationList(
      load: () => RecipesApi.recommendations('expiring'),
      emptyText: 'Dolabındaki ürünlerle yapılabilecek ya da en fazla 3 malzemesi eksik tarif bulunamadı.\n'
          'Dolabına birkaç ürün daha eklemeyi dene.',
    );
  }
}

// ---------------- 2. Malzemeye göre ----------------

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
          .where((i) =>
      i['expired'] != true &&
          i['finished'] != true &&
          seen.add(i['product_id']))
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
    if (_error != null) return _Message(icon: Icons.cloud_off, text: _error!, onRetry: _load);
    if (_pantry.isEmpty) {
      return const _Message(
        icon: Icons.kitchen,
        text: 'Dolabın boş.\nÖnce Dolabım\'dan ürün ekle.',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text('Hangi malzemeyi kullanmak istiyorsun?',
              style: Theme.of(context).textTheme.titleSmall),
        ),
        SizedBox(
          height: 56,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            children: [
              for (final item in _pantry)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ChoiceChip(
                    label: Text(item['name']),
                    selected: _selected?['product_id'] == item['product_id'],
                    onSelected: (_) => setState(() => _selected = item),
                  ),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _selected == null
              ? const _Message(icon: Icons.touch_app, text: 'Yukarıdan bir malzeme seç.')
              : _RecommendationList(
                  // Seçim değişince liste baştan yüklensin
                  key: ValueKey(_selected!['product_id']),
                  load: () => RecipesApi.recommendations('ingredient',
                      productId: _selected!['product_id']),
                  emptyText: '${_selected!['name']} ile dolabındakilerle '
                      'yapılabilecek tarif bulunamadı.',
                ),
        ),
      ],
    );
  }
}

// ---------------- 3. Yanına ne yapsam ----------------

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
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: const Icon(Icons.restaurant),
            title: Text(selected['title'] ?? ''),
            subtitle: const Text('Bunun yanına yapabileceklerin'),
            trailing: TextButton(
              onPressed: () => setState(() => _selected = null),
              child: const Text('Değiştir'),
            ),
          ),
          const Divider(height: 1),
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
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            controller: _searchCtrl,
            onChanged: _onSearchChanged,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              hintText: 'Ne yapıyorsun? (ör. kuru fasulye)',
              prefixIcon: Icon(Icons.search),
            ),
          ),
        ),
        if (_searching) const LinearProgressIndicator(),
        Expanded(
          child: _results.isEmpty
              ? const _Message(
                  icon: Icons.restaurant_menu,
                  text: 'Yapacağın yemeği ara ve seç.\nYanına uygun çorba, salata, pilav… önerelim.',
                )
              : ListView.builder(
                  itemCount: _results.length,
                  itemBuilder: (context, i) {
                    final r = _results[i];
                    return ListTile(
                      leading: const Icon(Icons.restaurant),
                      title: Text(r['title'] ?? ''),
                      onTap: () {
                        FocusScope.of(context).unfocus();
                        setState(() => _selected = r);
                      },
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
class _RecommendationList extends StatefulWidget {
  final Future<Map<String, dynamic>> Function() load;
  final String emptyText;
  const _RecommendationList({super.key, required this.load, required this.emptyText});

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
    if (_error != null) return _Message(icon: Icons.info_outline, text: _error!, onRetry: _fetch);
    if (items == null) return const Center(child: CircularProgressIndicator());
    if (items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _fetch,
        child: ListView(children: [
          const SizedBox(height: 80),
          _Message(icon: Icons.search_off, text: widget.emptyText),
        ]),
      );
    }
    // #23: iki bölüm. Backend önce eksiksizleri, sonra eksiklileri gönderiyor.
    final complete = items.where((r) => _missingOf(r).isEmpty).toList();
    final partial = items.where((r) => _missingOf(r).isNotEmpty).toList();
    return RefreshIndicator(
      onRefresh: _fetch,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _SectionHeader(icon: Icons.check_circle, text: 'Tüm malzemeler dolapta (${complete.length})'),
          if (complete.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: Text(
                'Dolabındakilerle tamamen yapılabilecek tarif yok. Aşağıdakilerde birkaç malzeme eksik.',
                style: TextStyle(color: Colors.grey),
              ),
            ),
          for (final r in complete) ...[
            _RecommendationCard(recipe: r),
            const SizedBox(height: 10),
          ],
          if (partial.isNotEmpty) ...[
            const SizedBox(height: 8),
            _SectionHeader(
                icon: Icons.shopping_basket_outlined, text: 'En fazla 3 eksik (${partial.length})'),
            for (final r in partial) ...[
              _RecommendationCard(recipe: r),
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
  final IconData icon;
  final String text;
  const _SectionHeader({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 6),
          Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ]),
      );
}

class _RecommendationCard extends StatelessWidget {
  final Map<String, dynamic> recipe;
  const _RecommendationCard({required this.recipe});

  /// "Süt · 1 gün kaldı" gibi: tarifte kullanılan, SKT'si en yakın ürün.
  String? _expiryHint() {
    final name = recipe['soonest_product'] as String?;
    final days = recipe['soonest_days'] as int?;
    if (name == null) return null;
    if (days == null) return 'Dolabındaki $name ile';
    if (days == 0) return '$name · bugün son gün';
    if (days == 1) return '$name · yarın son gün';
    return '$name · $days gün kaldı';
  }

  Color _expiryColor() {
    final days = recipe['soonest_days'] as int?;
    if (days == null) return Colors.grey;
    if (days <= 2) return const Color(0xFFF57C00); // pantry_api ile aynı turuncu
    return const Color(0xFF388E3C);
  }

  @override
  Widget build(BuildContext context) {
    final hint = _expiryHint();
    final course = kCourseNames[recipe['course']];
    final missing = _missingOf(recipe);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => RecipeDetailScreen(recipeId: recipe['id'], title: recipe['title'] ?? ''),
        )),
        child: Row(
          children: [
            RecipeImage(url: recipe['image'] as String?, width: 96, height: 96),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      recipe['title'] ?? '',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                    ),
                    if (course != null) ...[
                      const SizedBox(height: 2),
                      Text(course, style: const TextStyle(color: Colors.grey)),
                    ],
                    if (hint != null) ...[
                      const SizedBox(height: 4),
                      Row(children: [
                        Icon(Icons.schedule, size: 16, color: _expiryColor()),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            hint,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: _expiryColor(), fontWeight: FontWeight.w600),
                          ),
                        ),
                      ]),
                    ],
                    if (missing.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(children: [
                        const Icon(Icons.shopping_basket_outlined, size: 16, color: Colors.redAccent),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            'Eksik: ${missing.map((m) => m['name']).join(', ')}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.redAccent),
                          ),
                        ),
                      ]),
                    ],
                  ],
                ),
              ),
            ),
            const Icon(Icons.chevron_right, color: Colors.grey),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}

/// Ortada ikon + açıklama (+ isteğe bağlı "Tekrar dene").
class _Message extends StatelessWidget {
  final IconData icon;
  final String text;
  final VoidCallback? onRetry;
  const _Message({required this.icon, required this.text, this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: Colors.grey),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center),
            if (onRetry != null) ...[
              const SizedBox(height: 8),
              TextButton(onPressed: onRetry, child: const Text('Tekrar dene')),
            ],
          ],
        ),
      ),
    );
  }
}
