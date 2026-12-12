import 'package:flutter/material.dart';

import '../core/services/api_service.dart';
import '../core/services/auth_storage.dart';
import '../core/services/session_data.dart';
import 'login_screen.dart';
import 'main_navigation_screen.dart';

class SessionStartScreen extends StatefulWidget {
  const SessionStartScreen({super.key});

  @override
  State<SessionStartScreen> createState() => _SessionStartScreenState();
}

class _SessionStartScreenState extends State<SessionStartScreen> {
  String? _error;
  bool _signingOut = false;
  bool _canContinueOffline = false;

  @override
  void initState() {
    super.initState();
    _verify();
  }

  Future<void> _login({String? notice}) async {
    if (_signingOut) return;
    setState(() => _signingOut = true);
    await SessionData.signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => LoginScreen(notice: notice)),
      (_) => false,
    );
  }

  Future<void> _continueOffline() async {
    await SessionData.prepareForNavigation();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const MainNavigationScreen()),
    );
  }

  Future<void> _verify() async {
    setState(() {
      _error = null;
      _canContinueOffline = false;
    });
    try {
      final user = await ApiService.getMe();
      if (!mounted) return;
      await AuthStorage.saveUser(user);
      await SessionData.prepareForNavigation();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const MainNavigationScreen()),
      );
    } on ApiFailure catch (e) {
      if (!mounted) return;
      if (e.isStaleSession) return;
      if (e.statusCode == 401 || e.statusCode == 404) {
        await _login(notice: 'Sesi telah berakhir. Silakan masuk kembali.');
      } else {
        final cachedUser = await AuthStorage.getUser();
        if (!mounted) return;
        // Pisahkan timeout / offline / 5xx dari sesi invalid: pertahankan token & beri opsi retry
        setState(() {
          _error = e.message;
          _canContinueOffline = cachedUser != null;
        });
      }
    } catch (_) {
      final cachedUser = await AuthStorage.getUser();
      if (mounted) {
        setState(() {
          _error = 'Sesi belum dapat diverifikasi.';
          _canContinueOffline = cachedUser != null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return Scaffold(
      appBar: AppBar(title: const Text('Verifikasi sesi')),
      body: Center(
        child: error == null || _signingOut
            ? const CircularProgressIndicator()
            : Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(error, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _verify,
                      child: const Text('Coba lagi'),
                    ),
                    if (_canContinueOffline) ...[
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: _continueOffline,
                        child: const Text('Lanjut Mode Offline'),
                      ),
                    ],
                    TextButton(
                      onPressed: () => _login(),
                      child: const Text('Keluar dari akun'),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
