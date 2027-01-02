/// Asistan (chatbot) ile konuşan katman: backend'deki `POST /chat`'i çağırır (#14).
library;

import 'api_service.dart';

class ChatRecipe {
  final String id;
  final String title;
  final String? subtitle;
  final String? imageUrl;
  final String? course;
  /// Boşsa "Hepsi dolabında", null ise dolap bilgisi yok (U04)
  final List<String>? missing;
  const ChatRecipe({required this.id, required this.title, this.subtitle, this.imageUrl, this.course, this.missing});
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
    final data = await ApiService.chat(message);
    final recipes = (data['recipes'] as List? ?? const [])
        .map((r) => Map<String, dynamic>.from(r as Map))
        .map((r) => ChatRecipe(
              id: r['id'] as String,
              title: r['title'] as String,
              // "Ana yemek · ✓ Malzemeler tamam" / "Çorba · Eksik: soğan" (#18)
              subtitle: (r['note'] ?? r['course_name'] ?? r['category']) as String?,
              imageUrl: r['image'] as String?,
              course: r['course'] as String?,
              missing: (r['missing'] as List? ?? const []).isNotEmpty
                  ? (r['missing'] as List).map((m) => '$m').toList()
                  : (r['can_make'] == true ? const [] : null),
            ))
        .toList();
    return ChatReply(text: (data['reply'] as String?) ?? '', recipes: recipes);
  }
}