import 'package:flutter/material.dart';

import '../api_service.dart';
import '../pantry_api.dart';
import '../quantity_input.dart';
import '../theme.dart';
import '../widgets/bottom_panel.dart';
import '../widgets/message_view.dart';
import '../widgets/pantry_visuals.dart';
import '../widgets/pattern_header.dart';
import 'catalog_screen.dart';

/// "Dolabım" (U06): yeşil üst bölüm, "Önce bunları kullan", "Diğerleri", "Bitenler".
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

  /// "Miktarı düzenle" ve "Yeniden aldım" için alttan açılan miktar penceresi.
  Future<(double, String)?> _askQuantity(
      Map<String, dynamic> item, {
        required String title,
        required String label,
        required String button,
        required double amount,
        required String unit,
      }) {
    final controller = TextEditingController(text: formatAmount(amount));
    var selectedUnit = unit;
    String? error;
    return showBottomPanel<(double, String)>(
      context,
          (context) => StatefulBuilder(
        builder: (context, setPanelState) => BottomPanel(
          art: ProductArt(name: item['name'], categoryId: item['category'], size: 56),
          artBackground: CategoryLook.of(item['category']).color,
          title: title,
          subtitle: item['finished'] == true ? null : 'Dolabında ${item['quantity_text']} var',
          buttonText: button,
          onPressed: () {
            final problem = amountError(controller.text, selectedUnit);
            if (problem != null) {
              setPanelState(() => error = problem);
              return;
            }
            Navigator.pop(context, (parseAmount(controller.text)!, selectedUnit));
          },
          children: [
            PanelLabel(label),
            QuantityStepper(
              controller: controller,
              unit: selectedUnit,
              errorText: error,
              onChanged: () => setPanelState(() => error = null),
            ),
            const SizedBox(height: 12),
            UnitPicker(unit: selectedUnit, onChanged: (u) => setPanelState(() => selectedUnit = u)),
          ],
        ),
      ),
    );
  }

  /// "Miktarı düzenle": elde kalan miktarı ve birimi elle düzeltir.
  Future<void> _editQuantity(Map<String, dynamic> item) async {
    final result = await _askQuantity(
      item,
      title: item['name'],
      label: 'Elinde ne kadar kaldı?',
      button: 'Kaydet',
      amount: (item['quantity'] as num).toDouble(),
      unit: item['unit'],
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
    final result = await _askQuantity(
      item,
      title: item['name'],
      label: 'Ne kadar aldın?',
      button: 'Dolabıma ekle',
      amount: defaultAmount,
      unit: defaultUnit,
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
      floatingActionButton: _AddButton(onPressed: _goToCatalog),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(onRefresh: _load, child: _buildList()),
    );
  }

  Widget _header(int urgentCount) {
    final subtitle = _items.isEmpty
        ? 'Aldıklarını ekle, günü gelince haber verelim'
        : urgentCount == 0
        ? 'Günü yaklaşan ürün yok'
        : '$urgentCount ürünün günü yaklaşıyor';
    return PatternHeader(
      tone: HeaderTone.green,
      sparkles: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: const Text('Dolabım',
                style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: Colors.white)),
          ),
          const SizedBox(height: 4),
          Text(subtitle, style: const TextStyle(fontSize: 16, color: Colors.white)),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
    child: Semantics(
      header: true,
      child: Text(text, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
    ),
  );

  Widget _buildList() {
    final active = _items.where((i) => i['finished'] != true).toList();
    final finished = _items.where((i) => i['finished'] == true).toList();
    final urgent = active.where(ExpiryLook.urgent).toList();
    final others = active.where((i) => !ExpiryLook.urgent(i)).toList();

    // RefreshIndicator'ın çalışması için liste her zaman kaydırılabilir
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _header(urgent.length),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 60),
            child: MessageView.error(text: _error!, onRetry: _load),
          )
        else if (_items.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 60),
            child: MessageView(icon: Icons.kitchen, text: 'Dolabın boş.\nÜrün eklemek için "Ürün ekle"ye bas.'),
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (active.isEmpty) _sectionTitle('Dolabında şu an ürün yok'),
                if (urgent.isNotEmpty) ...[
                  _sectionTitle('Önce bunları kullan'),
                  for (final item in urgent) _activeCard(item),
                ],
                if (others.isNotEmpty) ...[
                  _sectionTitle(urgent.isEmpty ? 'Dolabındakiler' : 'Diğerleri'),
                  for (final item in others) _activeCard(item),
                ],
                if (finished.isNotEmpty) ...[
                  _sectionTitle('Bitenler (${finished.length})'),
                  for (final item in finished) _finishedCard(item),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _artTile(Map<String, dynamic> item, Color background) => Container(
    width: 60,
    height: 60,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(18)),
    child: ProductArt(name: item['name'], categoryId: item['category'], size: 42),
  );

  /// Kart iskeleti: resim + yazılar + sağda düğmeler. Yazı büyükse düğmeler alta iner (F10).
  Widget _card({
    required Color color,
    required Widget art,
    required List<Widget> texts,
    required List<Widget> buttons,
    required Widget menu,
  }) {
    final stacked = largeText(context);
    final textColumn = Column(crossAxisAlignment: CrossAxisAlignment.start, children: texts);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  art,
                  const SizedBox(width: 12),
                  Expanded(child: textColumn),
                  if (!stacked) ...[for (final b in buttons) b],
                  menu,
                ],
              ),
              if (stacked && buttons.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8, right: 8),
                  child: Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: buttons),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _activeCard(Map<String, dynamic> item) {
    final look = ExpiryLook.of(item);
    final canOpen = item['storage'] == 'packaged' && item['opened'] != true;
    final frozen = item['frozen'] == true;
    return Semantics(
      container: true,
      child: _card(
        color: AppColors.surface,
        art: _artTile(item, look.boxColor),
        texts: [
          Text(item['name'], style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(item['quantity_text'], style: const TextStyle(fontSize: 14, color: AppColors.inkSoft)),
          const SizedBox(height: 2),
          Text(look.text, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: look.textColor)),
        ],
        buttons: [
          if (canOpen) PillButton(label: 'Açıldı', onPressed: () => _open(item)),
          if (frozen) PillButton(label: 'Çözdür', onPressed: () => _thaw(item)),
        ],
        menu: PopupMenuButton<String>(
          tooltip: '${item['name']} için diğer işlemler',
          icon: const Icon(Icons.more_vert, color: AppColors.inkSoft),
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
    );
  }

  /// Biten ürün: bej kart; "Yeniden aldım" ile dolaba geri döner ya da silinir.
  Widget _finishedCard(Map<String, dynamic> item) {
    return Semantics(
      container: true,
      child: _card(
        color: const Color(0xFFF1EAD8),
        art: Opacity(opacity: 0.7, child: _artTile(item, AppColors.surface)),
        texts: [
          Text(item['name'], style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(finishedLabel(item['finished_at']), style: const TextStyle(fontSize: 14, color: AppColors.inkSoft)),
        ],
        buttons: [
          PillButton(label: 'Yeniden aldım', background: AppColors.surface, onPressed: () => _restock(item)),
        ],
        menu: IconButton(
          tooltip: '${item['name']} sil',
          icon: const Icon(Icons.delete_outline, color: AppColors.inkSoft),
          onPressed: () => _delete(item),
        ),
      ),
    );
  }
}

/// Sağ alttaki sarı "Ürün ekle" düğmesi.
class _AddButton extends StatelessWidget {
  final VoidCallback onPressed;
  const _AddButton({required this.onPressed});

  @override
  Widget build(BuildContext context) => FloatingActionButton.extended(
    onPressed: onPressed,
    backgroundColor: AppColors.secondary,
    foregroundColor: const Color(0xFF1F4A12),
    elevation: 4,
    extendedPadding: const EdgeInsets.symmetric(horizontal: 22),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(27)),
    icon: const Icon(Icons.add, size: 26),
    label: const Text('Ürün ekle', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
  );
}