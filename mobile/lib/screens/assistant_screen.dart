import 'package:flutter/material.dart';

import '../api_service.dart';
import '../chat_service.dart';
import '../theme.dart';
import '../widgets/floating.dart';
import '../widgets/food_art.dart';
import '../widgets/pattern_header.dart';
import '../widgets/recipe_card.dart';
import 'recipe_detail_screen.dart';

/// Örnek sorular: (soru, çizim, kart rengi). Tasarımdaki sırayla.
const _exampleQuestions = [
  ('Elimde yumurta ve domates var, ne yapabilirim?', 'egg', Color(0xFFFFE9A8)),
  ('Akşam için mercimek çorbası yapmak istiyorum', 'soup', Color(0xFFFFE3B0)),
  ('Tavukla ne pişirebilirim?', 'main', Color(0xFFFFD9C7)),
];

/// Asistanın rengi: mavi başlık, kullanıcı balonu ve gönder düğmesi.
const _blue = Color(0xFF14506B);

/// "Asistan" (U14): boşken büyük mavi karşılama, sohbet başlayınca küçük başlık + "Yeni sohbet".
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
    } catch (e) {
      reply = ChatReply(text: errorMessage(e));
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
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => RecipeDetailScreen(recipeId: recipe.id, title: recipe.title),
    ));
  }

  void _newChat() => setState(_messages.clear);

  @override
  Widget build(BuildContext context) {
    final empty = _messages.isEmpty;
    return Scaffold(
      body: Column(
        children: [
          empty ? _bigHeader() : _smallHeader(),
          Expanded(child: empty ? _buildStarter() : _buildMessages()),
          _buildInput(),
        ],
      ),
    );
  }

  /// Sohbet boşken: şef çizimi, "Ne pişirmek istersin?".
  Widget _bigHeader() {
    // Kısa ekranda ya da büyük yazıda çizim küçülsün, örnek sorulara yer kalsın
    final small = MediaQuery.sizeOf(context).height < 700 || MediaQuery.textScalerOf(context).scale(16) > 20;
    // Klavye açıkken çizimi gizle, yazı alanı ve örnekler görünsün
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return PatternHeader(
      tone: HeaderTone.blue,
      radius: 36,
      sparkles: true,
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
      child: Column(
        children: [
          if (!keyboardOpen) ...[
            Floating(child: FoodArt('chef', size: small ? 96 : 148)),
            const SizedBox(height: 10),
          ],
          Semantics(
            header: true,
            child: const Text(
              'Ne pişirmek istersin?',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 28, height: 1.2, fontWeight: FontWeight.w800, color: Colors.white),
            ),
          ),
          const SizedBox(height: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 300),
            child: const Text(
              'Elindeki malzemeleri ya da canının çektiği yemeği yaz, tarifini bulayım.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, height: 1.4, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  /// Sohbet sırasında: küçük şef, "Asistan", sağda "Yeni sohbet".
  Widget _smallHeader() {
    return PatternHeader(
      tone: HeaderTone.blue,
      padding: const EdgeInsets.fromLTRB(20, 14, 16, 16),
      child: Row(
        children: [
          const FoodArt('chef', size: 54),
          const SizedBox(width: 12),
          Expanded(
            child: Semantics(
              header: true,
              child: const Text('Asistan',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white)),
            ),
          ),
          TextButton(
            onPressed: _sending ? null : _newChat,
            style: TextButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: _blue,
              disabledBackgroundColor: Colors.white.withValues(alpha: 0.6),
              minimumSize: const Size(44, 44),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              shape: const StadiumBorder(),
              textStyle: const TextStyle(fontFamily: AppTheme.fontFamily, fontSize: 15, fontWeight: FontWeight.w700),
            ),
            child: const Text('Yeni sohbet'),
          ),
        ],
      ),
    );
  }

  /// Sohbet boşken: örnek sorular, dokununca gönderilir.
  Widget _buildStarter() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      children: [
        Semantics(
          header: true,
          child: const Text('Şunları sorabilirsin', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        ),
        const SizedBox(height: 12),
        for (final (question, art, color) in _exampleQuestions)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Material(
              color: color,
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => _send(question),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 68),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 16, 8),
                    child: Row(
                      children: [
                        FoodArt(art, size: 50),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(question,
                              style: const TextStyle(fontSize: 16, height: 1.3, fontWeight: FontWeight.w600)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildMessages() {
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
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
    const radius = BorderRadius.all(Radius.circular(26));
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _controller,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                decoration: const InputDecoration(
                  hintText: 'Bir şey sor',
                  filled: true,
                  fillColor: AppColors.surface,
                  contentPadding: EdgeInsets.symmetric(horizontal: 18, vertical: 15),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: radius,
                    borderSide: BorderSide(color: AppColors.border, width: 1.5),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: radius,
                    borderSide: BorderSide(color: _blue, width: 2),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            IconButton(
              tooltip: 'Gönder',
              onPressed: _sending ? null : () => _send(),
              style: IconButton.styleFrom(
                backgroundColor: _blue,
                foregroundColor: Colors.white,
                disabledBackgroundColor: _blue.withValues(alpha: 0.5),
                disabledForegroundColor: Colors.white,
                fixedSize: const Size(52, 52),
              ),
              icon: const Icon(Icons.send_rounded, size: 22),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tek bir mesaj balonu: kullanıcınınki sağda mavi, asistanınki solda beyaz.
class _Bubble extends StatelessWidget {
  final String text;
  final bool fromUser;
  const _Bubble({required this.text, required this.fromUser});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.75),
      decoration: BoxDecoration(
        color: fromUser ? _blue : AppColors.surface,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(20),
          topRight: const Radius.circular(20),
          bottomLeft: Radius.circular(fromUser ? 20 : 6),
          bottomRight: Radius.circular(fromUser ? 6 : 20),
        ),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 16, height: 1.4, color: fromUser ? Colors.white : AppColors.ink),
      ),
    );
  }
}

/// Asistan cevap hazırlarken: sallanan küçük şef + "Düşünüyorum…".
class _TypingBubble extends StatelessWidget {
  const _TypingBubble();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Semantics(
        liveRegion: true,
        label: 'Asistan düşünüyor',
        excludeSemantics: true,
        child: Container(
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.fromLTRB(10, 8, 16, 8),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(20),
              topRight: Radius.circular(20),
              bottomLeft: Radius.circular(6),
              bottomRight: Radius.circular(20),
            ),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Floating(period: Duration(milliseconds: 1200), child: FoodArt('chef', size: 36)),
              SizedBox(width: 10),
              Text('Düşünüyorum…', style: TextStyle(fontSize: 15, color: AppColors.inkSoft)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cevabın altındaki tarif kartı: ortak RecipeCard, balon genişliğinde (U04).
class _RecipeCard extends StatelessWidget {
  final ChatRecipe recipe;
  final VoidCallback onTap;
  const _RecipeCard({required this.recipe, required this.onTap});

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 12),
    constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.9),
    child: RecipeCard(
      title: recipe.title,
      course: recipe.course,
      missing: recipe.missing,
      onTap: onTap,
    ),
  );
}
