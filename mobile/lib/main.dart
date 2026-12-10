import 'package:flutter/material.dart';

import 'core/constants/api_constants.dart';
import 'core/constants/app_colors.dart';
import 'core/services/auth_storage.dart';
import 'repositories/kebutuhan_repository.dart';
import 'repositories/notification_repository.dart';
import 'repositories/proposal_repository.dart';
import 'routes/route_generator.dart';
import 'screens/login_screen.dart';
import 'screens/session_start_screen.dart';
import 'services/notification_service.dart';

void main() => bootstrap();

Future<void> bootstrap({bool initializeMessaging = true}) async {
  WidgetsFlutterBinding.ensureInitialized();

  // Inisialisasi Firebase & layanan notifikasi FCM (khusus Android saat runtime)
  if (initializeMessaging) {
    await NotificationService.instance.init();
  } else {
    await NotificationService.instance.initializeLocalDevice();
  }

  // Deteksi dan inisialisasi URL API backend
  await ApiConstants.init();

  // Periksa apakah token autentikasi sudah tersimpan
  final token = await AuthStorage.getToken();
  final isLoggedIn = token != null && token.isNotEmpty;

  // Muat data lokal persisten (kebutuhan, proposal, notifikasi) untuk dukungan offline & sinkronisasi
  await KebutuhanRepository().initLocalStorage();
  await ProposalRepository.instance.initLocalStorage();
  await NotificationRepository.instance.initLocalStorage();

  runApp(SpontanApp(isLoggedIn: isLoggedIn));
}

class SpontanApp extends StatelessWidget {
  final bool isLoggedIn;

  const SpontanApp({super.key, required this.isLoggedIn});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SPONTAN',
      debugShowCheckedModeBanner: false,
      navigatorKey: NotificationService.instance.navigatorKey,
      // Modul 2: RouteGenerator mendaftarkan rute AppRoutes.kebutuhan
      // dan AppRoutes.kebutuhanTambah. Rute Modul 1 juga terdaftar di sana
      // namun navigasi Modul 1 tetap menggunakan Navigator.push seperti semula.
      onGenerateRoute: RouteGenerator.onGenerateRoute,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: AppColors.background,
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.primary,
          primary: AppColors.primary,
          secondary: AppColors.accent,
          surface: AppColors.surface,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: AppColors.surface,
          elevation: 0,
          scrolledUnderElevation: 0.5,
          iconTheme: IconThemeData(color: AppColors.textPrimary),
          titleTextStyle: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        cardTheme: CardThemeData(
          color: AppColors.surface,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: AppColors.border),
          ),
        ),
      ),
      home: isLoggedIn ? const SessionStartScreen() : const LoginScreen(),
    );
  }
}
