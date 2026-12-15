import 'dart:async';

import 'package:flutter/material.dart';

import '../api_service.dart';
import '../recipes_api.dart';

import 'recipe_detail_screen.dart';
import 'recommendations_screen.dart';

/// "Tarifler" sekmesi: arama + aşağı kaydırdıkça yüklenen liste (#6).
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
  int _page = 0;
  bool _hasMore = true;
  bool _loading = false;
  String? _error;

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
    final query = _query; // istek sürerken arama değişirse sonucu atmak için
    try {
      final data = await RecipesApi.list(q: query, page: _page + 1, limit: _pageSize);
      if (!mounted || query != _query) return;
      setState(() {
        _items.addAll((data['items'] as List).map((e) => Map<String, dynamic>.from(e as Map)));
        _page = data['page'] as int;
        _hasMore = data['has_more'] as bool;
      });
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Her tuşta istek atmamak için yazmayı bıraktıktan 400 ms sonra ara.
  void _onSearchChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      setState(() {
        _query = text.trim();
        _items.clear();
        _page = 0;
        _hasMore = true;
        _loading = false;
      });
      _loadMore();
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
      appBar: AppBar(
        title: const Text('Tarifler'),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.lightbulb_outline),
            label: const Text('Ne pişirsem?'),
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const RecommendationsScreen())),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              onChanged: _onSearchChanged,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                hintText: 'Tarif ara',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
          Expanded(child: _buildList()),
        ],
      ),
    );
  }

  Widget _buildList() {
    if (_items.isEmpty) {
      if (_loading) return const Center(child: CircularProgressIndicator());
      if (_error != null) return _ErrorView(message: _error!, onRetry: _loadMore);
      return const Center(child: Text('Tarif bulunamadı', style: TextStyle(color: Colors.grey)));
    }

    // Son satır: yükleniyor göstergesi ya da hata
    final showFooter = _hasMore || _error != null;
    return ListView.separated(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      itemCount: _items.length + (showFooter ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: 10), 
      itemBuilder: (context, i) {
        if (i == _items.length) {
          return _error != null
              ? _ErrorView(message: _error!, onRetry: _loadMore)
              : const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                );
        }
        final r = _items[i];
        return _RecipeCard(recipe: r, onTap: () => _openDetail(r));
      },
    );
  }
}

class _RecipeCard extends StatelessWidget {
  final Map<String, dynamic> recipe;
  final VoidCallback onTap;
  const _RecipeCard({required this.recipe, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Row(
          children: [
            RecipeImage(url: recipe['image'] as String?, width: 96, height: 96),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    recipe['title'] ?? '',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                  ),
                  if (recipe['category'] != null) ...[
                    const SizedBox(height: 4),
                    Text(recipe['category'], style: const TextStyle(color: Colors.grey)),
                  ],
                ],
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

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _ErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            TextButton(onPressed: onRetry, child: const Text('Tekrar dene')),
          ],
        ),
      ),
    );
  }
}