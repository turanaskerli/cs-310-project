import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/connections_provider.dart';
import '../chat/chats_screen.dart';
import '../matches/matches_screen.dart';
import '../profile/profile_screen.dart';
import '../requests/requests_screen.dart';

/// Main tabs. Owner: Murad.
///
/// The screen the user lands on after logging in. A bottom navigation bar
/// switches between the four tabs: Matches, Requests, Chats and Profile.
/// Each tab's content is built by its owner in their own folder.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _currentIndex = 0;

  /// The badges on Requests and Chats (Package D); null when the shell is
  /// shown without the app's providers.
  ConnectionsProvider? _connections;

  @override
  void initState() {
    super.initState();
    _connections = context.read<ConnectionsProvider?>()?..start();
  }

  // IndexedStack keeps every tab alive, so scroll position and typed text
  // are not lost when the user switches tabs.
  static const List<Widget> _tabs = [
    MatchesScreen(),
    RequestsScreen(),
    ChatsScreen(),
    ProfileScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    // Android Back on another tab returns to Matches first; only Back on
    // Matches leaves the app.
    return PopScope(
      canPop: _currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _currentIndex = 0);
      },
      child: _buildScaffold(),
    );
  }

  Widget _buildScaffold() {
    final connections = _connections;
    return Scaffold(
      body: IndexedStack(index: _currentIndex, children: _tabs),
      bottomNavigationBar: connections == null
          ? _navigationBar(requests: 0, unreadChats: 0)
          // Only the bar rebuilds when a request or message arrives.
          : ListenableBuilder(
              listenable: connections,
              builder: (context, _) => _navigationBar(
                requests: connections.incomingCount,
                unreadChats: connections.unreadChatCount,
              ),
            ),
    );
  }

  /// [requests] and [unreadChats] are shown as badges on those tabs.
  Widget _navigationBar({required int requests, required int unreadChats}) {
    return NavigationBar(
      selectedIndex: _currentIndex,
      onDestinationSelected: (index) => setState(() => _currentIndex = index),
      destinations: [
        const NavigationDestination(
          icon: Icon(Icons.favorite_border),
          selectedIcon: Icon(Icons.favorite),
          label: 'Matches',
        ),
        NavigationDestination(
          icon: _badge(const Icon(Icons.inbox_outlined), requests),
          selectedIcon: _badge(const Icon(Icons.inbox), requests),
          label: 'Requests',
        ),
        NavigationDestination(
          icon: _badge(const Icon(Icons.chat_bubble_outline), unreadChats),
          selectedIcon: _badge(const Icon(Icons.chat_bubble), unreadChats),
          label: 'Chats',
        ),
        const NavigationDestination(
          icon: Icon(Icons.person_outline),
          selectedIcon: Icon(Icons.person),
          label: 'Profile',
        ),
      ],
    );
  }

  static Widget _badge(Widget icon, int count) => Badge(
    isLabelVisible: count > 0,
    label: Text(count > 99 ? '99+' : '$count'),
    child: icon,
  );
}
