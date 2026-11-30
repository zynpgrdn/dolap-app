/// Asistan (chatbot) ile konuşan katman.
/// Şimdilik SAHTE cevaplar döner; #14'te gerçek `POST /chat` isteğiyle değiştirilecek.
/// Ekran sadece ChatService.send'i çağırdığı için o gün ekranda hiçbir şey değişmeyecek.
library;

class ChatRecipe {
  final String id;
  final String title;
  final String? subtitle;
  final String? imageUrl;
  const ChatRecipe({required this.id, required this.title, this.subtitle, this.imageUrl});
}

class ChatReply {
  final String text;
  final List<ChatRecipe> recipes;
  const ChatReply({required this.text, this.recipes = const []});
}

class ChatMessage {
  final String text;
  final bool fromUser;
  final List<ChatRecipe> recipes;

  ChatMessage.user(this.text)
      : fromUser = true,
        recipes = const [];

  ChatMessage.bot(ChatReply reply)
      : text = reply.text,
        fromUser = false,
        recipes = reply.recipes;
}

class ChatService {
  static Future<ChatReply> send(String message) async {
    // Gerçek sunucu varmış gibi biraz bekle, yükleniyor göstergesi görünsün.
    await Future.delayed(const Duration(milliseconds: 900));
    final m = message.toLowerCase();

    if (m.contains('yumurta')) {
      return const ChatReply(
        text: 'Yumurtayla yapabileceğin birkaç tarif buldum:',
        recipes: [
          ChatRecipe(id: 'demo-1', title: 'Menemen', subtitle: 'Kahvaltılık'),
          ChatRecipe(id: 'demo-2', title: 'Çılbır', subtitle: 'Kahvaltılık'),
        ],
      );
    }
    if (m.contains('tavuk')) {
      return const ChatReply(
        text: 'Tavukla şunları yapabilirsin:',
        recipes: [
          ChatRecipe(id: 'demo-3', title: 'Tavuk Sote', subtitle: 'Ana yemek'),
          ChatRecipe(id: 'demo-4', title: 'Fırında Tavuk Baget', subtitle: 'Ana yemek'),
        ],
      );
    }
    if (m.contains('çorba') || m.contains('mercimek')) {
      return const ChatReply(
        text: 'İşte tarifi:',
        recipes: [
          ChatRecipe(id: 'demo-5', title: 'Mercimek Çorbası', subtitle: 'Çorba'),
        ],
      );
    }
    return const ChatReply(
      text: 'Şimdilik deneme modundayım 🙂 Elindeki malzemeleri ya da '
          'yapmak istediğin yemeği yazarsan sana tarif önereceğim.',
    );
  }
}