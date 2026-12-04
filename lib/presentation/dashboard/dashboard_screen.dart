import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/constants/countries.dart';
import '../../core/routes/app_routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../core/widgets/section_title.dart';
import '../../data/mock/mock_data.dart';
import '../../data/models/weather_model.dart';
import '../../logic/auth/auth_cubit.dart';
import '../../logic/auth/auth_state.dart';
import '../../logic/language/language_cubit.dart';
import '../../logic/main_nav/main_nav_cubit.dart';
import '../../logic/weather/weather_cubit.dart';
import '../../logic/weather/weather_state.dart';
import '../scan/scan_history_notice.dart';
import 'home_cards.dart';

/// Home: the farmer's numbers, the weather, how the last 30 days of scans came
/// out, and a tip from the Library. Scans start from the bottom bar's scan
/// button, and the scan list is in Profile, Scan History; the supervisor
/// found both repeated here.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Weather uses the user's saved farm location (country / city).
      final auth = context.read<AuthCubit>();
      final location = auth.state.user?.location ?? '';
      context.read<WeatherCubit>().fetchWeather(location: location);
      if (auth.state.scanHistoryStatus == ScanHistoryStatus.initial ||
          auth.state.scanHistoryStatus == ScanHistoryStatus.failure) {
        auth.refreshScanStats();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthCubit>().state;
    final user = authState.user ?? MockData.currentUser;
    // The photo chosen in Edit Profile, shown as Profile shows it; the
    // initials only stand in when there is none.
    final photo = user.avatarPath;
    final hasPhoto =
        photo != null && photo.isNotEmpty && File(photo).existsSync();

    return BlocListener<AuthCubit, AuthState>(
      listenWhen: (prev, curr) =>
          (prev.user?.location ?? '') != (curr.user?.location ?? ''),
      listener: (context, state) {
        final loc = state.user?.location ?? '';
        context.read<WeatherCubit>().fetchWeather(location: loc);
      },
      child: BlocBuilder<LanguageCubit, String>(
      builder: (context, lang) {
        final isAr = lang.contains('ar') || lang.contains('العربية');
        final healthyPercent = user.totalScans == 0
            ? 100
            : (((user.totalScans - user.diseasesFound) / user.totalScans) * 100)
                .clamp(0, 100)
                .round();

        return Scaffold(
          body: SafeArea(
            child: RefreshIndicator(
              onRefresh: () async {
                final loc =
                    context.read<AuthCubit>().state.user?.location ?? '';
                await Future.wait([
                  context.read<WeatherCubit>().fetchWeather(location: loc),
                  context.read<AuthCubit>().refreshScanStats(),
                ]);
              },
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [AppColors.primaryDark, AppColors.primary],
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(isAr ? 'اهلا,' : 'Welcome,',
                                      style: const TextStyle(
                                          color: Colors.white70, fontSize: 13)),
                                  const SizedBox(height: 2),
                                  Text(
                                    user.fullName,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                              InkWell(
                                borderRadius: BorderRadius.circular(24),
                                onTap: () =>
                                    context.read<MainNavCubit>().goToProfile(),
                                child: CircleAvatar(
                                  key: const Key('home-avatar'),
                                  radius: 22,
                                  backgroundColor:
                                      Colors.white.withValues(alpha: 0.2),
                                  backgroundImage:
                                      hasPhoto ? FileImage(File(photo)) : null,
                                  child: hasPhoto
                                      ? null
                                      : Text(
                                          user.initials,
                                          style: const TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.w700),
                                        ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 20),
                          Row(
                            children: [
                              // All saved scans, like the Healthy share beside
                              // it; tapping it opens them.
                              _HeaderStat(
                                  value: isAr
                                      ? '${user.totalScans}'
                                          .toArabicDigits(true)
                                      : '${user.totalScans}',
                                  label:
                                      isAr ? 'إجمالي الفحوصات' : 'Total Scans',
                                  onTap: () => Navigator.of(context)
                                      .pushNamed(AppRoutes.scanHistory)),
                              const SizedBox(width: 10),
                              BlocBuilder<WeatherCubit, WeatherState>(
                                builder: (context, weatherState) {
                                  // No weather, no risk level: never a default.
                                  String riskText = '—';
                                  if (weatherState is WeatherLoaded) {
                                    final risk = weatherState.weather.riskLevel;
                                    riskText = isAr ? 'منخفض' : 'Low';
                                    if (risk.contains('High')) {
                                      riskText = isAr ? 'مرتفع' : 'High';
                                    } else if (risk.contains('Heat')) {
                                      riskText =
                                          isAr ? 'إجهاد حراري' : 'Heat Stress';
                                    } else if (risk.contains('Growth')) {
                                      riskText = isAr ? 'بارد' : 'Cool';
                                    }
                                  }
                                  return _HeaderStat(
                                      value: riskText,
                                      label: isAr
                                          ? 'مخاطر الفطريات'
                                          : 'Fungal Risk');
                                },
                              ),
                              const SizedBox(width: 10),
                              _HeaderStat(
                                  value: isAr
                                      ? '$healthyPercent٪'.toArabicDigits(true)
                                      : '$healthyPercent%',
                                  label: isAr ? 'نخيل سليم' : 'Healthy'),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // The numbers above come from the scan history, so
                          // a failed load is said here, with a retry.
                          if (authState.scanHistoryStatus ==
                              ScanHistoryStatus.failure) ...[
                            ScanHistoryNotice(
                              status: authState.scanHistoryStatus,
                              hasScans: authState.scanHistory.isNotEmpty,
                              isAr: isAr,
                              onRetry: () =>
                                  context.read<AuthCubit>().refreshScanStats(),
                            ),
                            const SizedBox(height: 12),
                          ],

                          // Weather & Fungal Risk Advisory Section
                          SectionTitle(
                            title: isAr
                                ? 'تحديثات الطقس وإرشادات الزراعة'
                                : 'Weather & Disease Advisory',
                            trailingLabel: isAr ? 'تحديث' : 'Refresh',
                            onTrailingTap: () {
                              final loc = context
                                      .read<AuthCubit>()
                                      .state
                                      .user
                                      ?.location ??
                                  '';
                              context
                                  .read<WeatherCubit>()
                                  .fetchWeather(location: loc);
                            },
                          ),
                          const SizedBox(height: 12),
                          BlocBuilder<WeatherCubit, WeatherState>(
                            builder: (context, state) {
                              if (state is WeatherLoading ||
                                  state is WeatherInitial) {
                                return Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(24),
                                  decoration: BoxDecoration(
                                    color: Theme.of(context).cardColor,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                        color: Theme.of(context).dividerColor),
                                  ),
                                  child: Center(
                                    child: Column(
                                      children: [
                                        const CircularProgressIndicator(
                                            strokeWidth: 2.5),
                                        const SizedBox(height: 12),
                                        Text(
                                          isAr
                                              ? 'جاري جلب بيانات الطقس الحية...'
                                              : 'Fetching live weather data...',
                                          style: const TextStyle(
                                              fontSize: 13, color: Colors.grey),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              } else if (state is WeatherLoaded) {
                                return _WeatherCard(
                                    weather: state.weather, isAr: isAr);
                              } else if (state is WeatherLocationNeeded) {
                                return _WeatherNotice(
                                  key: const Key('weather-location-needed'),
                                  icon: Icons.location_off_rounded,
                                  title: isAr
                                      ? 'الطقس غير متاح'
                                      : 'Weather unavailable',
                                  message: isAr
                                      ? 'حدد موقعك في تفاصيل المزرعة لعرض بيانات الطقس.'
                                      : 'Set your location in Farm Details to see weather data.',
                                  actionLabel: isAr
                                      ? 'تفاصيل المزرعة'
                                      : 'Farm Details',
                                  onAction: () => Navigator.of(context)
                                      .pushNamed(AppRoutes.farmDetails),
                                );
                              } else {
                                return _WeatherNotice(
                                  key: const Key('weather-unavailable'),
                                  icon: Icons.cloud_off_rounded,
                                  title: isAr
                                      ? 'الطقس غير متاح'
                                      : 'Weather unavailable',
                                  message: isAr
                                      ? 'تعذر الوصول لخدمة الطقس، فلن نعرض أرقاماً غير حقيقية.'
                                      : 'The weather service could not be reached, so no numbers are shown.',
                                  actionLabel:
                                      isAr ? 'إعادة المحاولة' : 'Try again',
                                  onAction: () {
                                    final loc = context
                                            .read<AuthCubit>()
                                            .state
                                            .user
                                            ?.location ??
                                        '';
                                    context
                                        .read<WeatherCubit>()
                                        .fetchWeather(location: loc);
                                  },
                                );
                              }
                            },
                          ),
                          const SizedBox(height: 24),
                          FarmHealthCard(
                            scans: authState.scanHistory,
                            isAr: isAr,
                            historyKnown: authState.scanHistoryStatus ==
                                ScanHistoryStatus.ready,
                          ),
                          const SizedBox(height: 24),
                          TipOfTheDayCard(isAr: isAr),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
      ),
    );
  }
}

/// Shown instead of weather values when none are available.
class _WeatherNotice extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  const _WeatherNotice({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: Colors.orange, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: AppTextStyles.body(context, size: 14)
                        .copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(message, style: const TextStyle(fontSize: 13)),
                TextButton(onPressed: onAction, child: Text(actionLabel)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WeatherCard extends StatelessWidget {
  final WeatherModel weather;
  final bool isAr;
  const _WeatherCard({required this.weather, required this.isAr});

  Color _getRiskColor(String risk) {
    if (risk.contains('High')) return Colors.red.shade700;
    if (risk.contains('Heat')) return Colors.orange.shade800;
    if (risk.contains('Growth')) return Colors.blue.shade700;
    return AppColors.primary;
  }

  String _translatedRiskLevel(String risk) {
    if (!isAr) return risk;
    if (risk.contains('High')) return 'خطر فطري مرتفع';
    if (risk.contains('Heat')) return 'تحذير: إجهاد حراري';
    if (risk.contains('Growth')) return 'تباطؤ النمو (طقس بارد)';
    return 'خطر فطري منخفض';
  }

  @override
  Widget build(BuildContext context) {
    final riskColor = _getRiskColor(weather.riskLevel);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Theme.of(context).dividerColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Location & Risk Tag
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: riskColor.withValues(alpha: isDark ? 0.2 : 0.08),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(16)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Icon(Icons.location_on_rounded,
                          size: 18, color: riskColor),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          weather.cityName.isNotEmpty
                              ? (isAr
                                  ? (AppCountries.normalizeToLanguage(
                                          weather.cityName, true) ??
                                      weather.cityName)
                                  : weather.cityName)
                              : (isAr ? 'موقعك الحالي' : 'Your location'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.body(context, size: 14).copyWith(
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? AppColors.textPrimaryDark
                                : AppColors.textPrimaryLight,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: riskColor,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _translatedRiskLevel(weather.riskLevel),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Metrics grid: Temp, Humidity, Wind
                Row(
                  children: [
                    _WeatherMetricItem(
                      icon: Icons.thermostat_rounded,
                      iconColor: Colors.orange.shade700,
                      value: isAr
                          ? '${weather.tempC.round()}°م'.toArabicDigits(true)
                          : '${weather.tempC.round()}°C',
                      label: isAr ? 'حرارة الجو' : 'Temperature',
                      isAr: isAr,
                    ),
                    _WeatherMetricItem(
                      icon: Icons.water_drop_rounded,
                      iconColor: Colors.blue.shade600,
                      value: isAr
                          ? '${weather.humidity}٪'.toArabicDigits(true)
                          : '${weather.humidity}%',
                      label: isAr ? 'نسبة الرطوبة' : 'Humidity',
                      isAr: isAr,
                    ),
                    _WeatherMetricItem(
                      icon: Icons.air_rounded,
                      iconColor: Colors.teal.shade600,
                      value: isAr
                          ? '${weather.windKph.round()} كم/س'
                              .toArabicDigits(true)
                          : '${weather.windKph.round()} km/h',
                      label: isAr ? 'سرعة الرياح' : 'Wind Speed',
                      isAr: isAr,
                    ),
                  ],
                ),

                const SizedBox(height: 16),
                const Divider(height: 1),
                const SizedBox(height: 14),

                // Recommendation Header
                Row(
                  children: [
                    Icon(Icons.health_and_safety_outlined,
                        color: riskColor, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      isAr
                          ? 'الإجراء الوقائي الموصى به:'
                          : 'Recommended Action:',
                      style: AppTextStyles.body(context, size: 13.5).copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Action detail box
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.05)
                        : riskColor.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: riskColor.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Text(
                    isAr
                        ? weather.actionRecommendationAr
                        : weather.actionRecommendationEn,
                    style: AppTextStyles.body(context, size: 12.5).copyWith(
                      height: 1.4,
                      color:
                          isDark ? Colors.white70 : AppColors.textPrimaryLight,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WeatherMetricItem extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String value;
  final String label;
  final bool isAr;

  const _WeatherMetricItem({
    required this.icon,
    required this.iconColor,
    required this.value,
    required this.label,
    this.isAr = false,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: iconColor),
              const SizedBox(width: 4),
              Text(
                value,
                textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: Theme.of(context).hintColor,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _HeaderStat extends StatelessWidget {
  final String value;
  final String label;
  final VoidCallback? onTap;
  const _HeaderStat({required this.value, required this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Column(
              children: [
                Text(
                  value,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(label,
                    textAlign: TextAlign.center,
                    style:
                        const TextStyle(color: Colors.white70, fontSize: 11)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
