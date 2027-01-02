import 'package:flutter/material.dart';

import '../api_service.dart';
import '../pantry_api.dart';
import '../quantity_input.dart';
import '../theme.dart';
import '../widgets/bottom_panel.dart';
import '../widgets/message_view.dart';
import '../widgets/pantry_visuals.dart';
import '../widgets/pattern_header.dart';

/// Aramada Türkçe harf farkını yok say: "yag" da "yağ" da "Sıvı yağ"ı bulur.
/// (Emülatör klavyesinde ğ, ş, ı yazılamayabiliyor; kullanıcı da çoğu zaman "yag" yazar.)
String _trLower(String s) {
  const from = 'çğıöşü';
  const to = 'cgiosu';
  final lower = s.replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase();
  final buf = StringBuffer();
  for (final ch in lower.split('')) {
    final i = from.indexOf(ch);
    buf.write(i == -1 ? ch : to[i]);
  }
  return buf.toString();
}

/// "Ürün ekle" (U06): sarı üst bölümde arama, yatay kategori kutuları, 3'lü ürün kartları.
class CatalogScreen extends StatefulWidget {
  const CatalogScreen({super.key});

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _categories = [];
  List<Map<String, dynamic>> _products = [];
  String? _selectedCategory;
  String _query = '';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await PantryApi.catalog();
      final categories = List<Map<String, dynamic>>.from(
          (data['categories'] as List).map((e) => Map<String, dynamic>.from(e as Map)));
      final products = List<Map<String, dynamic>>.from(
          (data['products'] as List).map((e) => Map<String, dynamic>.from(e as Map)));
      products.sort((a, b) => _trLower(a['name']).compareTo(_trLower(b['name'])));
      if (!mounted) return;
      setState(() {
        _categories = categories;
        _products = products;
        _selectedCategory = categories.isNotEmpty ? categories.first['id'] : null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _emojiOf(String categoryId) =>
      _categories.firstWhere((c) => c['id'] == categoryId, orElse: () => {'emoji': '🛒'})['emoji'];

  List<Map<String, dynamic>> get _visibleProducts {
    if (_query.isNotEmpty) {
      final q = _trLower(_query);
      return _products.where((p) => _trLower(p['name']).contains(q)).toList();
    }
    // Kategori sayfasında sadece popüler ürünler; nadir olanlar (featured: false) aramada çıkar
    return _products
        .where((p) => p['category'] == _selectedCategory && p['featured'] != false)
        .toList();
  }

  Future<void> _add(Map<String, dynamic> product) async {
    final result = await showBottomPanel<Map<String, dynamic>>(
      context,
          (_) => _AddProductSheet(product: product, emoji: _emojiOf(product['category'])),
    );
    if (result == null || !mounted) return;
    try {
      await PantryApi.add(
        product['id'],
        purchasedAt: result['purchased_at'],
        opened: result['opened'] ?? false,
        frozen: result['frozen'] ?? false,
        quantity: (result['quantity'] as num?)?.toDouble() ?? 1.0,
        unit: result['unit'] ?? 'adet',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('${product['name']} dolabına eklendi')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorMessage(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          _header(),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? MessageView.error(text: _error!, onRetry: _load)
                : _buildBody(),
          ),
        ],
      ),
    );
  }

  Widget _header() {
    return PatternHeader(
      tone: HeaderTone.yellow,
      padding: const EdgeInsets.fromLTRB(12, 8, 16, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Geri',
                onPressed: () => Navigator.of(context).maybePop(),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.7),
                  foregroundColor: AppColors.ink,
                  fixedSize: const Size(48, 48),
                ),
                icon: const Icon(Icons.arrow_back),
              ),
              const SizedBox(width: 12),
              Semantics(
                header: true,
                child: const Text('Ne aldın?',
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: AppColors.ink)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Ürün ara, örneğin domates',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                  tooltip: 'Aramayı temizle',
                  icon: const Icon(Icons.clear),
                  onPressed: () {
                    _search.clear();
                    setState(() => _query = '');
                  },
                ),
                filled: true,
                fillColor: AppColors.surface,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: AppColors.primaryDark, width: 2),
                ),
              ),
              onChanged: (v) => setState(() => _query = v.trim()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_query.isEmpty) _buildCategoryBar(),
        Expanded(child: _buildProducts()),
      ],
    );
  }

  Widget _buildCategoryBar() {
    final height = 98 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6).toDouble();
    return SizedBox(
      height: height + 28,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        itemCount: _categories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, i) {
          final c = _categories[i];
          final selected = c['id'] == _selectedCategory;
          final look = CategoryLook.of(c['id']);
          return Semantics(
            selected: selected,
            button: true,
            child: Material(
              color: selected ? AppColors.primaryDark : look.color,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => setState(() => _selectedCategory = c['id']),
                child: SizedBox(
                  width: 88,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ExcludeSemantics(
                          child: Text((c['emoji'] as String?)?.isNotEmpty == true ? c['emoji'] : look.emoji,
                              style: const TextStyle(fontSize: 30, height: 1)),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          c['name'],
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.15,
                            fontWeight: FontWeight.w700,
                            color: selected ? Colors.white : AppColors.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  String get _sectionName {
    if (_query.isNotEmpty) return 'Arama sonuçları';
    final c = _categories.firstWhere((c) => c['id'] == _selectedCategory, orElse: () => {'name': ''});
    return c['name'] ?? '';
  }

  Widget _buildProducts() {
    final products = _visibleProducts;
    if (products.isEmpty) {
      return MessageView(icon: Icons.search_off, text: 'Ürün bulunamadı.\nBaşka bir kelimeyle ara.');
    }

    // Alt gruplara ayır: gruba ait olmayanlar önce, sonra "Tavuk", "Kırmızı Et", "Peynir"...
    final groups = <String?, List<Map<String, dynamic>>>{};
    for (final p in products) {
      groups.putIfAbsent(_query.isEmpty ? p['group'] as String? : null, () => []).add(p);
    }
    final keys = groups.keys.toList()
      ..sort((a, b) => a == null ? -1 : (b == null ? 1 : a.compareTo(b)));

    // Büyük yazıda kartlar uzasın, ad kesilmesin
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.8).toDouble();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
          child: Semantics(
            header: true,
            child: Text(_sectionName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          ),
        ),
        for (final key in keys) ...[
          if (key != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
              child: Text(key,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.inkSoft)),
            ),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              mainAxisExtent: 128 * scale,
            ),
            itemCount: groups[key]!.length,
            itemBuilder: (_, i) => _productCard(groups[key]![i]),
          ),
        ],
      ],
    );
  }

  Widget _productCard(Map<String, dynamic> p) {
    return Semantics(
      button: true,
      label: '${p['name']}, dolabına ekle',
      excludeSemantics: true,
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _add(p),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 14, 8, 10),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ProductArt(
                      name: p['name'],
                      categoryId: p['category'],
                      categoryEmoji: _emojiOf(p['category']),
                      size: 52,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      p['name'],
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, height: 1.15),
                    ),
                  ],
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(9)),
                  child: const Icon(Icons.add, size: 20, color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ürüne dokununca alttan açılan pencere: miktar, birim, taze üründe alış tarihi,
/// et/balıkta "Dondurucuya koydum", paketlide "Paketi zaten açık".
class _AddProductSheet extends StatefulWidget {
  final Map<String, dynamic> product;
  final String emoji;
  const _AddProductSheet({required this.product, required this.emoji});

  @override
  State<_AddProductSheet> createState() => _AddProductSheetState();
}

class _AddProductSheetState extends State<_AddProductSheet> {
  DateTime _purchasedAt = DateTime.now();
  bool _opened = false;
  bool _frozen = false;
  late final TextEditingController _quantity;
  late String _unit;
  String? _quantityError;

  @override
  void initState() {
    super.initState();
    final (amount, unit) = defaultQuantity(widget.product);
    _quantity = TextEditingController(text: formatAmount(amount));
    _unit = unit;
  }

  @override
  void dispose() {
    _quantity.dispose();
    super.dispose();
  }

  void _submit() {
    final problem = amountError(_quantity.text, _unit);
    if (problem != null) {
      setState(() => _quantityError = problem);
      return;
    }
    final amount = parseAmount(_quantity.text)!;
    Navigator.of(context).pop({
      'purchased_at': _isFresh ? _purchasedAt : null,
      'opened': _opened,
      'frozen': _isFresh && _canFreeze && _frozen,
      'quantity': amount,
      'unit': _unit,
    });
  }

  bool get _isFresh => widget.product['storage'] == 'fresh';
  bool get _canFreeze => ['meat', 'seafood'].contains(widget.product['category']);

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _purchasedAt,
      firstDate: now.subtract(const Duration(days: 60)),
      lastDate: now,
      helpText: 'Ne zaman aldın?',
    );
    if (picked != null) setState(() => _purchasedAt = picked);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final days = p['shelf_life_days'];
    return BottomPanel(
      art: ProductArt(name: p['name'], categoryId: p['category'], categoryEmoji: widget.emoji, size: 58),
      artBackground: CategoryLook.of(p['category']).color,
      title: p['name'],
      subtitle: _isFresh
          ? 'Taze ürün, yaklaşık $days gün dayanır'
          : 'Paketli ürün, açılınca yaklaşık $days gün dayanır',
      buttonText: 'Dolabıma ekle',
      onPressed: _submit,
      children: [
        const PanelLabel('Ne kadar aldın?'),
        QuantityStepper(
          controller: _quantity,
          unit: _unit,
          errorText: _quantityError,
          onChanged: () => setState(() => _quantityError = null),
        ),
        const SizedBox(height: 12),
        UnitPicker(unit: _unit, onChanged: (u) => setState(() => _unit = u)),
        if (_isFresh) ...[
          const SizedBox(height: 20),
          const PanelLabel('Ne zaman aldın?'),
          PanelRowButton(
            icon: Icons.calendar_today,
            title: 'Alış tarihi',
            value: dayLabel(_purchasedAt),
            onTap: _pickDate,
          ),
        ],
        if (_isFresh && _canFreeze) ...[
          const SizedBox(height: 12),
          PanelSwitch(
            title: 'Dondurucuya koydum',
            subtitle: 'Dondurucuda yaklaşık 90 gün dayanır. Çıkarınca "Çözdür"e bas.',
            value: _frozen,
            onChanged: (v) => setState(() => _frozen = v),
          ),
        ],
        if (!_isFresh) ...[
          const SizedBox(height: 20),
          PanelSwitch(
            title: 'Paketi zaten açık',
            subtitle: 'Açık değilse SKT sayacı "Açıldı" butonuna basınca başlar.',
            value: _opened,
            onChanged: (v) => setState(() => _opened = v),
          ),
        ],
      ],
    );
  }
}