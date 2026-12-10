import 'dart:async';

import 'package:flutter/material.dart';

import '../core/services/auth_storage.dart';
import '../core/services/event_store.dart';
import '../core/services/session_data.dart';
import '../repositories/proposal_repository.dart';
import '../repositories/sponsor_repository.dart';
import '../services/notification_service.dart';
import 'event_list_screen.dart';
import 'home_screen.dart';
import 'login_screen.dart';
import 'notification_screen.dart';
import 'profile_screen.dart';
import 'proposal_screen.dart';

class MainNavigationScreen extends StatefulWidget {
  final int initialIndex;

  const MainNavigationScreen({super.key, this.initialIndex = 0});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen>
    with WidgetsBindingObserver {
  late int _currentIndex;
  final _events = EventStore();
  bool _signingOut = false;
  bool _sessionReady = false;
  Timer? _notificationTick;

  @override
  void initState() {
    super.initState();
    EventStore.bindActiveInstance(_events);
    WidgetsBinding.instance.addObserver(this);
    NotificationService.instance.navigationNotice.addListener(
      _showNavigationNotice,
    );
    _notificationTick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!_sessionReady ||
          _signingOut ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      unawaited(NotificationService.instance.reconcileCachedSchedules());
      if (_events.error != null && !_events.loading) {
        unawaited(_events.refresh());
      }
    });
    _currentIndex = widget.initialIndex;
    AuthStorage.expiredSession.addListener(_handleExpiredSession);
    unawaited(_bootstrapSession());
  }

  /// Menunggu verifikasi owner & persiapan repository secara serial sebelum
  /// merender tab atau memicu refresh/navigasi notifikasi (Task P2.3 Langkah 1).
  Future<void> _bootstrapSession() async {
    final startEpoch = AuthStorage.sessionEpoch;
    await SessionData.prepareForNavigation();
    if (!mounted || _signingOut) return;
    if (startEpoch != AuthStorage.sessionEpoch &&
        AuthStorage.cachedToken == null) {
      return;
    }

    setState(() {
      _sessionReady = true;
    });

    unawaited(_events.refresh());
    unawaited(NotificationService.instance.reconcileCachedSchedules());
    final token = AuthStorage.cachedToken;
    if (token != null && token.isNotEmpty) {
      unawaited(ProposalRepository.instance.refreshProposalStatuses());
      unawaited(SponsorRepository.instance.refreshSavedSponsors());
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_signingOut) {
        unawaited(NotificationService.instance.processPendingNavigation());
      }
    });
  }

  @override
  void dispose() {
    _notificationTick?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    NotificationService.instance.navigationNotice.removeListener(
      _showNavigationNotice,
    );
    AuthStorage.expiredSession.removeListener(_handleExpiredSession);
    EventStore.unbindActiveInstance(_events);
    _events.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _sessionReady && !_signingOut) {
      unawaited(_events.refresh());
      unawaited(NotificationService.instance.reconcileCachedSchedules());
      unawaited(NotificationService.instance.processPendingNavigation());
    }
  }

  void _showNavigationNotice() {
    final notice = NotificationService.instance.navigationNotice.value;
    if (!mounted || notice == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _sessionReady) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(notice)));
      }
    });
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
    if (!_sessionReady) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final screens = [
      HomeScreen(events: _events, onNavigateToTab: _onTabSelected),
      EventListScreen(events: _events, onOpenProfile: () => _onTabSelected(4)),
      ProposalScreen(events: _events, onOpenProfile: () => _onTabSelected(4)),
      const NotificationScreen(),
      ProfileScreen(events: _events, onOpenProposals: () => _onTabSelected(2)),
    ];

    return Scaffold(
      body: IndexedStack(index: _currentIndex, children: screens),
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
          selectedLabelStyle: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 11,
          ),
          unselectedLabelStyle: const TextStyle(
            fontWeight: FontWeight.w500,
            fontSize: 11,
          ),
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
