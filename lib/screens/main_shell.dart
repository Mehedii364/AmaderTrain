import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';
import 'chats_list_screen.dart';
import 'home_screen.dart';
import 'live_trains_screen.dart';
import 'profile_screen.dart';
import 'radar_screen.dart';

/// Bottom-navigation shell for the five main sections:
/// হোম / লাইভ / রাডার / চ্যাট / প্রোফাইল.
///
/// Detail screens (train detail, journey, 3D ride, map, chat
/// channel…) are still pushed on top of the shell as before, so the
/// bottom bar only appears on the five main tabs.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;

  static const List<Widget> _tabs = [
    HomeScreen(),
    LiveTrainsScreen(),
    RadarScreen(),
    ChatsListScreen(),
    ProfileScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;

    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: _tabs,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (index) => setState(() => _index = index),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home),
            label: strings.get('nav_home'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.rss_feed_outlined),
            selectedIcon: const Icon(Icons.rss_feed),
            label: strings.get('nav_live'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.radar_outlined),
            selectedIcon: const Icon(Icons.radar),
            label: strings.get('nav_radar'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.message_outlined),
            selectedIcon: const Icon(Icons.message),
            label: strings.get('nav_chat'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.person_outlined),
            selectedIcon: const Icon(Icons.person),
            label: strings.get('nav_profile'),
          ),
        ],
      ),
    );
  }
}
