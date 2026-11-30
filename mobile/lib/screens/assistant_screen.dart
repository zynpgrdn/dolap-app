import 'package:flutter/material.dart';

import '../chat_service.dart';

const _exampleQuestions = [
  'Elimde yumurta ve domates var, ne yapabilirim?',
  'Akşam için mercimek çorbası yapmak istiyorum',
  'Tavukla ne pişirebilirim?',
];

class AssistantScreen extends StatefulWidget {
  /// Sohbet geçmişi MainShell'de tutulur, böylece sekme değişince kaybolmaz.
  final List<ChatMessage> history;
  const AssistantScreen({super.key, required this.history});

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final _controller = TextEditingController();
  final _scroll = ScrollController();
  bool _sending = false;

  List<ChatMessage> get _messages => widget.history;

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _controller.text).trim();
    if (text.isEmpty || _sending) return;
    _controller.clear();
    setState(() {
      _messages.add(ChatMessage.user(text));
      _sending = true;
    });
    _scrollToBottom();

    ChatReply reply;
    try {
      reply = await ChatService.send(text);
    } catch (_) {
      reply = const ChatReply(text: 'Bir sorun oldu, tekrar dener misin?');
    }
    // Kullanıcı bu sırada başka sekmeye geçmiş olsa da cevap geçmişe eklensin.
    _messages.add(ChatMessage.bot(reply));
    if (!mounted) return;
    setState(() => _sending = false);
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  void _openRecipe(ChatRecipe recipe) {
    // Tarif detay ekranı Başak'ın #6'sında yazılıyor; hazır olunca buradan açılacak.
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('"${recipe.title}" tarifinin detayı yakında')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Asistan'),
        actions: [
          if (_messages.isNotEmpty)
            IconButton(
              tooltip: 'Yeni sohbet',
              icon: const Icon(Icons.refresh),
              onPressed: _sending ? null : () => setState(_messages.clear),
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(child: _messages.isEmpty ? _buildStarter() : _buildMessages()),
          _buildInput(),
        ],
      ),
    );
  }

  /// Sohbet boşken: karşılama ve örnek sorular.
  Widget _buildStarter() {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 24),
        Icon(Icons.chat_bubble_outline, size: 56, color: scheme.primary),
        const SizedBox(height: 16),
        Text(
          'Ne pişirmek istersin?',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        const Text(
          'Elindeki malzemeleri ya da yapmak istediğin yemeği yaz, '
              'sana uygun tarifleri bulayım.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        for (final q in _exampleQuestions)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OutlinedButton(
              onPressed: () => _send(q),
              style: OutlinedButton.styleFrom(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.all(14),
              ),
              child: Text(q),
            ),
          ),
      ],
    );
  }

  Widget _buildMessages() {
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.all(16),
      itemCount: _messages.length + (_sending ? 1 : 0),
      itemBuilder: (context, i) {
        if (i == _messages.length) return const _TypingBubble();
        final m = _messages[i];
        return Column(
          crossAxisAlignment: m.fromUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            _Bubble(text: m.text, fromUser: m.fromUser),
            for (final r in m.recipes) _RecipeCard(recipe: r, onTap: () => _openRecipe(r)),
          ],
        );
      },
    );
  }

  Widget _buildInput() {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _controller,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                decoration: const InputDecoration(hintText: 'Bir şey sor…'),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              tooltip: 'Gönder',
              onPressed: _sending ? null : () => _send(),
              icon: const Icon(Icons.send),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tek bir mesaj balonu: kullanıcınınki sağda yeşil, asistanınki solda beyaz.
class _Bubble extends StatelessWidget {
  final String text;
  final bool fromUser;
  const _Bubble({required this.text, required this.fromUser});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
      decoration: BoxDecoration(
        color: fromUser ? scheme.primary : Colors.white,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(16),
          topRight: const Radius.circular(16),
          bottomLeft: Radius.circular(fromUser ? 16 : 4),
          bottomRight: Radius.circular(fromUser ? 4 : 16),
        ),
      ),
      child: Text(
        text,
        style: TextStyle(color: fromUser ? scheme.onPrimary : scheme.onSurface),
      ),
    );
  }
}

/// Asistan cevap hazırlarken görünen balon.
class _TypingBubble extends StatelessWidget {
  const _TypingBubble();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: 10),
            Text('Düşünüyorum…'),
          ],
        ),
      ),
    );
  }
}

/// Cevabın altındaki tıklanabilir tarif kartı.
class _RecipeCard extends StatelessWidget {
  final ChatRecipe recipe;
  final VoidCallback onTap;
  const _RecipeCard({required this.recipe, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = Container(
      width: 48,
      height: 48,
      color: scheme.primaryContainer,
      child: Icon(Icons.restaurant, color: scheme.onPrimaryContainer),
    );
    return Container(
      margin: const EdgeInsets.only(top: 8),
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: recipe.imageUrl == null
                ? placeholder
                : Image.network(
              recipe.imageUrl!,
              width: 48,
              height: 48,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stack) => placeholder,
            ),
          ),
          title: Text(recipe.title, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: recipe.subtitle == null ? null : Text(recipe.subtitle!),
          trailing: const Icon(Icons.chevron_right),
          onTap: onTap,
        ),
      ),
    );
  }
}