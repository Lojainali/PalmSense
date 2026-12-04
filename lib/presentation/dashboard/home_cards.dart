import 'package:flutter/material.dart';
import '../../core/routes/app_routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../core/widgets/section_title.dart';
import '../../data/mock/mock_data.dart';
import '../../data/models/disease_model.dart';
import '../../data/models/scan_model.dart';

BoxDecoration _cardDecoration(BuildContext context) => BoxDecoration(
      color: Theme.of(context).cardColor,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: Theme.of(context).dividerColor),
    );

/// How the farmer's scans of the last 30 days came out, class by class. A
/// summary rather than a list: the scans themselves are in Scan History.
class FarmHealthCard extends StatelessWidget {
  static const days = 30;

  final List<ScanModel> scans;
  final bool isAr;

  /// False while the history has not loaded, so no "no scans" is claimed.
  final bool historyKnown;
  final DateTime? now;

  const FarmHealthCard({
    super.key,
    required this.scans,
    required this.isAr,
    required this.historyKnown,
    this.now,
  });

  @override
  Widget build(BuildContext context) {
    final since = (now ?? DateTime.now()).subtract(const Duration(days: days));
    final recent = scans
        .where((scan) => scan.savedAt != null && scan.savedAt!.isAfter(since))
        // A photo with no palm leaf says nothing about the farm's health.
        .where((scan) => !scan.notPalmLeaf)
        .toList();
    if (recent.isEmpty && !historyKnown) return const SizedBox.shrink();
    final counts = <String, ({DiseaseModel disease, int count})>{};
    for (final scan in recent) {
      final count = counts[scan.disease.id]?.count ?? 0;
      counts[scan.disease.id] = (disease: scan.disease, count: count + 1);
    }
    final rows = counts.values.toList()
      ..sort((a, b) => b.count.compareTo(a.count));
    final total = recent.length;

    return Column(
      key: const Key('farm-health'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(title: isAr ? 'صحة مزرعتك' : 'Farm Health'),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: _cardDecoration(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isAr
                    ? 'آخر ${days.toArabicDigits(true)} يومًا · عدد الفحوصات: ${total.toArabicDigits(true)}'
                    : 'Last $days days · $total scan${total == 1 ? '' : 's'}',
                style: AppTextStyles.caption(context, size: 12),
              ),
              const SizedBox(height: 12),
              if (rows.isEmpty)
                Text(isAr
                    ? 'لا توجد فحوصات في آخر ${days.toArabicDigits(true)} يومًا. اضغط زر الفحص بالأسفل للبدء.'
                    : 'No scans in the last $days days. Tap the scan button below to start.')
              else ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    height: 12,
                    child: Row(children: [
                      for (final row in rows)
                        Expanded(
                            flex: row.count,
                            child: ColoredBox(color: row.disease.swatch)),
                    ]),
                  ),
                ),
                const SizedBox(height: 12),
                for (final row in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                            color: row.disease.swatch, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                          child: Text(row.disease.getName(isAr),
                              style: AppTextStyles.body(context, size: 14))),
                      Text('${row.count}'.toArabicDigits(isAr),
                          style: AppTextStyles.body(context, size: 14)
                              .copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 44,
                        child: Text(
                            isAr
                                ? '${(row.count * 100 / total).round()}٪'
                                    .toArabicDigits(true)
                                : '${(row.count * 100 / total).round()}%',
                            textAlign: TextAlign.end,
                            style: AppTextStyles.caption(context, size: 12)),
                      ),
                    ]),
                  ),
                // Same care as the rest of the app: a model result is not a
                // confirmed disease.
                Text(
                    isAr
                        ? 'حسب نتائج الموديل، وليست تشخيصًا مؤكدًا.'
                        : "From the model's results; not confirmed diagnoses.",
                    style: AppTextStyles.caption(context, size: 11)),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// One prevention or care step from the Library each day, in turn, with a
/// link to its entry. It is knowledge to read, not the weather card's advice
/// for today, and its text is the Library's own.
class TipOfTheDayCard extends StatelessWidget {
  final bool isAr;
  final DateTime? today;

  const TipOfTheDayCard({super.key, required this.isAr, this.today});

  static List<({DiseaseModel disease, int step})> get tips => [
        for (final disease in MockData.diseaseLibrary)
          for (var step = 0;
              step < disease.preventionAndControlEn.length &&
                  step < disease.preventionAndControlAr.length;
              step++)
            (disease: disease, step: step),
      ];

  static ({DiseaseModel disease, int step}) tipFor(DateTime day) {
    final all = tips;
    final dayNumber =
        DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/
            Duration.millisecondsPerDay;
    return all[dayNumber % all.length];
  }

  @override
  Widget build(BuildContext context) {
    final tip = tipFor(today ?? DateTime.now());
    final name = tip.disease.getName(isAr);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? AppColors.accent : AppColors.primary;
    return Column(
      key: const Key('tip-of-the-day'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(title: isAr ? 'معلومة اليوم' : 'Tip of the day'),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          decoration: _cardDecoration(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(Icons.lightbulb_outline_rounded, color: accent, size: 20),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(name,
                        style: AppTextStyles.caption(context, size: 12))),
              ]),
              const SizedBox(height: 8),
              Text(tip.disease.getPreventionAndControl(isAr)[tip.step],
                  style: AppTextStyles.body(context, size: 14)),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pushNamed(
                      AppRoutes.diseaseDetail,
                      arguments: tip.disease),
                  child: Text(isAr ? 'اقرأ عن $name' : 'Read about $name',
                      style: TextStyle(color: accent)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
