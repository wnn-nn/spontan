import 'dart:async';

import 'package:flutter/material.dart';

import '../core/services/event_store.dart';
import '../core/services/auth_storage.dart';
import '../core/services/session_data.dart';
import '../services/notification_service.dart';
import 'login_screen.dart';
import 'event_list_screen.dart';
import 'home_screen.dart';
import 'notification_screen.dart';
import 'profile_screen.dart';
import 'proposal_screen.dart';

class MainNavigationScreen extends StatefulWidget {
  final int initialIndex;

  const MainNavigationScreen({super.key, this.initialIndex = 0});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  late int _currentIndex;
  final _events = EventStore();
  bool _signingOut = false;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    unawaited(SessionData.prepareForNavigation());
    AuthStorage.expiredSession.addListener(_handleExpiredSession);
    unawaited(_events.refresh());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(NotificationService.instance.processPendingNavigation());
    });
  }

  @override
  void dispose() {
    AuthStorage.expiredSession.removeListener(_handleExpiredSession);
    _events.dispose();
    super.dispose();
  }

  Future<void> _handleExpiredSession() async {
    if (AuthStorage.expiredSession.value == null || _signingOut) return;
    _signingOut = true;
    await SessionData.signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => const LoginScreen(
          notice: 'Sesi telah berakhir. Silakan masuk kembali.',
        ),
      ),
      (_) => false,
    );
  }

  void _onTabSelected(int index) {
    setState(() {
      _currentIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      HomeScreen(events: _events, onNavigateToTab: _onTabSelected),
      EventListScreen(events: _events, onOpenProfile: () => _onTabSelected(4)),
      ProposalScreen(events: _events, onOpenProfile: () => _onTabSelected(4)),
      const NotificationScreen(),
      const ProfileScreen(),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: screens,
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Color(0xFF0E2756),
          boxShadow: [
            BoxShadow(
              color: Colors.black26,
              blurRadius: 10,
              offset: Offset(0, -2),
            ),
          ],
        ),
        child: BottomNavigationBar(
          currentIndex: _currentIndex,
          onTap: _onTabSelected,
          type: BottomNavigationBarType.fixed,
          backgroundColor: const Color(0xFF0E2756),
          selectedItemColor: Colors.white,
          unselectedItemColor: const Color(0xFF869DBB),
          selectedLabelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
          unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 11),
          elevation: 0,
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.home_outlined),
              activeIcon: Icon(Icons.home_outlined),
              label: 'Beranda',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.calendar_today_outlined),
              activeIcon: Icon(Icons.calendar_today_outlined),
              label: 'Event',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.description_outlined),
              activeIcon: Icon(Icons.description_outlined),
              label: 'Proposal',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.notifications_none_outlined),
              activeIcon: Icon(Icons.notifications_none_outlined),
              label: 'Notifikasi',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.person_outline),
              activeIcon: Icon(Icons.person_outline),
              label: 'Profil',
            ),
          ],
        ),
      ),
    );
  }
}
