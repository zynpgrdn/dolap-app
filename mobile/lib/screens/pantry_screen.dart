import 'package:flutter/material.dart';

import '../api_service.dart';
import '../pantry_api.dart';
import '../quantity_input.dart';
import 'catalog_screen.dart';

/// "Dolabım": SKT'si en yakın olan en üstte, bitenler en altta ("Bitenler").
class PantryScreen extends StatefulWidget {
  const PantryScreen({super.key});

  @override
  State<PantryScreen> createState() => _PantryScreenState();
}

class _PantryScreenState extends State<PantryScreen> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final items = await PantryApi.pantry();
      if (mounted) setState(() => _items = items);
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showError(Object e) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorMessage(e))));
  }

  Future<void> _open(Map<String, dynamic> item) async {
    try {
      await PantryApi.open(item['id']);
      await _load();
    } catch (e) {
      if (mounted) _showError(e);
    }
  }

  Future<void> _thaw(Map<String, dynamic> item) async {
    try {
      await PantryApi.thaw(item['id']);
      await _load();
    } catch (e) {
      if (mounted) _showError(e);
    }
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ürünü sil'),
        content: Text('${item['name']} dolabından silinsin mi?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Sil')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await PantryApi.delete(item['id']);
      await _load();
    } catch (e) {
      if (mounted) _showError(e);
    }
  }

  /// "Kullandım": ne kadar kullanıldığını sorar ve düşer. Hepsi kullanıldıysa ürün dolaptan çıkar.
  Future<void> _use(Map<String, dynamic> item) async {
    final have = (item['quantity'] as num).toDouble();
    final unitLabel = kUnits[item['unit']] ?? item['unit'];
    final controller = TextEditingController(text: item['unit'] == 'adet' ? '1' : '');
    final amount = await showDialog<double>(
      context: context,
      builder: (context) {
        String? error;
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text('${item['name']} kullandım'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Dolabında ${item['quantity_text']} var.'),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Ne kadar kullandın?',
                    suffixText: unitLabel,
                    errorText: error,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
              TextButton(
                onPressed: () => Navigator.pop(context, have),
                child: const Text('Hepsini'),
              ),
              FilledButton(
                onPressed: () {
                  final value = parseAmount(controller.text);
                  if (value == null) {
                    setDialogState(() => error = 'Geçerli bir miktar gir');
                    return;
                  }
                  Navigator.pop(context, value);
                },
                child: const Text('Düş'),
              ),
            ],
          ),
        );
      },
    );
    if (amount == null || !mounted) return;

    // Hepsi bitiyorsa önce sor: ürün dolaptan çıkacak
    if (amount >= have) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Ürün bitti mi?'),
          content: Text('${item['name']} bitti, "Bitenler"e taşınsın mı?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Taşı')),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      final finished = await PantryApi.use(item['id'], amount);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(finished
            ? '${item['name']} bitti, "Bitenler"e taşındı'
            : '${formatAmount(amount)} $unitLabel ${item['name']} düşüldü'),
      ));
    } catch (e) {
      if (mounted) _showError(e);
    }
  }

  /// "Miktarı düzenle": elde kalan miktarı ve birimi elle düzeltir.
  Future<void> _editQuantity(Map<String, dynamic> item) async {
    final controller = TextEditingController(text: formatAmount(item['quantity'] as num));
    String unit = item['unit'];
    final result = await showDialog<(double, String)>(
      context: context,
      builder: (context) {
        String? error;
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(item['name']),
            content: QuantityInput(
              controller: controller,
              unit: unit,
              label: 'Elinde kalan',
              errorText: error,
              onUnitChanged: (u) => setDialogState(() => unit = u),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
              FilledButton(
                onPressed: () {
                  final problem = amountError(controller.text, unit);
                  if (problem != null) {
                    setDialogState(() => error = problem);
                    return;
                  }
                  Navigator.pop(context, (parseAmount(controller.text)!, unit));
                },
                child: const Text('Kaydet'),
              ),
            ],
          ),
        );
      },
    );
    if (result == null || !mounted) return;
    try {
      await PantryApi.setQuantity(item['id'], result.$1, result.$2);
      await _load();
    } catch (e) {
      if (mounted) _showError(e);
    }
  }

  /// "Yeniden aldım": biten ürünü yeni miktarla dolaba geri ekler (eski kayıt backend'de silinir).
  Future<void> _restock(Map<String, dynamic> item) async {
    final (defaultAmount, defaultUnit) = defaultQuantity(item);
    final controller = TextEditingController(text: formatAmount(defaultAmount));
    String unit = defaultUnit;
    final result = await showDialog<(double, String)>(
      context: context,
      builder: (context) {
        String? error;
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text('${item['name']} aldım'),
            content: QuantityInput(
              controller: controller,
              unit: unit,
              label: 'Ne kadar aldın?',
              errorText: error,
              onUnitChanged: (u) => setDialogState(() => unit = u),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
              FilledButton(
                onPressed: () {
                  final problem = amountError(controller.text, unit);
                  if (problem != null) {
                    setDialogState(() => error = problem);
                    return;
                  }
                  Navigator.pop(context, (parseAmount(controller.text)!, unit));
                },
                child: const Text('Dolabıma ekle'),
              ),
            ],
          ),
        );
      },
    );
    if (result == null || !mounted) return;
    try {
      await PantryApi.add(item['product_id'], quantity: result.$1, unit: result.$2);
      await _load();
    } catch (e) {
      if (mounted) _showError(e);
    }
  }

  Future<void> _goToCatalog() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CatalogScreen()));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Dolabım')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _goToCatalog,
        icon: const Icon(Icons.add),
        label: const Text('Ürün ekle'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(onRefresh: _load, child: _buildList()),
    );
  }

  Widget _buildList() {
    final active = _items.where((i) => i['finished'] != true).toList();
    final finished = _items.where((i) => i['finished'] == true).toList();
    if (_error != null || _items.isEmpty) {
      // RefreshIndicator'ın çalışması için kaydırılabilir olmalı
      return ListView(
        children: [
          const SizedBox(height: 160),
          Icon(_error != null ? Icons.cloud_off : Icons.kitchen, size: 64, color: Colors.grey),
          const SizedBox(height: 12),
          Text(
            _error ?? 'Dolabın boş.\nÜrün eklemek için "Ürün ekle"ye bas.',
            textAlign: TextAlign.center,
          ),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
      children: [
        if (active.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text('Dolabında şu an ürün yok.', textAlign: TextAlign.center),
          ),
        for (final item in active) ...[
          _activeCard(item),
          const SizedBox(height: 8),
        ],
        if (finished.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
            child: Text('Bitenler (${finished.length})',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.grey)),
          ),
          for (final item in finished) ...[
            _finishedCard(item),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }

  Widget _activeCard(Map<String, dynamic> item) {
    final color = Color(expiryColorValue(item));
    final canOpen = item['storage'] == 'packaged' && item['opened'] != true;
    final frozen = item['frozen'] == true;
    return Card(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: CircleAvatar(
              backgroundColor: color.withValues(alpha: 0.15),
              child: Icon(
                frozen ? Icons.ac_unit : (item['storage'] == 'fresh' ? Icons.eco : Icons.inventory_2),
                color: color,
              ),
            ),
            title: Text(item['name']),
            // "500 g · 2 gün kaldı": miktar düz, SKT durumu renkli
            subtitle: Text.rich(
              TextSpan(children: [
                TextSpan(text: '${item['quantity_text']} · '),
                TextSpan(
                  text: expiryText(item),
                  style: TextStyle(color: color, fontWeight: FontWeight.w600),
                ),
              ]),
            ),
            trailing: PopupMenuButton<String>(
              tooltip: 'Diğer',
              onSelected: (action) {
                if (action == 'use') _use(item);
                if (action == 'edit') _editQuantity(item);
                if (action == 'delete') _delete(item);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'use',
                  child: ListTile(leading: Icon(Icons.remove_circle_outline), title: Text('Kullandım')),
                ),
                PopupMenuItem(
                  value: 'edit',
                  child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Miktarı düzenle')),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: ListTile(leading: Icon(Icons.delete_outline), title: Text('Sil')),
                ),
              ],
            ),
          ),
          if (canOpen) _cardButton('Açıldı', () => _open(item)),
          if (frozen) _cardButton('Çözdür', () => _thaw(item)),
        ],
      ),
    );
  }

  /// Biten ürün: soluk görünür; "Yeniden aldım" ile dolaba geri döner ya da silinir.
  Widget _finishedCard(Map<String, dynamic> item) {
    return Card(
      margin: EdgeInsets.zero,
      color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.remove_shopping_cart_outlined)),
            title: Text(item['name'], style: const TextStyle(color: Colors.grey)),
            subtitle: Text(item['finished_at'] != null ? 'Bitti · ${item['finished_at']}' : 'Bitti'),
            trailing: IconButton(
              tooltip: 'Sil',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _delete(item),
            ),
          ),
          _cardButton('Yeniden aldım', () => _restock(item)),
        ],
      ),
    );
  }

  /// Kartın altında, sağa yaslı düğme: büyük yazıda ürün adının yerini daraltmaz.
  Widget _cardButton(String text, VoidCallback onPressed) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    child: Align(
      alignment: Alignment.centerRight,
      child: OutlinedButton(onPressed: onPressed, child: Text(text)),
    ),
  );
}