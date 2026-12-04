import 'package:flutter/material.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../data/models/photo_analysis_model.dart';
import 'listen_button.dart';

class PhotoAnalysisPanel extends StatelessWidget {
  final PhotoAnalysis? analysis;
  final bool loading;
  final bool isArabic;
  final VoidCallback? onRetry;
  final int retrySecondsRemaining;
  const PhotoAnalysisPanel(
      {super.key,
      required this.analysis,
      required this.loading,
      required this.isArabic,
      this.retrySecondsRemaining = 0,
      this.onRetry});

  // "Visual analysis" replaced "AI explanation" on 2026-10-31: the
  // supervisor did not like that name.
  String _unavailableMessage(String? reason) => switch (reason) {
        'project_restricted' => isArabic
            ? 'التحليل البصري غير متاح لأن خدمة التحليل رفضت الوصول. يرجى التواصل مع فريق التطبيق.'
            : 'Visual analysis is unavailable because the analysis service has denied access. Please contact the app team.',
        'not_configured' || 'auth_error' => isArabic
            ? 'التحليل البصري غير متاح حاليًا. توقع الموديل موجود أعلاه.'
            : 'Visual analysis is not available yet. The model prediction remains above.',
        'legacy_scan' => isArabic
            ? 'التحليل البصري غير متاح لهذا الفحص القديم. ابدأ فحصًا جديدًا لإضافته.'
            : 'Visual analysis is unavailable for this older scan. Start a new scan to add one.',
        'image_unavailable' || 'invalid_image' => isArabic
            ? 'الصورة الأصلية غير متاحة أو تعذر قراءتها. ابدأ فحصًا جديدًا بصورة واضحة.'
            : 'The original image is unavailable or could not be read. Start a new scan with a clear photo.',
        'image_mismatch' => isArabic
            ? 'هذه الصورة لا تطابق صورة الفحص. ابدأ فحصًا جديدًا للصورة التي تريد تحليلها.'
            : 'This image does not match the scan. Start a new scan for the photo you want to analyze.',
        'timeout' => isArabic
            ? 'استغرق التحليل البصري وقتًا طويلًا. يمكنك المحاولة مرة أخرى.'
            : 'The visual analysis took too long. You can try again.',
        'rate_limit' => isArabic
            ? 'وصلت خدمة التحليل البصري إلى حد الاستخدام مؤقتًا. حاول لاحقًا.'
            : 'Visual analysis has reached its usage limit for now. Try again later.',
        'invalid_response' => isArabic
            ? 'خدمة التحليل البصري أرسلت ردًا لم نتمكن من عرضه. نتيجة التصنيف ما زالت متاحة بالأعلى. يمكنك المحاولة لاحقًا.'
            : 'The visual analysis service returned an answer we could not use. Your model prediction is still available above. You can try again later.',
        'in_progress' => isArabic
            ? 'التحليل البصري لهذه الصورة قيد الإعداد بالفعل. حاول مرة أخرى بعد قليل.'
            : 'A visual analysis of this photo is already being prepared. Try again shortly.',
        _ => isArabic
            ? 'تعذر إعداد التحليل البصري لهذه الصورة. يمكنك المحاولة مرة أخرى.'
            : 'A visual analysis could not be prepared for this photo. You can try again.',
      };

  @override
  Widget build(BuildContext context) {
    final result = analysis;
    final ready = result?.isReady == true;
    // Every text the panel shows, in reading order, for the listen button.
    final spoken = <String>[];
    String say(String text) {
      spoken.add(text);
      return text;
    }

    Widget heading(String en, String ar) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(say(isArabic ? ar : en),
            style: Theme.of(context).textTheme.titleSmall));
    Widget bullet(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('• '),
          Expanded(child: Text(say(text))),
        ]));

    final title = say(
        isArabic ? 'التحليل البصري للصورة' : 'Visual analysis of this photo');
    final body = <Widget>[
      if (loading) ...[
        const LinearProgressIndicator(),
        const SizedBox(height: 12),
        Text(say(isArabic
            ? 'جارٍ فحص التفاصيل الظاهرة في الصورة…'
            : 'Looking at the visible details in your photo…')),
      ] else if (!ready) ...[
        Text(say(_unavailableMessage(result?.reason))),
        if (result?.reason == 'rate_limit' && retrySecondsRemaining > 0) ...[
          const SizedBox(height: 8),
          Text(say(isArabic
              ? 'انتظر ${retrySecondsRemaining.toArabicDigits(true)} ثانية قبل المحاولة مرة أخرى.'
              : 'Wait $retrySecondsRemaining seconds before trying again.')),
          if (result?.retryAfterIsEstimate == true)
            Text(say(isArabic
                ? 'مدة انتظار احتياطية؛ قد تحتاج انتظارًا أطول قبل توفر الخدمة.'
                : 'This is a suggested pause. Quota may still be unavailable afterwards.')),
        ],
        if (result?.canRetry == true && onRetry != null)
          TextButton.icon(
              onPressed: retrySecondsRemaining > 0 ? null : onRetry,
              icon: const Icon(Icons.refresh),
              label:
                  Text(isArabic ? 'إعادة محاولة التحليل' : 'Retry analysis')),
      ] else ...[
        // Still says the text is generated, without the name she disliked.
        Text(say(isArabic
            ? 'وصف تلقائي للعلامات الظاهرة في الصورة وتفسير تقديري لها؛ لا يؤكد تشخيص المرض.'
            : 'An automatic description of the visible signs in this photo and what they may mean; it does not confirm a disease diagnosis.')),
        heading('Photo summary', 'ملخص الصورة'),
        Text(say(result!.summary!.text(isArabic))),
        if (result.quality == 'limited' ||
            result.leafVisible == 'uncertain') ...[
          const SizedBox(height: 10),
          Text(
              say(isArabic
                  ? 'وضوح الصورة أو ظهور الورقة محدود؛ قد لا تكون بعض العلامات مرئية.'
                  : 'Image clarity or leaf visibility is limited; some signs may not be visible.'),
              style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
        heading('Visible signs and approximate locations',
            'العلامات الظاهرة ومواقعها التقريبية'),
        if (result.observations.isEmpty)
          Text(say(isArabic
              ? 'لم يحدد التحليل علامات مرئية يمكن وصفها بثقة. هذا لا يؤكد سلامة الورقة.'
              : 'The analysis did not identify visible signs it could describe confidently. This does not confirm that the leaf is healthy.')),
        for (final observation in result.observations)
          Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(say(observation.description.text(isArabic))),
                    const SizedBox(height: 3),
                    Text(
                        say('${isArabic ? 'الموقع التقريبي' : 'Approximate location'}: ${observation.location.text(isArabic)}'),
                        style: Theme.of(context).textTheme.bodySmall),
                  ])),
        heading('What the signs may mean', 'ماذا قد تعني هذه العلامات؟'),
        Text(say(result.interpretation!.text(isArabic))),
        if (result.limitations.isNotEmpty) ...[
          heading('What this photo cannot confirm',
              'ما الذي لا يمكن تأكيده من الصورة؟'),
          for (final limitation in result.limitations)
            bullet(limitation.text(isArabic)),
        ],
        if (result.nextSteps.isNotEmpty) ...[
          heading('Suggested next steps', 'الخطوات التالية المقترحة'),
          for (final step in result.nextSteps) bullet(step.text(isArabic)),
        ],
      ],
    ];

    return Container(
      key: const Key('photo-analysis-panel'),
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          border: Border.all(color: Theme.of(context).dividerColor),
          borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child:
                  Text(title, style: Theme.of(context).textTheme.titleMedium)),
          ListenButton(
              card: 'photo-analysis', lines: spoken, isArabic: isArabic),
        ]),
        const SizedBox(height: 12),
        ...body,
      ]),
    );
  }
}
