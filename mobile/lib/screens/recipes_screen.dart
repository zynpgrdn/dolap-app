import 'dart:async';

import 'package:flutter/material.dart';

import '../api_service.dart';
import '../recipes_api.dart';
import '../theme.dart';
import '../widgets/food_art.dart';
import '../widgets/message_view.dart';
import '../widgets/pattern_header.dart';
import '../widgets/recipe_card.dart';

import 'recipe_detail_screen.dart';

/// "Tarifler" sekmesi (U07): sarı desenli üst bölümde arama, tür sekmeleri,
/// "Sadece dolabımdakilerle" düğmesi ve aşağı kaydırdıkça yüklenen liste (#6).
class RecipesScreen extends StatefulWidget {
  const RecipesScreen({super.key});

  @override
  State<RecipesScreen> createState() => _RecipesScreenState();
}

class _RecipesScreenState extends State<RecipesScreen> {
  static const _pageSize = 20;

  final _scroll = ScrollController();
  final _searchCtrl = TextEditingController();
  Timer? _debounce;

  final List<Map<String, dynamic>> _items = [];
  String _query = '';
  String? _course; // null: Hepsi
  bool _ownedOnly = false;
  int _page = 0;
  bool _hasMore = true;
  bool _loading = false;
  String? _error;

  /// Şu anki süzgeç; istek sürerken değişirse gelen sonuç atılır.
  String get _filterKey => '$_query|$_course|$_ownedOnly';

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _loadMore();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _searchCtrl.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  /// Listenin sonuna 300 px kala bir sonraki sayfayı iste.
  void _onScroll() {
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) {
      _loadMore();
    }
  }

  Future<void> _loadMore() async {
    if (_loading || !_hasMore) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final key = _filterKey;
    try {
      final data = await RecipesApi.list(
        q: _query,
        page: _page + 1,
        limit: _pageSize,
        course: _course,
        ownedOnly: _ownedOnly,
      );
      if (!mounted || key != _filterKey) return;
      setState(() {
        _items.addAll((data['items'] as List).map((e) => Map<String, dynamic>.from(e as Map)));
        _page = data['page'] as int;
        _hasMore = data['has_more'] as bool;
      });
    } catch (e) {
      if (mounted && key == _filterKey) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Süzgeç değişince listeyi baştan yükle.
  void _restart(void Function() change) {
    setState(() {
      change();
      _items.clear();
      _page = 0;
      _hasMore = true;
      _loading = false;
      _error = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _loadMore();
  }

  /// Her tuşta istek atmamak için yazmayı bıraktıktan 400 ms sonra ara.
  void _onSearchChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (text.trim() == _query) return;
      _restart(() => _query = text.trim());
    });
  }

  void _openDetail(Map<String, dynamic> recipe) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => RecipeDetailScreen(recipeId: recipe['id'], title: recipe['title'] ?? ''),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          PatternHeader(
            tone: HeaderTone.yellow,
            padding: const EdgeInsets.fromLTRB(20, 26, 20, 22),
            decorations: [
              Positioned(
                right: 20,
                top: MediaQuery.paddingOf(context).top + 10,
                child: const FoodArt('salad', size: 62),
              ),
            ],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Tarifler', style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 16),
                TextField(
                  controller: _searchCtrl,
                  onChanged: _onSearchChanged,
                  textInputAction: TextInputAction.search,
                  style: const TextStyle(color: AppColors.ink, fontWeight: FontWeight.w500),
                  decoration: const InputDecoration(
                    hintText: 'Tarif ara',
                    prefixIcon: Icon(Icons.search, color: AppColors.inkSoft),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(14)),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ],
            ),
          ),
          _CourseTabs(
            selected: _course,
            onSelected: (c) {
              if (c != _course) _restart(() => _course = c);
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 20, 4),
            child: Row(
              children: [
                Switch(
                  value: _ownedOnly,
                  onChanged: (v) => _restart(() => _ownedOnly = v),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: GestureDetector(
                    onTap: () => _restart(() => _ownedOnly = !_ownedOnly),
                    child: const Text(
                      'Sadece dolabımdakilerle',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.ink),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: _buildList()),
        ],
      ),
    );
  }

  Widget _buildList() {
    if (_items.isEmpty) {
      if (_loading || (_hasMore && _error == null)) return const Center(child: CircularProgressIndicator());
      if (_error != null) return MessageView.error(text: _error!, onRetry: _loadMore);
      if (_ownedOnly && _query.isEmpty) {
        return const MessageView(
          icon: Icons.kitchen,
          text: 'Dolabındakilerle tamamen yapılabilecek tarif yok.\nDüğmeyi kapatıp eksikleri olanlara bakabilirsin.',
        );
      }
      return const MessageView(icon: Icons.search_off, text: 'Tarif bulunamadı');
    }

    // Son satır: yükleniyor göstergesi ya da hata
    final showFooter = _hasMore || _error != null;
    return ListView.separated(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
      itemCount: _items.length + (showFooter ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        if (i == _items.length) {
          return _error != null
              ? MessageView.error(text: _error!, onRetry: _loadMore)
              : const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                );
        }
        final r = _items[i];
        return RecipeCard.fromMap(r, onTap: () => _openDetail(r));
      },
    );
  }
}

/// Yatay kayan tür sekmeleri: Hepsi, Ana yemek, Çorba... (çizimli kareler).
class _CourseTabs extends StatelessWidget {
  final String? selected;
  final ValueChanged<String?> onSelected;
  const _CourseTabs({required this.selected, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final tabs = <(String?, CourseStyle)>[
      (null, CourseStyle.all),
      for (final e in CourseStyle.byId.entries) (e.key, e.value),
    ];
    return SizedBox(
      height: 98 + 30,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
        itemCount: tabs.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final (id, style) = tabs[i];
          final on = id == selected;
          return Semantics(
            selected: on,
            button: true,
            child: Material(
              color: on ? AppColors.primaryDark : style.background,
              borderRadius: BorderRadius.circular(18),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => onSelected(id),
                child: SizedBox(
                  width: 88,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      FoodArt(style.art, size: 50),
                      const SizedBox(height: 5),
                      Text(
                        style.label,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          height: 16 / 13,
                          fontWeight: FontWeight.w700,
                          color: on ? Colors.white : style.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Tarif fotoğrafı; yoksa ya da yüklenemezse yer tutucu ikon.
class RecipeImage extends StatelessWidget {
  final String? url;
  final double? width;
  final double height;
  const RecipeImage({super.key, required this.url, this.width, required this.height});

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      width: width,
      height: height,
      color: Theme.of(context).colorScheme.primaryContainer,
      child: const Icon(Icons.restaurant, color: Colors.white, size: 36),
    );
    if (url == null) return placeholder;
    return Image.network(
      url!,
      width: width,
      height: height,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => placeholder,
    );
  }
}
