import 'package:flutter/material.dart';

import '../chat_service.dart';
import '../widgets/app_nav_bar.dart';
import 'assistant_screen.dart';
import 'home_screen.dart';
import 'pantry_screen.dart';
import 'profile_screen.dart';
import 'recipes_screen.dart';

/// Girişten sonraki ana iskelet: alt menü + sekmeler.
class MainShell extends StatefulWidget {
  final Map<String, dynamic> user;
  const MainShell({super.key, required this.user});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;
  late Map<String, dynamic> _user = widget.user;
  final List<ChatMessage> _chatHistory = []; // sekme değişince sohbet kaybolmasın

  void _goTo(int i) => setState(() => _index = i);

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomeScreen(user: _user, onGoToTab: _goTo),
      const PantryScreen(),
      const RecipesScreen(),
      AssistantScreen(history: _chatHistory),
      ProfileScreen(
        user: _user,
        onUserUpdated: (u) => setState(() => _user = u),
      ),
    ];

    return Scaffold(
      body: pages[_index],
      bottomNavigationBar: AppNavBar(selectedIndex: _index, onSelected: _goTo),
    );
  }
}