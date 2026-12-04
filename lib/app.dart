import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'core/routes/app_router.dart';
import 'core/routes/app_routes.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/theme_switch_fader.dart';
import 'data/repositories/app_preferences.dart';
import 'logic/auth/auth_cubit.dart';
import 'logic/language/language_cubit.dart';
import 'logic/library/library_cubit.dart';
import 'logic/main_nav/main_nav_cubit.dart';
import 'logic/theme/theme_cubit.dart';
import 'logic/theme/theme_state.dart';
import 'logic/scan/scan_cubit.dart';
import 'logic/weather/weather_cubit.dart';

class PalmSenseApp extends StatelessWidget {
  final AppPreferences preferences;

  const PalmSenseApp({super.key, required this.preferences});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => AuthCubit()),
        BlocProvider(create: (_) => ThemeCubit(preferences: preferences)),
        BlocProvider(create: (_) => MainNavCubit()),
        BlocProvider(create: (_) => LibraryCubit()),
        BlocProvider(create: (_) => LanguageCubit(preferences: preferences)),
        BlocProvider(
            create: (ctx) => ScanCubit(authCubit: ctx.read<AuthCubit>())),
        BlocProvider(create: (_) => WeatherCubit()),
      ],
      child: BlocBuilder<ThemeCubit, AppThemeState>(
        builder: (context, themeState) {
          return BlocBuilder<LanguageCubit, String>(
            builder: (context, language) {
              // The fader animates the change; ThemeData itself switches at
              // once instead of being rebuilt on every animation frame.
              return ThemeSwitchFader(
                themeMode: themeState.themeMode,
                child: MaterialApp(
                  title: 'PalmSense',
                  debugShowCheckedModeBanner: false,
                  theme: AppTheme.light,
                  darkTheme: AppTheme.dark,
                  themeMode: themeState.themeMode,
                  themeAnimationDuration: Duration.zero,
                  initialRoute: AppRoutes.splash,
                  onGenerateRoute: AppRouter.onGenerateRoute,
                  locale: LanguageCubit.localeFor(language),
                  supportedLocales: const [Locale('en'), Locale('ar')],
                  localizationsDelegates: const [
                    GlobalMaterialLocalizations.delegate,
                    GlobalWidgetsLocalizations.delegate,
                    GlobalCupertinoLocalizations.delegate,
                  ],
                  builder: (context, child) {
                    return Directionality(
                      textDirection: LanguageCubit.directionFor(language),
                      child: child!,
                    );
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}
