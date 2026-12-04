import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/routes/app_routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../logic/auth/auth_cubit.dart';
import '../../logic/auth/auth_state.dart';
import '../../logic/language/language_cubit.dart';
import '../scan/prediction_color.dart';
import '../scan/scan_history_notice.dart';
import '../scan/scan_thumbnail.dart';

class ScanHistoryScreen extends StatefulWidget {
  const ScanHistoryScreen({super.key});

  @override
  State<ScanHistoryScreen> createState() => _ScanHistoryScreenState();
}

class _ScanHistoryScreenState extends State<ScanHistoryScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadScans();
    });
  }

  Future<void> _loadScans() => context.read<AuthCubit>().refreshScanStats();

  Future<void> _confirmClearHistory(BuildContext context, bool isAr) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isAr ? 'مسح سجل الفحوصات؟' : 'Clear Scan History?'),
        content: Text(
          isAr
              ? 'سيؤدي هذا إلى حذف جميع الفحوصات المحفوظة نهائياً. لا يمكن التراجع عن هذا الإجراء.'
              : 'This will permanently delete all your saved scans. This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: Text(isAr ? 'مسح الكل' : 'Clear All'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final cleared = await context.read<AuthCubit>().clearScanHistory();
    if (!mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            cleared
                ? (isAr ? 'تم مسح سجل الفحوصات' : 'Scan history cleared')
                : (isAr
                    ? 'تعذر مسح سجل الفحوصات'
                    : 'Could not clear scan history'),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final history = context.watch<AuthCubit>().state;
    final scans = history.scanHistory;
    return BlocBuilder<LanguageCubit, String>(
      builder: (context, lang) {
        final isAr = lang.contains('ar') || lang.contains('العربية');

        return Scaffold(
          appBar: AppBar(
            title: Text(isAr ? 'سجل الفحوصات' : 'Scan History'),
            actions: [
              if (scans.isNotEmpty)
                IconButton(
                  key: const Key('clear-scan-history-button'),
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () => _confirmClearHistory(context, isAr),
                  tooltip: isAr ? 'مسح السجل' : 'Clear History',
                ),
              IconButton(
                icon: const Icon(Icons.refresh),
                onPressed: _loadScans,
                tooltip: isAr ? 'تحديث' : 'Refresh',
              ),
            ],
          ),
          body: Column(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: ScanHistoryNotice(
                status: history.scanHistoryStatus,
                hasScans: scans.isNotEmpty,
                isAr: isAr,
                onRetry: _loadScans,
              ),
            ),
            Expanded(
                child: scans.isEmpty
                    ? (history.scanHistoryStatus == ScanHistoryStatus.ready
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(32),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.history_outlined,
                                      size: 64,
                                      color: Theme.of(context).disabledColor),
                                  const SizedBox(height: 16),
                                  Text(
                                    isAr
                                        ? 'لا يوجد سجل فحوصات حتى الآن'
                                        : 'No Scan History Yet',
                                    style: AppTextStyles.heading(context,
                                        size: 18),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    isAr
                                        ? 'سيتم حفظ جميع فحوصات أمراض سعف النخيل في قاعدة البيانات وعرضها هنا.'
                                        : 'All your palm leaf disease scans will be saved to your database and displayed here.',
                                    textAlign: TextAlign.center,
                                    style: AppTextStyles.caption(context,
                                        size: 13),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : const SizedBox.shrink())
                    : RefreshIndicator(
                        onRefresh: _loadScans,
                        child: ListView.separated(
                          padding: const EdgeInsets.all(20),
                          itemCount: scans.length,
                          physics: const AlwaysScrollableScrollPhysics(),
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 12),
                          itemBuilder: (context, i) {
                            final scan = scans[i];
                            final isHealthy = scan.disease.id == 'healthy';
                            // Classifier rows have no measured severity.
                            final severityLabel =
                                switch (scan.disease.severity) {
                              'Critical' => isAr ? 'حرج' : 'Critical',
                              'High' => isAr ? 'عالي' : 'High',
                              'Medium' => isAr ? 'متوسط' : 'Medium',
                              'Low' => isAr ? 'منخفض' : 'Low',
                              _ => null,
                            };

                            return InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () async {
                                final auth = context.read<AuthCubit>();
                                final owner = auth.state.user?.email;
                                await Navigator.of(context).pushNamed(
                                    AppRoutes.results,
                                    arguments: scan);
                                if (!auth.isClosed &&
                                    owner != null &&
                                    auth.state.user?.email == owner) {
                                  await auth.refreshScanStats();
                                }
                              },
                              child: Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Theme.of(context).cardColor,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                      color: Theme.of(context).dividerColor),
                                ),
                                child: Row(
                                  children: [
                                    ScanThumbnail(
                                      scan: scan,
                                      size: 48,
                                      fallback: Container(
                                        width: 48,
                                        height: 48,
                                        decoration: BoxDecoration(
                                          color: isHealthy
                                              ? Colors.green
                                                  .withValues(alpha: 0.15)
                                              : scan.disease.swatch
                                                  .withValues(alpha: 0.25),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: Icon(
                                          isHealthy
                                              ? Icons.check_circle
                                              : scan.disease.icon,
                                          color: isHealthy
                                              ? Colors.green
                                              : scan.disease.swatch,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            scan.disease.getName(isAr),
                                            style: AppTextStyles.body(context,
                                                    size: 14)
                                                .copyWith(
                                                    fontWeight:
                                                        FontWeight.w700),
                                          ),
                                          const SizedBox(height: 4),
                                          // Same bar and colors as Home.
                                          Row(
                                            children: [
                                              Expanded(
                                                child: ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  child:
                                                      LinearProgressIndicator(
                                                    key: Key(
                                                        'history-confidence-bar-${scan.id}'),
                                                    value:
                                                        scan.confidence / 100,
                                                    minHeight: 5,
                                                    backgroundColor:
                                                        Theme.of(context)
                                                            .dividerColor,
                                                    valueColor:
                                                        AlwaysStoppedAnimation(
                                                      predictionColor(
                                                          healthy: isHealthy),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Text(
                                                isAr
                                                    ? '${scan.confidence.round()}٪'
                                                        .toArabicDigits(true)
                                                    : '${scan.confidence.round()}%',
                                                style: AppTextStyles.caption(
                                                    context,
                                                    size: 12),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            '${scan.blockLabel} · ${scan.localSavedLabel}'
                                                .toArabicDigits(isAr),
                                            style: AppTextStyles.caption(
                                                context,
                                                size: 12),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (severityLabel != null)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 9, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: isHealthy
                                              ? Colors.green
                                                  .withValues(alpha: 0.15)
                                              : AppColors.severityBg(
                                                  scan.disease.severity),
                                          borderRadius:
                                              BorderRadius.circular(20),
                                        ),
                                        child: Text(
                                          severityLabel,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: isHealthy
                                                ? Colors.green
                                                : AppColors.severityColor(
                                                    scan.disease.severity),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      )),
          ]),
        );
      },
    );
  }
}
