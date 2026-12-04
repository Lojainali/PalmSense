import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/constants/api_constants.dart';
import '../../data/models/disease_model.dart';
import '../../data/models/scan_model.dart';
import '../../data/repositories/auth_repository.dart';
import '../../data/repositories/scan_repository.dart';
import '../../data/models/user_model.dart';
import '../../logic/auth/auth_cubit.dart';
import '../../logic/weather/weather_cubit.dart';
import '../../logic/weather/weather_state.dart';
import '../../presentation/assistant/assistant_screen.dart';
import '../../presentation/auth/login_screen.dart';
import '../../presentation/auth/signup_screen.dart';
import '../../presentation/library/disease_detail_screen.dart';
import '../../presentation/main_shell/main_shell.dart';
import '../../presentation/profile/edit_profile_screen.dart';
import '../../presentation/profile/farm_details_screen.dart';
import '../../presentation/profile/language_screen.dart';
import '../../presentation/profile/scan_history_screen.dart';
import '../../presentation/scan/camera_screen.dart';
import '../../presentation/scan/results_screen.dart';
import '../../core/theme/app_colors.dart';
import 'app_routes.dart';

class AppRouter {
  AppRouter._();

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    switch (settings.name) {
      case AppRoutes.splash:
        return MaterialPageRoute(
            builder: (_) => const SplashScreen(), settings: settings);

      case AppRoutes.login:
        return MaterialPageRoute(
            builder: (_) => const LoginScreen(), settings: settings);

      case AppRoutes.signUp:
        return MaterialPageRoute(
            builder: (_) => const SignUpScreen(), settings: settings);

      case AppRoutes.mainShell:
        return MaterialPageRoute(
            builder: (_) => const MainShell(), settings: settings);

      case AppRoutes.camera:
        return MaterialPageRoute(
            builder: (_) => const CameraScreen(), settings: settings);

      case AppRoutes.results:
        final scan = settings.arguments as ScanModel;
        return MaterialPageRoute(
            builder: (context) => ResultsScreen(
                scan: scan,
                userEmail: context.read<AuthCubit>().state.user?.email ?? ''),
            settings: settings);

      case AppRoutes.assistant:
        return MaterialPageRoute(
            builder: (context) => AssistantScreen(currentWeather: () {
                  final weather = context.read<WeatherCubit>().state;
                  return weather is WeatherLoaded ? weather.weather : null;
                }),
            settings: settings);

      case AppRoutes.diseaseDetail:
        final disease = settings.arguments as DiseaseModel;
        return MaterialPageRoute(
            builder: (_) => DiseaseDetailScreen(disease: disease),
            settings: settings);

      case AppRoutes.editProfile:
        return MaterialPageRoute(
            builder: (_) => const EditProfileScreen(), settings: settings);

      case AppRoutes.farmDetails:
        return MaterialPageRoute(
            builder: (_) => const FarmDetailsScreen(), settings: settings);

      case AppRoutes.scanHistory:
        return MaterialPageRoute(
            builder: (_) => const ScanHistoryScreen(), settings: settings);

      case AppRoutes.language:
        return MaterialPageRoute(
            builder: (_) => const LanguageScreen(), settings: settings);

      default:
        return MaterialPageRoute(
          builder: (_) => Scaffold(
            body: Center(child: Text('No route defined for ${settings.name}')),
          ),
          settings: settings,
        );
    }
  }
}

/// Auto-login splash screen.
/// On launch it checks if a device session was saved previously.
/// - No saved session            -> Login screen.
/// - Saved session, user exists  -> Home with full profile data.
/// - Saved session, server down  -> Home with basic info (session is KEPT).
/// - Saved session, user deleted, signed out or expired, or saved without a
///   sign-in token               -> session cleared, Login screen.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _checkSession();
  }

  Future<void> _checkSession() async {
    final session = await DeviceSessionService.getSavedSession();
    // The saved sign-in token is never printed.
    debugPrint('SplashScreen -> saved session: ${session?['email']}');

    if (!mounted) return;

    if (session == null) {
      Navigator.of(context).pushReplacementNamed(AppRoutes.login);
      return;
    }

    final email = session['email']!;
    final fullName = session['fullName'] ?? '';
    final token = session['token'] ?? '';

    // A session saved before the server issued sign-in tokens cannot prove
    // the account any more: sign in once again.
    if (token.isEmpty) {
      await DeviceSessionService.clearSession();
      if (!mounted) return;
      Navigator.of(context).pushReplacementNamed(AppRoutes.login);
      return;
    }
    ApiSession.token = token;

    // Try to restore full profile from the server.
    // If the server is unreachable (network error), fall back to saved session data.
    // Only redirect to Login if the server confirms the user no longer exists (404).
    try {
      final authRepo = AuthRepository();
      final scanRepo = ScanRepository();

      Map<String, dynamic>? userDoc;
      bool serverReachable = true;

      try {
        userDoc = await authRepo.getUserDoc(email: email);
      } catch (networkErr) {
        // Server is down / unreachable — keep the session and load offline
        debugPrint(
            'SplashScreen -> server unreachable: $networkErr. Using cached session.');
        serverReachable = false;
      }

      if (!mounted) return;

      // Server says the account was deleted or the sign-in ended → clear and
      // go to Login.
      if (serverReachable && userDoc == null) {
        debugPrint(
            'SplashScreen -> Saved session is no longer valid. Clearing device session.');
        ApiSession.token = null;
        await DeviceSessionService.clearSession();
        if (!mounted) return;
        Navigator.of(context).pushReplacementNamed(AppRoutes.login);
        return;
      }

      // Build user from server data (or fallback to saved session values)
      int totalScans = 0;
      int diseases = 0;
      List<ScanModel>? scanHistory;
      try {
        final history = await scanRepo.fetchScanHistory(userEmail: email);
        scanHistory = history;
        totalScans = history.length;
        diseases = history.where((s) => s.isDiseaseResult).length;
      } catch (_) {}

      final user = UserModel(
        fullName: (userDoc?['fullName'] as String?) ?? fullName,
        email: (userDoc?['email'] as String?) ?? email,
        farmName: (userDoc?['farmName'] as String?) ?? 'Main Grove',
        location: (userDoc?['location'] as String?) ?? 'Egypt',
        totalScans: totalScans,
        diseasesFound: diseases,
        farmBlocks: (userDoc?['farmBlocks'] as int?) ?? 1,
        totalPalmCount: (userDoc?['totalPalmCount'] as num?)?.toInt(),
      );

      if (!mounted) return;
      await context
          .read<AuthCubit>()
          .restoreSession(user, scanHistory: scanHistory);
      if (!mounted) return;
      Navigator.of(context).pushReplacementNamed(AppRoutes.mainShell);
    } catch (e) {
      // Unexpected error — still don't wipe session; just go to Login temporarily
      debugPrint('SplashScreen -> unexpected error: $e');
      if (!mounted) return;
      Navigator.of(context).pushReplacementNamed(AppRoutes.login);
    }
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: AppColors.primaryDark,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.eco, color: Colors.white, size: 56),
            SizedBox(height: 16),
            Text(
              'PalmSense',
              style: TextStyle(
                color: Colors.white,
                fontSize: 28,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
              ),
            ),
            SizedBox(height: 32),
            CircularProgressIndicator(color: Colors.white70, strokeWidth: 2.5),
          ],
        ),
      ),
    );
  }
}
