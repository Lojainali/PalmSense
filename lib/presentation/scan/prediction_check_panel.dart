import 'package:flutter/material.dart';
import '../../data/models/photo_analysis_model.dart';
import 'listen_button.dart';

/// Whether the signs the visual analysis saw in the photo match the model's
/// predicted disease. Shown under the visual analysis; never a confirmed
/// diagnosis.
class PredictionCheckPanel extends StatelessWidget {
  final PredictionCheck? check;
  final bool loading;
  final bool isArabic;

  /// The model's predicted class, already in the screen's language.
  final String predictedName;
  final VoidCallback? onRetry;

  const PredictionCheckPanel({
    super.key,
    required this.check,
    required this.loading,
    required this.isArabic,
    required this.predictedName,
    this.onRetry,
  });

  String _t(String en, String ar) => isArabic ? ar : en;

  (IconData, Color, String) _verdict(String verdict) => switch (verdict) {
        'consistent' => (
            Icons.check_circle_outline,
            Colors.green,
            _t('The visible signs match the model result: $predictedName',
                'العلامات الظاهرة تطابق نتيجة الموديل: $predictedName'),
          ),
        'partly_consistent' => (
            Icons.adjust,
            Colors.amber.shade800,
            _t('Some visible signs match the model result: $predictedName',
                'بعض العلامات الظاهرة تطابق نتيجة الموديل: $predictedName'),
          ),
        'not_consistent' => (
            Icons.highlight_off,
            Colors.red.shade400,
            _t('The visible signs do not match the model result: $predictedName',
                'العلامات الظاهرة لا تطابق نتيجة الموديل: $predictedName'),
          ),
        _ => (
            Icons.help_outline,
            Colors.grey,
            _t('The photo is not enough to tell if it matches: $predictedName',
                'الصورة غير كافية للحكم إذا كانت تطابق: $predictedName'),
          ),
      };

  String _unavailableMessage(String? reason) => switch (reason) {
        'rate_limit' => _t(
            'Too many AI requests right now. Try again in a minute.',
            'طلبات كثيرة للذكاء الاصطناعي الآن. حاول مرة أخرى بعد دقيقة.'),
        'not_configured' || 'auth_error' || 'project_restricted' => _t(
            'The AI service is not set up on the server.',
            'خدمة الذكاء الاصطناعي غير مُعدة على الخادم.'),
        _ => _t('The comparison could not be completed. You can try again.',
            'تعذر إكمال المقارنة. يمكنك المحاولة مرة أخرى.'),
      };

  @override
  Widget build(BuildContext context) {
    final result = check;
    final verdict = result?.isReady == true ? _verdict(result!.verdict!) : null;
    // Every text the panel shows, in reading order, for the listen button.
    final spoken = <String>[];
    String say(String text) {
      spoken.add(text);
      return text;
    }

    final title = say(_t('Does the photo match the model result?',
        'هل الصورة تطابق نتيجة الموديل؟'));
    final body = <Widget>[
      if (loading || result == null) ...[
        const LinearProgressIndicator(),
        const SizedBox(height: 12),
        Text(say(_t(
            'Comparing the signs in your photo with the typical signs of $predictedName…',
            'جارٍ مقارنة علامات صورتك بالعلامات المعتادة لـ $predictedName…'))),
      ] else if (verdict case (final icon, final color, final headline)) ...[
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(
              child: Text(say(headline),
                  key: const Key('prediction-check-verdict'),
                  style: const TextStyle(fontWeight: FontWeight.w700))),
        ]),
        const SizedBox(height: 10),
        Text(say(result.explanation!.text(isArabic))),
      ] else ...[
        Text(say(_unavailableMessage(result.reason))),
        if (result.canRetry && onRetry != null)
          TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: Text(_t('Retry comparison', 'إعادة المقارنة'))),
      ],
      const SizedBox(height: 12),
      Text(
          say(_t(
              'Compares the visual analysis of this photo with the typical signs of the predicted disease. It is not a confirmed diagnosis.',
              'مقارنة بين التحليل البصري للصورة والعلامات المعتادة للمرض المتوقع. ليست تشخيصًا مؤكدًا.')),
          style: Theme.of(context).textTheme.bodySmall),
    ];

    return Container(
      key: const Key('prediction-check-panel'),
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
              card: 'prediction-check', lines: spoken, isArabic: isArabic),
        ]),
        const SizedBox(height: 12),
        ...body,
      ]),
    );
  }
}
