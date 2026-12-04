import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../core/widgets/severity_badge.dart';
import '../../data/models/disease_model.dart';
import '../../logic/language/language_cubit.dart';
import '../../logic/read_aloud/read_aloud_cubit.dart';
import '../scan/listen_button.dart';

class DiseaseDetailScreen extends StatelessWidget {
  final DiseaseModel disease;
  const DiseaseDetailScreen({super.key, required this.disease});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return BlocProvider(
      create: (_) => ReadAloudCubit(),
      child: BlocBuilder<LanguageCubit, String>(
      builder: (context, lang) {
        final isAr = lang.contains('ar') || lang.contains('العربية');

        return Scaffold(
          appBar: AppBar(
            title: Text(disease.getName(isAr)),
            centerTitle: false,
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header Card with Cover Image replacing the symbol icon
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Theme.of(context).cardColor,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Theme.of(context).dividerColor),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 68,
                        height: 68,
                        decoration: BoxDecoration(
                          color: disease.swatch.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: disease.imageUrl.isNotEmpty
                              ? Image.network(
                                  disease.imageUrl,
                                  width: 68,
                                  height: 68,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Icon(
                                      disease.icon,
                                      color: disease.swatch,
                                      size: 32),
                                )
                              : Icon(disease.icon,
                                  color: disease.swatch, size: 32),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    disease.getName(isAr),
                                    style: AppTextStyles.heading(context,
                                        size: 18),
                                  ),
                                ),
                                ListenButton(
                                  card: 'lib-header',
                                  lines: [
                                    disease.getName(isAr),
                                    isAr
                                        ? '${disease.recordedCases.toArabicDigits(true)} حالات مسجلة'
                                        : '${disease.recordedCases} cases recorded',
                                  ],
                                  isArabic: isAr,
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              disease.scientificName,
                              style: AppTextStyles.caption(context, size: 13)
                                  .copyWith(fontStyle: FontStyle.italic),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                SeverityBadge(severity: disease.severity),
                                const SizedBox(width: 10),
                                Text(
                                  isAr
                                      ? '${disease.recordedCases.toArabicDigits(true)} حالات مسجلة'
                                      : '${disease.recordedCases} cases recorded',
                                  style:
                                      AppTextStyles.caption(context, size: 12),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 24),

                // 1. Overview + Cover Image
                _DetailSection(
                  title: isAr ? 'نظرة عامة' : 'Overview',
                  icon: Icons.info_outline_rounded,
                  iconColor: AppColors.primary,
                  trailing: ListenButton(
                      card: 'lib-overview',
                      lines: [
                        isAr ? 'نظرة عامة' : 'Overview',
                        disease.getDescription(isAr),
                      ],
                      isArabic: isAr),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        disease.getDescription(isAr),
                        style: AppTextStyles.body(context, size: 14)
                            .copyWith(height: 1.5),
                      ),
                      if (disease.imageUrl.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.network(
                            disease.imageUrl,
                            width: double.infinity,
                            height: 190,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                const SizedBox.shrink(),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                // 2. Cause & Pathogen Transmission
                _DetailSection(
                  title:
                      isAr ? 'المسبب وطريقة الانتشار' : 'Cause & Transmission',
                  icon: Icons.coronavirus_outlined,
                  iconColor: Colors.orange.shade800,
                  trailing: ListenButton(
                      card: 'lib-cause',
                      lines: [
                        isAr ? 'المسبب وطريقة الانتشار' : 'Cause and Transmission',
                        disease.getCause(isAr),
                      ],
                      isArabic: isAr),
                  child: Text(
                    disease.getCause(isAr),
                    style: AppTextStyles.body(context, size: 14)
                        .copyWith(height: 1.5),
                  ),
                ),

                const SizedBox(height: 20),

                // 3. Symptoms
                _DetailSection(
                  title: isAr ? 'الأعراض المرضية' : 'Symptoms',
                  icon: Icons.search_rounded,
                  iconColor: Colors.purple.shade700,
                  trailing: ListenButton(
                      card: 'lib-symptoms',
                      lines: [
                        isAr ? 'الأعراض المرضية' : 'Symptoms',
                        disease.getSymptoms(isAr),
                      ],
                      isArabic: isAr),
                  child: Text(
                    disease.getSymptoms(isAr),
                    style: AppTextStyles.body(context, size: 14)
                        .copyWith(height: 1.5),
                  ),
                ),

                const SizedBox(height: 20),

                // 4. Prevention & Control Actions
                _DetailSection(
                  title: isAr
                      ? 'إجراءات الوقاية والمكافحة'
                      : 'Prevention & Control Actions',
                  icon: Icons.verified_user_outlined,
                  iconColor: Colors.teal.shade700,
                  trailing: ListenButton(
                      card: 'lib-prevention',
                      lines: [
                        isAr ? 'إجراءات الوقاية والمكافحة' : 'Prevention and Control Actions',
                        ...disease.getPreventionAndControl(isAr),
                      ],
                      isArabic: isAr),
                  child: Column(
                    children: disease
                        .getPreventionAndControl(isAr)
                        .map(
                          (action) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(Icons.check_circle_outline_rounded,
                                    size: 18, color: AppColors.primary),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    action,
                                    style:
                                        AppTextStyles.body(context, size: 13.5)
                                            .copyWith(height: 1.4),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),

                const SizedBox(height: 20),

                // 5. Impact on Humans & Safety
                _DetailSection(
                  title: isAr
                      ? 'تأثير المرض على الإنسان والإنتاج'
                      : 'Impact on Humans & Safety',
                  icon: Icons.health_and_safety_outlined,
                  iconColor: Colors.blue.shade700,
                  trailing: ListenButton(
                      card: 'lib-impact',
                      lines: [
                        isAr ? 'تأثير المرض على الإنسان والإنتاج' : 'Impact on Humans and Safety',
                        disease.getHumanImpact(isAr),
                      ],
                      isArabic: isAr),
                  bgColor: isDark
                      ? Colors.blue.shade900.withValues(alpha: 0.15)
                      : Colors.blue.shade50.withValues(alpha: 0.5),
                  borderColor: Colors.blue.shade300.withValues(alpha: 0.5),
                  child: Text(
                    disease.getHumanImpact(isAr),
                    style: AppTextStyles.body(context, size: 13.5)
                        .copyWith(height: 1.5),
                  ),
                ),

                const SizedBox(height: 24),
              ],
            ),
          ),
        );
      },
      ),
    );
  }
}

class _DetailSection extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color iconColor;
  final Widget child;
  final Widget? trailing;
  final Color? bgColor;
  final Color? borderColor;

  const _DetailSection({
    required this.title,
    required this.icon,
    required this.iconColor,
    required this.child,
    this.trailing,
    this.bgColor,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: bgColor ?? Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
        border:
            Border.all(color: borderColor ?? Theme.of(context).dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: iconColor, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: AppTextStyles.heading(context, size: 15.5),
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}
